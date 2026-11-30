import { classifyOutcome, normalizeSendError, type SendError } from '../../lib/sync-errors'
import { refreshSupabaseSession, sbClient } from '../belanja/rpcDeps'
import { isOnline } from '../katalog/catalogStore'
import {
  badResponseFailure,
  configFailure,
  describeExportFailure,
  offlineFailure,
  parseExportResponse,
  type ExportFailure,
  type ExportFormat,
  type ParsedExport,
} from './exportLogic'

export type ExportOutcome = { ok: true; answer: ParsedExport } | { ok: false; failure: ExportFailure }

// kps_export_workspace tidak memakai p_op_id dan tidak lewat kps_apply_op. Hanya membaca, jadi aman diulang.
// Klasifikasi galat memakai classifyOutcome (SYNC-020): otorisasi atau token disegarkan sekali.
export async function callExport(workspaceId: string, format: ExportFormat): Promise<ExportOutcome> {
  if (!sbClient) return { ok: false, failure: configFailure() }
  if (!isOnline()) return { ok: false, failure: offlineFailure() }

  let refreshed = false
  for (;;) {
    let err: SendError = {}
    try {
      const { data, error, status } = await sbClient.rpc('kps_export_workspace', {
        p_workspace_id: workspaceId,
        p_format: format,
      })
      if (!error) {
        const answer = parseExportResponse(data, format, workspaceId)
        return answer ? { ok: true, answer } : { ok: false, failure: badResponseFailure() }
      }
      err = normalizeSendError(error, status)
    } catch (e) {
      err = normalizeSendError(e)
    }
    const action = classifyOutcome({ kind: 'error', error: err }, { sessionRefreshed: refreshed })
    if (action.type === 'refresh_and_resend') {
      refreshed = true
      await refreshSupabaseSession()
      continue
    }
    return { ok: false, failure: describeExportFailure(err, action) }
  }
}

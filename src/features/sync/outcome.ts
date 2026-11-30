import type { FailureKind } from '../../lib/queue-types'
import type { ListOpResult } from '../daftar/types'

// Hasil satu pengiriman, sudah diklasifikasi menurut SYNC-020 oleh createSubmitter
// (classifyOutcome dan normalizeSendError); di sini hanya dipetakan ke keputusan antrean.
export type SendOutcome =
  | { type: 'success'; replayed: boolean } // no. 1
  | { type: 'rejected'; kind: FailureKind; code: string; message: string } // no. 2, 3, 6: langsung failed
  | { type: 'retryable'; code: string; message: string; network: boolean } // no. 5: dihitung sebagai percobaan
  | { type: 'needs_login'; message: string } // no. 4: refresh gagal, antrean tidak dihapus
  | { type: 'offline' } // tidak terkirim karena perangkat offline
  | { type: 'unavailable'; message: string } // klien Supabase tidak tersedia

const INVALID_CODES = ['KPS_INVALID_INPUT', 'KPS_UNKNOWN_OP', 'KPS_OP_ID_CONFLICT']

export function failureKindForCode(code: string): FailureKind {
  if (code === 'KPS_FORBIDDEN') return 'forbidden'
  if (INVALID_CODES.includes(code)) return 'invalid'
  if (code === 'KPS_DEPENDENCY_REJECTED') return 'dependency'
  return 'rejected'
}

export function outcomeFromResult(r: ListOpResult): SendOutcome {
  if (r.ok) return { type: 'success', replayed: r.replayed === true }
  if (r.retryable) return { type: 'retryable', code: r.code, message: r.message, network: r.code === 'NETWORK' }
  if (r.code === 'OFFLINE') return { type: 'offline' }
  if (r.code === 'SESSION_EXPIRED') return { type: 'needs_login', message: r.message }
  if (r.code === 'NO_CLIENT') return { type: 'unavailable', message: r.message }
  return { type: 'rejected', kind: failureKindForCode(r.code), code: r.code, message: r.message }
}

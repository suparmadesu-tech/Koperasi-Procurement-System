import { describe, expect, it } from 'vitest'
import type { ListOpResult } from '../daftar/types'
import { payloadForSend } from './opPayload'
import { failureKindForCode, outcomeFromResult } from './outcome'
import { refreshTargets } from './refreshTargets'

const fail = (code: string, retryable = false): ListOpResult => ({ ok: false, opId: 'x', code, message: `pesan ${code}`, retryable })

describe('outcomeFromResult (SYNC-020)', () => {
  it('diterima, termasuk replayed, berhasil', () => {
    expect(outcomeFromResult({ ok: true, opId: 'x', data: {}, replayed: false })).toEqual({ type: 'success', replayed: false })
    expect(outcomeFromResult({ ok: true, opId: 'x', data: {}, replayed: true })).toEqual({ type: 'success', replayed: true })
  })
  it('ditolak langsung failed dengan jenisnya', () => {
    expect(outcomeFromResult(fail('KPS_ITEM_MOVED'))).toMatchObject({ type: 'rejected', kind: 'rejected', code: 'KPS_ITEM_MOVED' })
    expect(outcomeFromResult(fail('KPS_INVALID_INPUT'))).toMatchObject({ type: 'rejected', kind: 'invalid' })
    expect(outcomeFromResult(fail('KPS_UNKNOWN_OP'))).toMatchObject({ kind: 'invalid' })
    expect(outcomeFromResult(fail('KPS_OP_ID_CONFLICT'))).toMatchObject({ kind: 'invalid' })
    expect(outcomeFromResult(fail('KPS_FORBIDDEN'))).toMatchObject({ kind: 'forbidden' })
    expect(failureKindForCode('KPS_DEPENDENCY_REJECTED')).toBe('dependency')
  })
  it('galat yang dapat diulang dihitung sebagai percobaan', () => {
    expect(outcomeFromResult(fail('NETWORK', true))).toMatchObject({ type: 'retryable', network: true })
    expect(outcomeFromResult(fail('SERVER_ERROR', true))).toMatchObject({ type: 'retryable', network: false })
  })
  it('sesi habis, offline, dan klien tidak ada tidak menghabiskan percobaan', () => {
    expect(outcomeFromResult(fail('SESSION_EXPIRED')).type).toBe('needs_login')
    expect(outcomeFromResult(fail('OFFLINE')).type).toBe('offline')
    expect(outcomeFromResult(fail('NO_CLIENT')).type).toBe('unavailable')
  })
})

describe('payloadForSend (SYNC-018, lapisan kedua)', () => {
  const base = { op_id: 'o', workspace_id: 'w', depends_on: 'dep' as string | null }
  it('depends_on dikirim hanya lewat kps_apply_op', () => {
    const p = { item_id: 'i', photo_path: 'w/x.jpg' }
    expect(payloadForSend({ ...base, op_type: 'session_set_photo', payload: p })).toEqual({ ...p, depends_on: 'dep' })
  })
  it('RPC langsung tidak menerima depends_on', () => {
    const p = { session_id: 's', product_id: 'p', quantity: '1' }
    expect(payloadForSend({ ...base, op_type: 'kps_add_catalog_to_session', payload: p })).toBe(p)
  })
  it('tanpa depends_on payload apa adanya, dan tidak diubah', () => {
    const p = { item_id: 'i' }
    expect(payloadForSend({ ...base, depends_on: null, op_type: 'session_set_photo', payload: p })).toBe(p)
    payloadForSend({ ...base, op_type: 'session_set_photo', payload: p })
    expect(p).toEqual({ item_id: 'i' })
  })
})

describe('refreshTargets (SYNC-009)', () => {
  it('memilih data lokal yang diselaraskan', () => {
    expect(refreshTargets(['list_set_quantity', 'add_catalog_to_list'])).toEqual({ list: true, session: false })
    expect(refreshTargets(['session_set_status'])).toEqual({ list: false, session: true })
    expect(refreshTargets(['kps_end_session'])).toEqual({ list: true, session: true })
    expect(refreshTargets([])).toEqual({ list: false, session: false })
  })
})

import { describe, expect, it } from 'vitest'
import type { QueuedOp } from '../../lib/queue-types'
import { filterUnsettledDone, isSettled } from './overlaySettle'

const op = (p: Partial<QueuedOp>): QueuedOp =>
  ({ op_id: 'o', op_type: 'add_catalog_to_list', payload: {}, status: 'done', attempts: 1, depends_on: null, created_at: 100, user_id: 'u', workspace_id: 'w', failure_kind: null, error_code: null, error_message: null, next_attempt_at: null, updated_at: 1000, ...p }) as QueuedOp

describe('isSettled', () => {
  it('menunggu penyelarasan yang dimulai setelah operasi dijawab dan sudah masuk ke Dexie', () => {
    const o = op({})
    expect(isSettled(o, { startedAt: null, itemsChangedAt: null })).toBe(false)
    expect(isSettled(o, { startedAt: 900, itemsChangedAt: 1500 })).toBe(false) // mulai sebelum operasi dijawab
    expect(isSettled(o, { startedAt: 1100, itemsChangedAt: 1050 })).toBe(false) // baris belum berganti
    expect(isSettled(o, { startedAt: 1100, itemsChangedAt: null })).toBe(false)
    expect(isSettled(o, { startedAt: 1100, itemsChangedAt: 1200 })).toBe(true)
    expect(isSettled(op({ status: 'pending' }), { startedAt: 1100, itemsChangedAt: 1200 })).toBe(false)
  })
})

describe('filterUnsettledDone', () => {
  it('menyisakan yang belum selesai, dan done yang belum terselaraskan dari sesi halaman ini', () => {
    const ops = [
      op({ op_id: 'p', status: 'pending' }),
      op({ op_id: 'f', status: 'failed' }),
      op({ op_id: 'lama', status: 'done', updated_at: 10 }), // sesi halaman sebelumnya
      op({ op_id: 'baru', status: 'done', updated_at: 1000 }),
      op({ op_id: 'selesai', status: 'done', updated_at: 1000 }),
    ]
    const mark = { startedAt: 1100, itemsChangedAt: 1200 }
    expect(filterUnsettledDone(ops.slice(0, 4), { startedAt: null, itemsChangedAt: null }, 500).map((o) => o.op_id)).toEqual(['p', 'f', 'baru'])
    expect(filterUnsettledDone(ops, mark, 500).map((o) => o.op_id)).toEqual(['p', 'f'])
  })
})

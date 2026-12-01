import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('./listSync', () => ({ getListRunStartedAt: () => null }))
vi.mock('../katalog/catalogStore', () => ({ describeError: (e: unknown) => String(e) }))

import { getDb } from '../../lib/db'
import type { QueuedOp } from '../../lib/queue-types'
import { listOpsQuery } from './useListOps'

const db = getDb()
const mk = (p: Partial<QueuedOp> & { op_id: string }): QueuedOp => ({
  op_type: 'list_set_quantity',
  payload: {},
  status: 'pending',
  attempts: 0,
  depends_on: null,
  created_at: Date.now(),
  user_id: 'u1',
  workspace_id: 'w1',
  failure_kind: null,
  error_code: null,
  error_message: null,
  next_attempt_at: null,
  updated_at: Date.now(),
  ...p,
})

function readOnce(userId: string, workspaceId: string): Promise<QueuedOp[]> {
  return new Promise((resolve, reject) => {
    const sub = listOpsQuery(userId, workspaceId, Date.now()).subscribe({
      next: (v) => {
        resolve(v)
        setTimeout(() => sub.unsubscribe(), 0)
      },
      error: reject,
    })
  })
}

beforeEach(async () => {
  await db.ops.clear()
})

describe('listOpsQuery', () => {
  it('hanya operasi daftar milik pengguna dan workspace ini', async () => {
    await db.ops.bulkAdd([
      mk({ op_id: 'ok1' }),
      mk({ op_id: 'ok2', status: 'failed', failure_kind: 'rejected' }),
      mk({ op_id: 'ok3', status: 'done' }),
      mk({ op_id: 'akun-lain', user_id: 'u2' }),
      mk({ op_id: 'ws-lain', workspace_id: 'w2' }),
      mk({ op_id: 'sesi', op_type: 'session_set_status' }),
    ])
    const ids = (await readOnce('u1', 'w1')).map((o) => o.op_id).sort()
    expect(ids).toEqual(['ok1', 'ok2', 'ok3'])
  })

  it('membaca tidak menulis apa pun ke tabel listItems', async () => {
    await db.listItems.clear()
    await db.listItems.add({ id: 'x', workspace_id: 'w1', shopping_list_id: 'l', product_id: null, manual_name: 'A', manual_unit: 'u', photo_path: null, note: null, quantity_needed: '1', created_at: '', updated_at: '' })
    await db.ops.add(mk({ op_id: 'ok1' }))
    await readOnce('u1', 'w1')
    expect(await db.listItems.count()).toBe(1)
    expect((await db.listItems.get('x'))?.quantity_needed).toBe('1')
  })

  it('operasi done yang lama (di luar jendela) tidak ikut', async () => {
    const old = Date.now() - 8 * 24 * 60 * 60 * 1000
    await db.ops.bulkAdd([mk({ op_id: 'lama', status: 'done', created_at: old }), mk({ op_id: 'baru', status: 'done' })])
    expect((await readOnce('u1', 'w1')).map((o) => o.op_id)).toEqual(['baru'])
  })
})

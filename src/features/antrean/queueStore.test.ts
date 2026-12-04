import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('../daftar/listSync', () => ({ getListRunStartedAt: () => null }))
vi.mock('../katalog/catalogStore', () => ({ describeError: (e: unknown) => String(e), isOnline: () => true }))

import { getDb } from '../../lib/db'
import type { QueuedOp } from '../../lib/queue-types'
import { createMemoryLock } from '../sync/drainLock'
import type { SendOutcome } from '../sync/outcome'
import { createSyncEngine } from '../sync/syncEngine'
import { createClock, fakeTimers } from '../sync/syncTestkit'
import { buildOverlayView } from '../daftar/listOverlay'
import { listOpsQuery } from '../daftar/useListOps'
import { queueCountsQuery, queueQuery, type QueueCounts, type QueueData } from './queueStore'

const db = getDb()
const mk = (p: Partial<QueuedOp> & { op_id: string }): QueuedOp => ({
  op_type: 'list_delete',
  payload: { item_id: 'x' },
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

function readOnce<T>(q: { subscribe: (o: { next: (v: T) => void; error: (e: unknown) => void }) => { unsubscribe: () => void } }): Promise<T> {
  return new Promise((resolve, reject) => {
    const sub = q.subscribe({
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
  await db.listItems.clear()
  await db.products.clear()
})

describe('queueQuery', () => {
  it('membaca dari Dexie: hanya milik pengguna ini, akun lain hanya jumlah, tanpa kebocoran data', async () => {
    await db.ops.bulkAdd([
      mk({ op_id: 'a', created_at: 1 }),
      mk({ op_id: 'b', created_at: 2, status: 'failed', failure_kind: 'retry_exhausted' }),
      mk({ op_id: 'c', created_at: 3, status: 'done' }),
      mk({ op_id: 'lain', user_id: 'u2', op_type: 'list_add_manual', payload: { id: 'z', name: 'RAHASIA-AKUN-LAIN', unit: 'u', quantity: 1 } }),
    ])
    const data = await readOnce<QueueData>(queueQuery('u1'))
    expect(data.mine.map((o) => o.op_id)).toEqual(['a', 'b'])
    expect(data.foreignCount).toBe(1)
    expect(JSON.stringify(data)).not.toContain('RAHASIA-AKUN-LAIN')
    expect(await readOnce<QueueCounts>(queueCountsQuery('u1'))).toEqual({ own: 2, foreign: 1 })
  })

  it('nama barang dari listItems dan produk lokal', async () => {
    await db.products.add({ id: 'p1', workspace_id: 'w1', category_id: 'c', unit_id: 'u', name: 'Beras', photo_path: null, price: '1', is_archived: false, updated_at: '' })
    await db.listItems.add({ id: 'i1', workspace_id: 'w1', shopping_list_id: 'l', product_id: 'p1', manual_name: null, manual_unit: null, photo_path: null, note: null, quantity_needed: '1', created_at: '', updated_at: '' })
    await db.ops.add(mk({ op_id: 'a', op_type: 'list_set_quantity', payload: { item_id: 'i1', quantity: 5 } }))
    const data = await readOnce<QueueData>(queueQuery('u1'))
    expect(data.names.items.i1).toBe('Beras')
  })
})

describe('membuang dan Daftar (6B + 6C)', () => {
  const OK: SendOutcome = { type: 'success', replayed: false }
  const catalog = { categories: [], units: [], products: [] }

  function mkEngine() {
    const clock = createClock()
    return createSyncEngine({
      db,
      now: clock.now,
      isOnline: () => true,
      getUserId: async () => 'u1',
      send: async () => OK,
      lock: createMemoryLock(),
      timers: fakeTimers(),
    })
  }

  it('setelah dibuang, Daftar tidak lagi menampilkan barang sementara atau keterangan gagal', async () => {
    await db.ops.add(
      mk({
        op_id: 'gagal',
        op_type: 'list_add_manual',
        payload: { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 },
        status: 'failed',
        failure_kind: 'rejected',
        error_code: 'KPS_TEXT_TOO_LONG',
      }),
    )
    const before = buildOverlayView([], catalog, await readOnce<QueuedOp[]>(listOpsQuery('u1', 'w1', Date.now())))
    expect(before.rows).toHaveLength(1)
    expect(before.rows[0]!.status?.kind).toBe('failed')
    expect(before.pendingCount).toBe(1)

    const r = await mkEngine().discardOp('gagal')
    expect(r.ok).toBe(true)

    const after = buildOverlayView([], catalog, await readOnce<QueuedOp[]>(listOpsQuery('u1', 'w1', Date.now())))
    expect(after.rows).toHaveLength(0)
    expect(after.pendingCount).toBe(0)
    expect(after.unattached).toHaveLength(0)
    expect((await readOnce<QueueData>(queueQuery('u1'))).mine).toHaveLength(0)
  })

  it('operasi yang sedang dikirim tidak dapat dibuang dan alasannya jujur', async () => {
    await db.ops.add(mk({ op_id: 's', status: 'syncing' }))
    const r = await mkEngine().discardOp('s')
    expect(r).toEqual({ ok: false, reason: 'Operasi sedang dikirim.' })
    expect(await db.ops.get('s')).toBeDefined()
  })

  it('Coba lagi memakai op_id yang sama dan mengulang siklus 5 pengiriman', async () => {
    await db.ops.add(mk({ op_id: 'hab', status: 'failed', failure_kind: 'retry_exhausted', attempts: 5, error_code: 'NETWORK' }))
    const e = mkEngine()
    expect((await e.retryOp('hab')).ok).toBe(true)
    await e.whenIdle()
    const row = await db.ops.get('hab')
    expect(row?.op_id).toBe('hab')
    expect(row?.status).toBe('done')
    expect(row?.attempts).toBe(1) // siklus dimulai dari 0
  })

  it('Coba lagi ditolak untuk operasi yang ditolak server', async () => {
    await db.ops.add(mk({ op_id: 'tol', status: 'failed', failure_kind: 'rejected' }))
    const r = await mkEngine().retryOp('tol')
    expect(r.ok).toBe(false)
    expect((await db.ops.get('tol'))?.status).toBe('failed')
  })

  it('Buang perubahan akun lain menghapus semuanya dan hanya mengembalikan jumlah', async () => {
    await db.ops.bulkAdd([mk({ op_id: 'l1', user_id: 'u2' }), mk({ op_id: 'l2', user_id: 'u3', status: 'failed', failure_kind: 'rejected' }), mk({ op_id: 'milik', next_attempt_at: 9e15 })])
    const e = mkEngine()
    expect(await e.discardForeignOps()).toBe(2)
    expect((await db.ops.toArray()).map((o) => o.op_id)).toEqual(['milik'])
  })
})

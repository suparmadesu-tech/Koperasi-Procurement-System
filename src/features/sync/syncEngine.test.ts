import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { getDb } from '../../lib/db'
import type { QueuedOp } from '../../lib/queue-types'
import { createMemoryLock, createWebLock, type LockManagerLike } from './drainLock'
import type { SendOutcome } from './outcome'
import { createSyncEngine, type EngineDeps } from './syncEngine'
import { createClock, deferred, fakeTimers, makeOp, waitFor } from './syncTestkit'

const db = getDb()
const OK: SendOutcome = { type: 'success', replayed: false }
const NET: SendOutcome = { type: 'retryable', code: 'NETWORK', message: 'putus', network: true }

let userId: string | null = 'u1'

function mk(over: Partial<EngineDeps> = {}, send?: (op: QueuedOp) => Promise<SendOutcome>) {
  const clock = createClock()
  const timers = fakeTimers()
  const sendFn = vi.fn(send ?? (async () => OK))
  const onSettled = vi.fn()
  const engine = createSyncEngine({
    db,
    now: clock.now,
    isOnline: () => true,
    getUserId: async () => userId,
    send: sendFn,
    lock: createMemoryLock(),
    timers,
    onSettled,
    ...over,
  })
  return { engine, clock, timers, sendFn, onSettled }
}

const input = (p: Record<string, unknown> = {}) => ({
  op_type: 'list_set_quantity',
  payload: { item_id: 'X', quantity: '1', ...p },
  user_id: 'u1',
  workspace_id: 'w1',
})

beforeEach(async () => {
  await db.ops.clear()
  userId = 'u1'
})

describe('enqueue dan status', () => {
  it('menyimpan operasi, memicu drain, lalu berhasil hanya setelah jawaban server', async () => {
    const { engine, onSettled } = mk()
    const op = await engine.enqueue(input())
    expect(op.op_id).toMatch(/^[0-9a-f-]{36}$/)
    await engine.whenIdle()
    expect((await db.ops.get(op.op_id))?.status).toBe('done')
    expect(engine.getSnapshot()).toMatchObject({ pending: 0, syncing: 0, failed: 0, blocking: 0, draining: false })
    expect(onSettled).toHaveBeenCalledWith(['list_set_quantity'])
  })

  it('pelanggan diberi tahu perubahan status', async () => {
    const { engine } = mk()
    const seen = vi.fn()
    const off = engine.subscribe(seen)
    await engine.enqueue(input())
    await engine.whenIdle()
    expect(seen).toHaveBeenCalled()
    off()
    seen.mockClear()
    await engine.enqueue(input())
    await engine.whenIdle()
    expect(seen).not.toHaveBeenCalled()
  })

  it('status ditolak terlihat sebagai gagal tetapi tidak menghalangi mulai sesi', async () => {
    const { engine } = mk({}, async () => ({ type: 'rejected', kind: 'rejected', code: 'KPS_X', message: 'm' }))
    await engine.enqueue(input())
    await engine.whenIdle()
    expect(engine.getSnapshot()).toMatchObject({ failed: 1, blocking: 0 })
  })

  it('operasi akun lain dihitung sebagai foreign dan tidak dikirim', async () => {
    await db.ops.add(makeOp({ op_id: 'lama', user_id: 'u-lama' }))
    const { engine, sendFn } = mk()
    engine.requestDrain()
    await engine.whenIdle()
    expect(sendFn).not.toHaveBeenCalled()
    expect(engine.getSnapshot()).toMatchObject({ foreign: 1, pending: 1 })
  })

  it('tanpa login: needsLogin menyala dan antrean utuh', async () => {
    userId = null
    const { engine } = mk()
    await engine.enqueue(input())
    await engine.whenIdle()
    expect(engine.getSnapshot().needsLogin).toBe(true)
    expect(await db.ops.count()).toBe(1)
  })

  it('refresh gagal menyalakan needsLogin tanpa menghapus antrean', async () => {
    const { engine } = mk({}, async () => ({ type: 'needs_login', message: 'x' }))
    await engine.enqueue(input())
    await engine.whenIdle()
    expect(engine.getSnapshot()).toMatchObject({ needsLogin: true, pending: 1 })
  })
})

describe('satu drain pada satu waktu', () => {
  it('permintaan beruntun tidak membuat pengiriman paralel; operasi baru ikut terkirim', async () => {
    const gate = deferred()
    let active = 0
    let maxActive = 0
    const { engine, sendFn } = mk({}, async () => {
      active++
      maxActive = Math.max(maxActive, active)
      await gate.promise
      active--
      return OK
    })
    await engine.enqueue(input())
    await waitFor(() => sendFn.mock.calls.length === 1)
    engine.requestDrain()
    engine.requestDrain()
    await engine.enqueue(input({ item_id: 'Y' }))
    gate.resolve()
    await engine.whenIdle()
    expect(maxActive).toBe(1)
    expect(sendFn).toHaveBeenCalledTimes(2)
    expect((await db.ops.toArray()).every((o) => o.status === 'done')).toBe(true)
  })

  it('dua mesin berbagi kunci: yang kedua tidak mengirim dan tidak mereset syncing milik pemegang kunci', async () => {
    const lock = createMemoryLock()
    const gate = deferred()
    const a = mk({ lock }, async () => {
      await gate.promise
      return OK
    })
    const b = mk({ lock })
    await a.engine.enqueue(input())
    await waitFor(() => a.sendFn.mock.calls.length === 1)
    const row = (await db.ops.toArray())[0]!
    expect(row.status).toBe('syncing')

    b.engine.requestDrain()
    await b.engine.whenIdle()
    expect(b.sendFn).not.toHaveBeenCalled()
    expect((await db.ops.get(row.op_id))?.status).toBe('syncing') // tidak direset oleh non-pemegang

    gate.resolve()
    await a.engine.whenIdle()
    expect((await db.ops.get(row.op_id))?.status).toBe('done')
  })

  it('createWebLock memakai navigator.locks bila ada, jatuh ke kunci memori bila tidak', async () => {
    const calls: Array<{ name: string; ifAvailable: boolean }> = []
    let available = true
    const manager: LockManagerLike = {
      request: async (name, options, cb) => {
        calls.push({ name, ifAvailable: options.ifAvailable })
        return cb(available ? {} : null)
      },
    }
    const lock = createWebLock(manager)
    expect(await lock.run(async () => 7)).toEqual({ acquired: true, value: 7 })
    available = false
    expect(await lock.run(async () => 7)).toEqual({ acquired: false })
    expect(calls[0]).toEqual({ name: 'kps-sync-drain', ifAvailable: true })
    expect(await createWebLock(null).run(async () => 1)).toEqual({ acquired: true, value: 1 })
  })
})

describe('pemicu dan jadwal (SYNC-002)', () => {
  it('online dan kembali aktif memicu drain; tersembunyi tidak', async () => {
    await db.ops.add(makeOp({ op_id: 'a' }))
    const { engine, sendFn } = mk()
    engine.handleVisibility('hidden')
    await engine.whenIdle()
    expect(sendFn).not.toHaveBeenCalled()
    engine.handleVisibility('visible')
    await engine.whenIdle()
    expect(sendFn).toHaveBeenCalledTimes(1)
    await db.ops.add(makeOp({ op_id: 'b' }))
    engine.handleOnline()
    await engine.whenIdle()
    expect(sendFn).toHaveBeenCalledTimes(2)
  })

  it('start() memicu drain saat aplikasi dibuka', async () => {
    await db.ops.add(makeOp({ op_id: 'a' }))
    const { engine, sendFn } = mk()
    engine.start()
    await engine.whenIdle()
    expect(sendFn).toHaveBeenCalledTimes(1)
  })

  it('percobaan ulang dijadwalkan dengan timer sesuai jeda, lalu terkirim saat timer berbunyi', async () => {
    let n = 0
    const { engine, timers, clock, sendFn } = mk({}, async () => (++n === 1 ? NET : OK))
    await engine.enqueue(input())
    await engine.whenIdle()
    expect(engine.getSnapshot().pending).toBe(1)
    const t = timers.last()!
    expect(t.ms).toBe(5_000)
    clock.advance(5_000)
    t.fn()
    await engine.whenIdle()
    expect(sendFn).toHaveBeenCalledTimes(2)
    expect(engine.getSnapshot()).toMatchObject({ pending: 0, failed: 0 })
  })
})

describe('retry manual dan buang (untuk 6D)', () => {
  it('retryOp hanya untuk retry_exhausted, mengulang siklus dari awal', async () => {
    await db.ops.bulkAdd([
      makeOp({ op_id: 'hab', status: 'failed', failure_kind: 'retry_exhausted', attempts: 5, error_code: 'NETWORK' }),
      makeOp({ op_id: 'tol', status: 'failed', failure_kind: 'rejected' }),
    ])
    const { engine, sendFn } = mk()
    expect((await engine.retryOp('tol')).ok).toBe(false)
    expect((await engine.retryOp('tidak-ada')).ok).toBe(false)
    expect((await engine.retryOp('hab')).ok).toBe(true)
    await engine.whenIdle()
    expect(sendFn).toHaveBeenCalledTimes(1)
    expect(await db.ops.get('hab')).toMatchObject({ status: 'done', attempts: 1, error_code: null })
    expect((await db.ops.get('tol'))?.status).toBe('failed')
  })

  it('discardOp: gagal boleh dibuang; menunggu milik sendiri dan syncing tidak', async () => {
    await db.ops.bulkAdd([
      makeOp({ op_id: 'gagal', status: 'failed', failure_kind: 'rejected' }),
      makeOp({ op_id: 'tunggu', status: 'pending', next_attempt_at: 9e15 }),
    ])
    const { engine } = mk()
    expect((await engine.discardOp('gagal')).ok).toBe(true)
    expect(await db.ops.get('gagal')).toBeUndefined()
    expect((await engine.discardOp('tunggu')).ok).toBe(false)
    expect(await db.ops.get('tunggu')).toBeDefined()
  })

  it('discardOp dan discardForeignOps untuk operasi akun lain (BR-037)', async () => {
    await db.ops.bulkAdd([
      makeOp({ op_id: 'l1', user_id: 'u-lama' }),
      makeOp({ op_id: 'l2', user_id: 'u-lama', status: 'failed', failure_kind: 'rejected' }),
      makeOp({ op_id: 'milik', next_attempt_at: 9e15 }),
    ])
    const { engine } = mk()
    expect((await engine.discardOp('l1')).ok).toBe(true)
    expect(await engine.discardForeignOps()).toBe(1)
    expect(await db.ops.get('milik')).toBeDefined()
    expect(await db.ops.count()).toBe(1)
  })

  it('membuang dependensi membuat operasi lanjutan ditandai gagal pada drain berikutnya', async () => {
    await db.ops.bulkAdd([
      makeOp({ op_id: 'add', status: 'failed', failure_kind: 'retry_exhausted', created_at: 1 }),
      makeOp({ op_id: 'foto', depends_on: 'add', created_at: 2 }),
    ])
    const { engine } = mk()
    await engine.discardOp('add')
    await engine.whenIdle()
    expect(await db.ops.get('foto')).toMatchObject({ status: 'failed', failure_kind: 'dependency' })
  })
})

import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { getDb } from '../../lib/db'
import { opBlocksSessionStart } from '../../lib/queue'
import type { QueuedOp } from '../../lib/queue-types'
import { createSubmitter, type RpcReply } from '../daftar/submitCore'
import { drainQueue, type DrainDeps } from './drain'
import { payloadForSend } from './opPayload'
import { outcomeFromResult, type SendOutcome } from './outcome'
import { createClock, makeOp } from './syncTestkit'

const db = getDb()
const OK: SendOutcome = { type: 'success', replayed: false }
const NET: SendOutcome = { type: 'retryable', code: 'NETWORK', message: 'putus', network: true }
const REJ: SendOutcome = { type: 'rejected', kind: 'rejected', code: 'KPS_SESSION_NOT_ACTIVE', message: 'sesi selesai' }

let online = true
let userId: string | null = 'u1'
const clock = createClock()

function deps(send: DrainDeps['send']): DrainDeps {
  return { db, now: clock.now, isOnline: () => online, getUserId: async () => userId, send }
}
const sendMock = (fn: (op: QueuedOp) => SendOutcome | Promise<SendOutcome> = () => OK) =>
  vi.fn(async (op: QueuedOp) => fn(op))

beforeEach(async () => {
  await db.ops.clear()
  online = true
  userId = 'u1'
})

describe('urutan dan penolakan', () => {
  it('mengirim berurutan menurut created_at (SYNC-003)', async () => {
    await db.ops.bulkAdd([
      makeOp({ op_id: 'b', created_at: 2 }),
      makeOp({ op_id: 'c', created_at: 3 }),
      makeOp({ op_id: 'a', created_at: 1 }),
    ])
    const send = sendMock()
    const r = await drainQueue(deps(send))
    expect(send.mock.calls.map((c) => c[0].op_id)).toEqual(['a', 'b', 'c'])
    expect(r).toMatchObject({ succeeded: 3, stoppedBy: 'empty' })
    expect((await db.ops.toArray()).every((o) => o.status === 'done')).toBe(true)
  })

  it('operasi ditolak tidak memblokir yang berikutnya', async () => {
    await db.ops.bulkAdd([makeOp({ op_id: 'a', created_at: 1 }), makeOp({ op_id: 'b', created_at: 2 })])
    const send = sendMock((op) => (op.op_id === 'a' ? REJ : OK))
    await drainQueue(deps(send))
    expect(send).toHaveBeenCalledTimes(2)
    expect(await db.ops.get('a')).toMatchObject({ status: 'failed', failure_kind: 'rejected', error_code: 'KPS_SESSION_NOT_ACTIVE', attempts: 1 })
    expect(await db.ops.get('b')).toMatchObject({ status: 'done' })
  })

  it('ditolak tidak dicoba ulang pada drain berikutnya', async () => {
    await db.ops.add(makeOp({ op_id: 'a' }))
    const send = sendMock(() => REJ)
    await drainQueue(deps(send))
    await drainQueue(deps(send))
    expect(send).toHaveBeenCalledTimes(1)
  })
})

describe('operasi bergantung (SYNC-018, OF-11)', () => {
  it('foto dan operasi pada barang yang sama ikut failed; yang tidak bergantung tetap dikirim', async () => {
    await db.ops.bulkAdd([
      makeOp({ op_id: 'add', op_type: 'session_add_manual', payload: { id: 'M', name: 'Kunci' }, created_at: 1 }),
      makeOp({ op_id: 'photo', op_type: 'session_set_photo', payload: { item_id: 'M', photo_path: 'w/x.jpg' }, depends_on: 'add', created_at: 2 }),
      makeOp({ op_id: 'qty', op_type: 'session_set_quantity_needed', payload: { item_id: 'M', quantity: '3' }, created_at: 3 }),
      makeOp({ op_id: 'free', op_type: 'list_set_quantity', payload: { item_id: 'X', quantity: '5' }, created_at: 4 }),
    ])
    const send = sendMock((op) => (op.op_id === 'add' ? REJ : OK))
    await drainQueue(deps(send))
    expect(send.mock.calls.map((c) => c[0].op_id)).toEqual(['add', 'free'])
    for (const id of ['photo', 'qty']) {
      const row = await db.ops.get(id)
      expect(row).toMatchObject({ status: 'failed', failure_kind: 'dependency', error_code: 'KPS_DEPENDENCY_REJECTED' })
      expect(row?.error_message).toContain('session_add_manual')
      expect(row?.error_message).toContain('KPS_SESSION_NOT_ACTIVE')
    }
    expect(await db.ops.get('free')).toMatchObject({ status: 'done' })
  })

  it('kegagalan menjalar ke operasi yang bergantung pada yang bergantung', async () => {
    await db.ops.bulkAdd([
      makeOp({ op_id: 'a', created_at: 1, status: 'failed', failure_kind: 'rejected', error_code: 'KPS_X' }),
      makeOp({ op_id: 'b', created_at: 2, depends_on: 'a' }),
      makeOp({ op_id: 'c', created_at: 3, depends_on: 'b' }),
    ])
    const send = sendMock()
    await drainQueue(deps(send))
    expect(send).not.toHaveBeenCalled()
    expect((await db.ops.get('b'))?.failure_kind).toBe('dependency')
    expect((await db.ops.get('c'))?.failure_kind).toBe('dependency')
  })

  it('menunggu selama dependensi belum berhasil, lalu dikirim', async () => {
    await db.ops.bulkAdd([
      makeOp({ op_id: 'add', op_type: 'list_add_manual', payload: { id: 'M' }, created_at: 1 }),
      makeOp({ op_id: 'photo', op_type: 'list_set_photo', payload: { item_id: 'M', photo_path: 'p' }, depends_on: 'add', created_at: 2 }),
    ])
    const send = sendMock((op) => (op.op_id === 'add' ? NET : OK))
    await drainQueue(deps(send))
    expect(send.mock.calls.map((c) => c[0].op_id)).toEqual(['add'])
    expect((await db.ops.get('photo'))?.status).toBe('pending')
    clock.advance(5_000)
    await drainQueue(deps(sendMock()))
    expect((await db.ops.get('photo'))?.status).toBe('done')
  })

  it('dependensi yang sudah dibuang menggagalkan operasi lanjutan', async () => {
    await db.ops.add(makeOp({ op_id: 'photo', depends_on: 'hilang' }))
    const send = sendMock()
    await drainQueue(deps(send))
    expect(send).not.toHaveBeenCalled()
    expect(await db.ops.get('photo')).toMatchObject({ status: 'failed', failure_kind: 'dependency', error_code: 'DEPENDENCY_DISCARDED' })
  })

  it('dependensi yang gagal karena batas percobaan menahan, bukan menggagalkan', async () => {
    await db.ops.bulkAdd([
      makeOp({ op_id: 'a', created_at: 1, status: 'failed', failure_kind: 'retry_exhausted' }),
      makeOp({ op_id: 'b', created_at: 2, depends_on: 'a' }),
    ])
    const send = sendMock()
    await drainQueue(deps(send))
    expect(send).not.toHaveBeenCalled()
    expect((await db.ops.get('b'))?.status).toBe('pending')
  })
})

describe('percobaan ulang (SYNC-005, T-16)', () => {
  it('mengikuti jadwal 5 dtk, 30 dtk, 2 mnt, 10 mnt dan berhenti pada pengiriman ke-5', async () => {
    await db.ops.add(makeOp({ op_id: 'a' }))
    const send = sendMock(() => NET)
    const delays = [5_000, 30_000, 120_000, 600_000]
    for (let i = 0; i < 4; i++) {
      await drainQueue(deps(send))
      expect(await db.ops.get('a')).toMatchObject({ status: 'pending', attempts: i + 1, next_attempt_at: clock.now() + delays[i]! })
      clock.advance(delays[i]! - 1)
      await drainQueue(deps(send))
      expect(send).toHaveBeenCalledTimes(i + 1) // belum jatuh tempo
      clock.advance(1)
    }
    const last = await drainQueue(deps(send))
    expect(send).toHaveBeenCalledTimes(5)
    const row = await db.ops.get('a')
    expect(row).toMatchObject({ status: 'failed', failure_kind: 'retry_exhausted', attempts: 5, next_attempt_at: null })
    expect(last.exhausted).toBe(1)
    expect(opBlocksSessionStart(row!)).toBe(true) // FR-045
    await drainQueue(deps(send))
    expect(send).toHaveBeenCalledTimes(5) // tidak dikirim lagi
  })

  it('kegagalan saat offline tidak dihitung sebagai percobaan', async () => {
    await db.ops.add(makeOp({ op_id: 'a' }))
    const send = sendMock(() => {
      online = false
      return NET
    })
    const r = await drainQueue(deps(send))
    expect(r.stoppedBy).toBe('offline')
    expect(await db.ops.get('a')).toMatchObject({ status: 'pending', attempts: 0, next_attempt_at: null })
  })

  it('offline pada awal drain: tidak mengirim dan tidak mengubah apa pun', async () => {
    online = false
    await db.ops.add(makeOp({ op_id: 'a' }))
    const send = sendMock()
    const r = await drainQueue(deps(send))
    expect(r.stoppedBy).toBe('offline')
    expect(send).not.toHaveBeenCalled()
    expect((await db.ops.get('a'))?.attempts).toBe(0)
  })

  it('melaporkan waktu bangun berikutnya', async () => {
    await db.ops.add(makeOp({ op_id: 'a' }))
    const r = await drainQueue(deps(sendMock(() => NET)))
    expect(r.retried).toBe(1)
    expect(r.nextWakeAt).toBe(clock.now() + 5_000)
    const r2 = await drainQueue(deps(sendMock()))
    expect(r2.nextWakeAt).toBe(clock.now() + 5_000) // belum jatuh tempo, tidak dikirim
  })

  it('op_id sama pada setiap pengiriman ulang (SYNC-004)', async () => {
    await db.ops.add(makeOp({ op_id: 'tetap' }))
    const ids: string[] = []
    let n = 0
    const send = sendMock((op) => {
      ids.push(op.op_id)
      return ++n < 3 ? NET : OK
    })
    await drainQueue(deps(send))
    clock.advance(5_000)
    await drainQueue(deps(send))
    clock.advance(30_000)
    await drainQueue(deps(send))
    expect(ids).toEqual(['tetap', 'tetap', 'tetap'])
    expect((await db.ops.get('tetap'))?.status).toBe('done')
  })
})

describe('urutan per barang', () => {
  it('operasi yang menunggu jadwal menahan operasi berikutnya pada barang yang sama saja', async () => {
    await db.ops.bulkAdd([
      makeOp({ op_id: 'a', created_at: 1, payload: { item_id: 'X', quantity: '5' }, next_attempt_at: clock.now() + 5_000 }),
      makeOp({ op_id: 'b', created_at: 2, payload: { item_id: 'X', quantity: '8' } }),
      makeOp({ op_id: 'c', created_at: 3, payload: { item_id: 'Y', quantity: '1' } }),
    ])
    const send = sendMock()
    await drainQueue(deps(send))
    expect(send.mock.calls.map((c) => c[0].op_id)).toEqual(['c'])
  })

  it('operasi gagal batas percobaan menahan operasi berikutnya pada barang yang sama', async () => {
    await db.ops.bulkAdd([
      makeOp({ op_id: 'a', created_at: 1, payload: { item_id: 'X' }, status: 'failed', failure_kind: 'retry_exhausted' }),
      makeOp({ op_id: 'b', created_at: 2, payload: { item_id: 'X' } }),
    ])
    const send = sendMock()
    await drainQueue(deps(send))
    expect(send).not.toHaveBeenCalled()
  })
})

describe('akun dan login', () => {
  it('hanya mengirim operasi pengguna yang sedang login; milik akun lain tetap ada (SYNC-017, BR-037)', async () => {
    await db.ops.bulkAdd([makeOp({ op_id: 'lama', user_id: 'u-lama', created_at: 1 }), makeOp({ op_id: 'baru', created_at: 2 })])
    const send = sendMock()
    await drainQueue(deps(send))
    expect(send.mock.calls.map((c) => c[0].op_id)).toEqual(['baru'])
    expect(await db.ops.get('lama')).toMatchObject({ status: 'pending', user_id: 'u-lama', attempts: 0 })
  })

  it('tanpa pengguna login tidak ada yang dikirim atau dihapus', async () => {
    userId = null
    await db.ops.add(makeOp({ op_id: 'a' }))
    const send = sendMock()
    const r = await drainQueue(deps(send))
    expect(r.stoppedBy).toBe('no_user')
    expect(send).not.toHaveBeenCalled()
    expect(await db.ops.count()).toBe(1)
  })

  it('perlu login berhenti tanpa menghapus antrean dan tanpa memakai percobaan (FR-054)', async () => {
    await db.ops.bulkAdd([makeOp({ op_id: 'a', created_at: 1 }), makeOp({ op_id: 'b', created_at: 2 })])
    const send = sendMock(() => ({ type: 'needs_login', message: 'login ulang' }))
    const r = await drainQueue(deps(send))
    expect(r.stoppedBy).toBe('needs_login')
    expect(send).toHaveBeenCalledTimes(1)
    expect(await db.ops.count()).toBe(2)
    expect(await db.ops.get('a')).toMatchObject({ status: 'pending', attempts: 0 })
  })
})

describe('status syncing sisa (temuan terbuka #1)', () => {
  it('dikembalikan ke pending pada awal drain lalu dikirim', async () => {
    await db.ops.add(makeOp({ op_id: 'sisa', status: 'syncing' }))
    const send = sendMock()
    await drainQueue(deps(send))
    expect(send).toHaveBeenCalledTimes(1)
    expect((await db.ops.get('sisa'))?.status).toBe('done')
  })
})

describe('dengan createSubmitter asli (SYNC-020)', () => {
  const okReply: RpcReply = { data: { op_id: 'x', status: 'diterima', data: {}, replayed: false }, error: null, status: 200 }
  const expired: RpcReply = { data: null, error: { message: 'JWT expired', code: 'PGRST301' }, status: 401 }

  function realSend(replies: RpcReply[], refresh: () => Promise<boolean>) {
    const rpc = vi.fn(async () => replies.shift() ?? okReply)
    const submit = createSubmitter({ rpc, refreshSession: refresh, isOnline: () => online, newId: () => 'tak-dipakai' })
    const send = async (op: QueuedOp) =>
      outcomeFromResult(await submit(op.workspace_id, op.op_type, payloadForSend(op), { opId: op.op_id }))
    return { rpc, send }
  }

  it('401: sesi disegarkan, dikirim ulang, percobaan hanya terpakai satu', async () => {
    await db.ops.add(makeOp({ op_id: 'a' }))
    const refresh = vi.fn(async () => true)
    const { rpc, send } = realSend([expired], refresh)
    await drainQueue(deps(send))
    expect(refresh).toHaveBeenCalledTimes(1)
    expect(rpc).toHaveBeenCalledTimes(2)
    expect(await db.ops.get('a')).toMatchObject({ status: 'done', attempts: 1 })
  })

  it('refresh gagal: drain berhenti, antrean utuh, percobaan tidak terpakai', async () => {
    await db.ops.bulkAdd([makeOp({ op_id: 'a', created_at: 1 }), makeOp({ op_id: 'b', created_at: 2 })])
    const { rpc, send } = realSend([expired, expired], async () => false)
    const r = await drainQueue(deps(send))
    expect(r.stoppedBy).toBe('needs_login')
    expect(rpc).toHaveBeenCalledTimes(1)
    expect(await db.ops.get('a')).toMatchObject({ status: 'pending', attempts: 0 })
    expect(await db.ops.count()).toBe(2)
  })

  it('jawaban ditolak server langsung failed tanpa percobaan ulang', async () => {
    await db.ops.add(makeOp({ op_id: 'a' }))
    const rejected: RpcReply = { data: { op_id: 'a', status: 'ditolak', code: 'KPS_ITEM_MOVED', message: 'pindah' }, error: null, status: 200 }
    const { rpc, send } = realSend([rejected], async () => true)
    await drainQueue(deps(send))
    await drainQueue(deps(send))
    expect(rpc).toHaveBeenCalledTimes(1)
    expect(await db.ops.get('a')).toMatchObject({ status: 'failed', failure_kind: 'rejected', error_code: 'KPS_ITEM_MOVED' })
  })

  it('jaringan putus dicoba ulang; pengiriman ulang memakai op_id yang sama', async () => {
    await db.ops.add(makeOp({ op_id: 'tetap' }))
    const net: RpcReply = { data: null, error: { message: 'TypeError: Failed to fetch' }, status: 0 }
    const { rpc, send } = realSend([net], async () => true)
    await drainQueue(deps(send))
    expect(await db.ops.get('tetap')).toMatchObject({ status: 'pending', attempts: 1, error_code: 'NETWORK' })
    clock.advance(5_000)
    await drainQueue(deps(send))
    const ids = rpc.mock.calls.map((c) => (c as unknown[])[0])
    expect(rpc).toHaveBeenCalledTimes(2)
    expect(ids).toHaveLength(2)
    expect(await db.ops.get('tetap')).toMatchObject({ status: 'done' })
  })
})

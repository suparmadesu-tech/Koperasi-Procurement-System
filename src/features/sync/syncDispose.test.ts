import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('../belanja/rpcDeps', () => ({ sbClient: null, refreshSupabaseSession: async () => true }))
vi.mock('../belanja/sessionErrors', () => ({ sessionMessageForCode: (c: string | null | undefined, m?: string) => m ?? String(c) }))
vi.mock('../belanja/sessionSync', () => ({ requestSessionRefresh: () => undefined }))
vi.mock('../daftar/listSync', () => ({ requestListRefresh: () => undefined }))
vi.mock('../katalog/catalogStore', () => ({ isOnline: () => true }))

import { closeDb, getDb } from '../../lib/db'
import { clearLocalData } from '../../lib/local-data'
import { createMemoryLock } from './drainLock'
import type { SendOutcome } from './outcome'
import { createSyncEngine } from './syncEngine'
import { disposeSyncEngine, getSyncEngine } from './syncRuntime'
import { createClock, deferred, fakeTimers, makeOp, waitFor } from './syncTestkit'

const db = getDb()
const OK: SendOutcome = { type: 'success', replayed: false }
const NET: SendOutcome = { type: 'retryable', code: 'NETWORK', message: 'putus', network: true }

function mk(send: () => Promise<SendOutcome>) {
  const clock = createClock()
  const timers = fakeTimers()
  const sendFn = vi.fn(send)
  const engine = createSyncEngine({
    db,
    now: clock.now,
    isOnline: () => true,
    getUserId: async () => 'u1',
    send: sendFn,
    lock: createMemoryLock(),
    timers,
  })
  return { engine, timers, sendFn }
}

beforeEach(async () => {
  // Uji runtime menutup lalu membuat ulang Dexie, jadi selalu ambil instance yang berlaku.
  await getDb().ops.clear()
})

describe('engine.dispose', () => {
  it('membersihkan timer jadwal ulang dan menolak drain berikutnya', async () => {
    const { engine, timers, sendFn } = mk(async () => NET)
    await db.ops.add(makeOp({ op_id: 'a' }))
    engine.requestDrain()
    await engine.whenIdle()
    const t = timers.last()!
    expect(t.cleared).toBe(false)
    await engine.dispose()
    expect(t.cleared).toBe(true)

    const calls = sendFn.mock.calls.length
    engine.requestDrain()
    engine.handleOnline()
    engine.handleVisibility('visible')
    await engine.whenIdle()
    expect(sendFn).toHaveBeenCalledTimes(calls)
  })

  it('menunggu drain yang sedang berjalan sebelum selesai', async () => {
    const gate = deferred()
    const { engine, sendFn } = mk(async () => {
      await gate.promise
      return OK
    })
    await db.ops.add(makeOp({ op_id: 'a' }))
    engine.requestDrain()
    await waitFor(() => sendFn.mock.calls.length === 1)
    let disposed = false
    const p = engine.dispose().then(() => {
      disposed = true
    })
    await new Promise((r) => setTimeout(r, 20))
    expect(disposed).toBe(false)
    gate.resolve()
    await p
    expect(disposed).toBe(true)
  })

  it('jadwal ulang baru tidak dibuat setelah dispose', async () => {
    const gate = deferred()
    const { engine, timers } = mk(async () => {
      await gate.promise
      return NET
    })
    await db.ops.add(makeOp({ op_id: 'a' }))
    engine.requestDrain()
    await waitFor(async () => (await db.ops.get('a'))?.status === 'syncing')
    const p = engine.dispose()
    gate.resolve()
    await p
    expect(timers.scheduled.filter((s) => !s.cleared)).toHaveLength(0)
  })
})

describe('runtime: engine mengikuti Dexie', () => {
  it('memakai engine yang sama selama Dexie sama, membuat ulang setelah Dexie dibuat ulang', async () => {
    const a = getSyncEngine()
    expect(getSyncEngine()).toBe(a)
    closeDb()
    const b = getSyncEngine()
    expect(b).not.toBe(a)
    const calls = vi.fn()
    a.subscribe(calls)
    a.requestDrain() // engine lama sudah dibuang: tidak ada drain
    await a.whenIdle()
    expect(a.getSnapshot().draining).toBe(false)
    await disposeSyncEngine()
  })

  it('clearLocalData menghentikan engine sebelum Dexie dihapus', async () => {
    const e = getSyncEngine()
    await clearLocalData()
    const next = getSyncEngine()
    expect(next).not.toBe(e)
    e.requestDrain()
    await e.whenIdle()
    expect(e.getSnapshot().lastDrainAt).toBeNull()
    await disposeSyncEngine()
  })
})

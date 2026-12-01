import type { KpsDb } from '../../lib/db'
import { enqueueOp, opBlocksSessionStart } from '../../lib/queue'
import { UNSYNCED_STATUSES, type NewOpInput, type QueuedOp } from '../../lib/queue-types'
import { drainQueue, type DrainStop } from './drain'
import type { DrainLock } from './drainLock'
import type { SendOutcome } from './outcome'

export interface EngineDeps {
  db: KpsDb
  now: () => number
  isOnline: () => boolean
  getUserId: () => Promise<string | null>
  send: (op: QueuedOp) => Promise<SendOutcome>
  lock: DrainLock
  timers: { set: (fn: () => void, ms: number) => unknown; clear: (handle: unknown) => void }
  // Dipanggil setelah server menjawab operasi (diterima atau ditolak), untuk menyelaraskan data lokal (SYNC-009).
  onSettled?: (touchedTypes: string[]) => void
}

// Hanya status operasi di perangkat ini. Tidak menyatakan apa pun tentang perangkat lain (SYNC-013).
export interface QueueSnapshot {
  pending: number
  syncing: number
  failed: number
  // Menghalangi mulai sesi (FR-045).
  blocking: number
  // Operasi milik akun lain di perangkat ini: tidak dikirim, tidak dihapus (SYNC-017, BR-037).
  foreign: number
  draining: boolean
  needsLogin: boolean
  lastDrainAt: number | null
  lastStop: DrainStop | null
  lastError: string | null
}

export type ActionResult = { ok: true } | { ok: false; reason: string }

export interface SyncEngine {
  enqueue(input: NewOpInput): Promise<QueuedOp>
  requestDrain(): void
  whenIdle(): Promise<void>
  getSnapshot(): QueueSnapshot
  subscribe(listener: () => void): () => void
  // Hanya untuk operasi gagal karena batas percobaan (retry_exhausted).
  retryOp(opId: string): Promise<ActionResult>
  // Hanya fungsi; konfirmasi ke pengguna ada di UI.
  discardOp(opId: string): Promise<ActionResult>
  discardForeignOps(): Promise<number>
  // Pemicu (SYNC-002), tanpa Background Sync.
  start(): void
  handleOnline(): void
  handleVisibility(state: string): void
  // Menghentikan engine sebelum Dexie ditutup: timer dibersihkan, drain yang berjalan ditunggu.
  dispose(): Promise<void>
}

const INITIAL: QueueSnapshot = {
  pending: 0,
  syncing: 0,
  failed: 0,
  blocking: 0,
  foreign: 0,
  draining: false,
  needsLogin: false,
  lastDrainAt: null,
  lastStop: null,
  lastError: null,
}

export function createSyncEngine(deps: EngineDeps): SyncEngine {
  const { db } = deps
  let snapshot: QueueSnapshot = INITIAL
  const listeners = new Set<() => void>()
  let running = false
  let rerun = false
  let idle: Promise<void> = Promise.resolve()
  let wakeHandle: unknown = null
  let disposed = false

  const publish = (patch: Partial<QueueSnapshot>) => {
    snapshot = { ...snapshot, ...patch }
    listeners.forEach((l) => l())
  }

  async function safeUserId(): Promise<string | null> {
    try {
      return await deps.getUserId()
    } catch {
      return null
    }
  }

  async function refreshSnapshot(): Promise<void> {
    const userId = await safeUserId()
    const unsynced = await db.ops.where('status').anyOf(UNSYNCED_STATUSES).toArray()
    publish({
      pending: unsynced.filter((o) => o.status === 'pending').length,
      syncing: unsynced.filter((o) => o.status === 'syncing').length,
      failed: unsynced.filter((o) => o.status === 'failed').length,
      blocking: unsynced.filter(opBlocksSessionStart).length,
      foreign: userId === null ? 0 : unsynced.filter((o) => o.user_id !== userId).length,
    })
  }

  function scheduleWake(at: number | null) {
    if (wakeHandle !== null) deps.timers.clear(wakeHandle)
    wakeHandle = null
    if (at === null || disposed) return
    wakeHandle = deps.timers.set(() => {
      wakeHandle = null
      requestDrain()
    }, Math.max(0, at - deps.now()))
  }

  async function drainLoop(): Promise<void> {
    publish({ draining: true })
    try {
      for (;;) {
        rerun = false
        const res = await deps.lock.run(() =>
          drainQueue({
            db,
            now: deps.now,
            isOnline: deps.isOnline,
            getUserId: deps.getUserId,
            send: deps.send,
          }),
        )
        if (!res.acquired) break
        const report = res.value
        scheduleWake(report.nextWakeAt)
        publish({
          lastDrainAt: deps.now(),
          lastStop: report.stoppedBy,
          needsLogin: report.stoppedBy === 'needs_login' || report.stoppedBy === 'no_user',
          lastError: null,
        })
        if (report.touchedTypes.length > 0) deps.onSettled?.(report.touchedTypes)
        await refreshSnapshot()
        if (!rerun) break
      }
    } catch (e) {
      publish({ lastError: e instanceof Error ? e.message : 'Galat tak terduga pada antrean.' })
    } finally {
      // Sinkron dengan pemeriksaan rerun di atas, supaya permintaan yang datang tidak hilang.
      running = false
      publish({ draining: false })
    }
  }

  function runDrain(): Promise<void> {
    if (running) {
      rerun = true
      return idle
    }
    running = true
    idle = drainLoop()
    return idle
  }

  function requestDrain(): void {
    if (disposed) return
    void runDrain()
  }

  return {
    async enqueue(input) {
      const op = await enqueueOp(input, db)
      await refreshSnapshot()
      requestDrain()
      return op
    },
    requestDrain,
    whenIdle: () => idle,
    getSnapshot: () => snapshot,
    subscribe(listener) {
      listeners.add(listener)
      return () => {
        listeners.delete(listener)
      }
    },

    async retryOp(opId) {
      const op = await db.ops.get(opId)
      if (!op) return { ok: false, reason: 'Operasi tidak ditemukan.' }
      if (op.status !== 'failed' || op.failure_kind !== 'retry_exhausted') {
        return { ok: false, reason: 'Hanya operasi yang gagal karena batas percobaan yang dapat dicoba ulang.' }
      }
      await db.ops.update(opId, {
        status: 'pending',
        attempts: 0,
        failure_kind: null,
        error_code: null,
        error_message: null,
        next_attempt_at: null,
        updated_at: deps.now(),
      })
      await refreshSnapshot()
      requestDrain()
      return { ok: true }
    },

    async discardOp(opId) {
      const op = await db.ops.get(opId)
      if (!op) return { ok: false, reason: 'Operasi tidak ditemukan.' }
      const userId = await safeUserId()
      const foreign = userId !== null && op.user_id !== userId
      if (op.status === 'syncing') return { ok: false, reason: 'Operasi sedang dikirim.' }
      if (op.status !== 'failed' && !foreign) {
        return { ok: false, reason: 'Operasi masih menunggu dikirim; hanya operasi gagal yang dapat dibuang.' }
      }
      await db.ops.delete(opId)
      await refreshSnapshot()
      // Operasi yang bergantung padanya akan ditandai gagal pada drain berikutnya.
      requestDrain()
      return { ok: true }
    },

    async discardForeignOps() {
      const userId = await safeUserId()
      if (userId === null) return 0
      const ids = (await db.ops.filter((o) => o.user_id !== userId && o.status !== 'syncing').primaryKeys()) as string[]
      await db.ops.bulkDelete(ids)
      await refreshSnapshot()
      return ids.length
    },

    async dispose() {
      disposed = true
      if (wakeHandle !== null) deps.timers.clear(wakeHandle)
      wakeHandle = null
      await idle
    },

    start: requestDrain,
    handleOnline: requestDrain,
    handleVisibility(state) {
      if (state === 'visible') requestDrain()
    },
  }
}

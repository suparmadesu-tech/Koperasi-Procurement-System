#!/usr/bin/env bash
# Tahap 6A: mesin antrean sinkronisasi (tanpa mengubah layar, submitListOp, atau submitSessionOp).
# Jalankan dari akar repo. Tidak ada berkas lama yang diubah.
set -euo pipefail

die() { echo "BERHENTI: $*" >&2; exit 1; }

# ---------- PREFLIGHT (tidak mengubah apa pun) ----------
command -v node >/dev/null 2>&1 || die "node tidak ditemukan"
command -v python3 >/dev/null 2>&1 || die "python3 tidak ditemukan"
[ -f package.json ] || die "jalankan dari akar repo (package.json tidak ada)"
[ -d src ] || die "folder src tidak ada"
grep -q '"vitest"' package.json || die "vitest tidak ada di package.json"
grep -q '"fake-indexeddb"' package.json || die "fake-indexeddb tidak ada di package.json"
grep -q '"dexie"' package.json || die "dexie tidak ada di package.json"

chk() { # berkas, regex ERE, label
  [ -f "$1" ] || die "berkas tidak ada: $1"
  grep -qE "$2" "$1" || die "tanda tangan tidak cocok di $1: $3"
}

chk src/lib/queue.ts 'export async function enqueueOp\(input: NewOpInput, db: KpsDb = getDb\(\)\): Promise<QueuedOp>' 'enqueueOp'
chk src/lib/queue.ts 'export function opBlocksSessionStart\(op: Pick<QueuedOp, .status. \| .failure_kind.>\): boolean' 'opBlocksSessionStart'
chk src/lib/queue-types.ts 'export type QueuedOp' 'QueuedOp'
chk src/lib/queue-types.ts 'export type NewOpInput' 'NewOpInput'
chk src/lib/queue-types.ts 'export type FailureKind' 'FailureKind'
chk src/lib/queue-types.ts 'export const UNSYNCED_STATUSES: OpStatus\[\]' 'UNSYNCED_STATUSES'
chk src/lib/queue-types.ts "retry_exhausted" 'failure_kind retry_exhausted'
chk src/lib/retry-schedule.ts 'export function planRetry\(attemptsBefore: number, online: boolean\): RetryPlan' 'planRetry'
chk src/lib/sync-errors.ts 'export function classifyOutcome\(result: SendResult, ctx: ClassifyContext\): OutcomeAction' 'classifyOutcome'
chk src/lib/sync-errors.ts 'export function normalizeSendError\(input: unknown, httpStatus\?: number\): SendError' 'normalizeSendError'
chk src/lib/db.ts 'export class KpsDb' 'KpsDb'
chk src/lib/db.ts 'export function getDb\(\): KpsDb' 'getDb'
chk src/lib/db.ts 'declare ops: Table<QueuedOp, string>' 'tabel ops'
chk src/lib/db.ts "ops: 'op_id, status, user_id, created_at, depends_on, \[user_id\+status\]'" 'indeks tabel ops'
chk src/features/daftar/submitCore.ts 'export function createSubmitter\(deps: SubmitDeps\)' 'createSubmitter'
chk src/features/daftar/submitCore.ts 'export interface SubmitDeps' 'SubmitDeps'
chk src/features/daftar/submitCore.ts 'refreshSession: \(\) => Promise<boolean>' 'SubmitDeps.refreshSession'
chk src/features/daftar/submitCore.ts 'messageFor\?: \(code: string \| null \| undefined, serverMessage\?: string\) => string' 'SubmitDeps.messageFor'
chk src/features/daftar/submitCore.ts 'export interface RpcReply' 'RpcReply'
chk src/features/daftar/types.ts 'export (type|interface) ListOpResult' 'ListOpResult'
chk src/features/belanja/sessionRpc.ts 'export function toRpcCall\(a: RpcArgs\): RpcCall' 'toRpcCall'
chk src/features/belanja/rpcDeps.ts 'export const sbClient' 'sbClient'
chk src/features/belanja/rpcDeps.ts 'export async function refreshSupabaseSession\(\): Promise<boolean>' 'refreshSupabaseSession'
SE=$(find src/features/belanja -maxdepth 1 -name 'sessionErrors.*' | head -n1)
[ -n "$SE" ] || die "sessionErrors tidak ditemukan di src/features/belanja"
grep -qE 'export (function|const) sessionMessageForCode' "$SE" || die "sessionMessageForCode tidak diekspor di $SE"
chk src/features/belanja/sessionSync.ts 'export const requestSessionRefresh' 'requestSessionRefresh'
chk src/features/daftar/listSync.ts 'export const requestListRefresh' 'requestListRefresh'
chk src/features/katalog/catalogStore.ts 'export const isOnline' 'isOnline'

NEW_FILES="
src/features/sync/outcome.ts
src/features/sync/opPayload.ts
src/features/sync/refreshTargets.ts
src/features/sync/drainLock.ts
src/features/sync/drainRules.ts
src/features/sync/drain.ts
src/features/sync/syncEngine.ts
src/features/sync/syncRuntime.ts
src/features/sync/syncTestkit.ts
src/features/sync/outcome.test.ts
src/features/sync/drain.test.ts
src/features/sync/syncEngine.test.ts
"
for f in $NEW_FILES; do
  [ ! -e "$f" ] || die "sudah ada, tidak ditimpa: $f"
done
echo "Preflight lolos."

# ---------- TULIS BERKAS BARU (tidak ada patch pada berkas lama) ----------
mkdir -p src/features/sync
put() { cat > "$1"; echo "dibuat: $1"; }

put src/features/sync/outcome.ts <<'KPS_EOF'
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
KPS_EOF

put src/features/sync/opPayload.ts <<'KPS_EOF'
import type { QueuedOp } from '../../lib/queue-types'
import { toRpcCall } from '../belanja/sessionRpc'

// depends_on hanya dikenal kps_apply_op (DB Bagian 3, bagian 5). RPC langsung (mulai, akhiri,
// batalkan, tambah katalog ke sesi) tidak memilikinya, jadi tidak dikirim ke sana. Klien tetap
// menahan operasi yang bergantung; server hanya lapisan kedua (SYNC-018).
export function payloadForSend(
  op: Pick<QueuedOp, 'op_id' | 'op_type' | 'payload' | 'depends_on' | 'workspace_id'>,
): Record<string, unknown> {
  if (!op.depends_on) return op.payload
  const route = toRpcCall({
    p_workspace_id: op.workspace_id,
    p_op_id: op.op_id,
    p_op_type: op.op_type,
    p_payload: op.payload,
  })
  return route.fn === 'kps_apply_op' ? { ...op.payload, depends_on: op.depends_on } : op.payload
}
KPS_EOF

put src/features/sync/refreshTargets.ts <<'KPS_EOF'
const BOTH = ['kps_start_session', 'kps_end_session', 'kps_cancel_session']

// Data lokal mana yang perlu diselaraskan setelah server menjawab (SYNC-009).
export function refreshTargets(opTypes: readonly string[]): { list: boolean; session: boolean } {
  let list = false
  let session = false
  for (const t of opTypes) {
    if (BOTH.includes(t)) {
      list = true
      session = true
    } else if (t.startsWith('list_') || t === 'add_catalog_to_list') {
      list = true
    } else if (t.startsWith('session_') || t === 'kps_add_catalog_to_session') {
      session = true
    } else {
      // tipe tidak dikenal: selaraskan keduanya, lebih aman daripada tertinggal
      list = true
      session = true
    }
  }
  return { list, session }
}
KPS_EOF

put src/features/sync/drainLock.ts <<'KPS_EOF'
// Satu drain pada satu waktu (SYNC-002). Pemegang kunci saja yang boleh mengirim dan
// mengembalikan status syncing sisa sesi lama.
export type LockResult<T> = { acquired: true; value: T } | { acquired: false }

export interface DrainLock {
  run<T>(fn: () => Promise<T>): Promise<LockResult<T>>
}

export function createMemoryLock(): DrainLock {
  let held = false
  return {
    async run<T>(fn: () => Promise<T>): Promise<LockResult<T>> {
      if (held) return { acquired: false }
      held = true
      try {
        return { acquired: true, value: await fn() }
      } finally {
        held = false
      }
    },
  }
}

export interface LockManagerLike {
  request<T>(name: string, options: { ifAvailable: boolean }, callback: (lock: unknown | null) => Promise<T>): Promise<T>
}

export const DRAIN_LOCK_NAME = 'kps-sync-drain'

// navigator.locks bila ada (menjaga dua tab atau PWA dan peramban); jika tidak, kunci dalam memori.
export function createWebLock(
  manager: LockManagerLike | null | undefined,
  fallback: DrainLock = createMemoryLock(),
): DrainLock {
  if (!manager) return fallback
  return {
    run<T>(fn: () => Promise<T>): Promise<LockResult<T>> {
      return manager.request<LockResult<T>>(
        DRAIN_LOCK_NAME,
        { ifAvailable: true },
        async (lock): Promise<LockResult<T>> => (lock ? { acquired: true, value: await fn() } : { acquired: false }),
      )
    },
  }
}
KPS_EOF

put src/features/sync/drainRules.ts <<'KPS_EOF'
import type { FailureKind, QueuedOp } from '../../lib/queue-types'

const REJECTION_KINDS: readonly FailureKind[] = ['rejected', 'invalid', 'forbidden', 'dependency']

// Operasi yang membuat barang. Operasi lanjutan pada barang itu bergantung padanya (T-17).
export const CREATOR_OP_TYPES: readonly string[] = ['list_add_manual', 'session_add_manual']

// Barang yang disentuh operasi (payload.item_id, atau payload.id pada operasi pembuat).
export function targetKey(op: Pick<QueuedOp, 'op_type' | 'payload'>): string | null {
  const p = op.payload
  if (typeof p.item_id === 'string' && p.item_id !== '') return p.item_id
  if (CREATOR_OP_TYPES.includes(op.op_type) && typeof p.id === 'string' && p.id !== '') return p.id
  return null
}

export interface DependencyFailure {
  code: string
  message: string
}

function evaluateDependencies(
  op: QueuedOp,
  active: readonly QueuedOp[],
  explicit: ReadonlyMap<string, QueuedOp | undefined>,
): { fail: DependencyFailure | null; waiting: boolean } {
  const deps: Array<QueuedOp | null> = []
  if (op.depends_on) deps.push(explicit.get(op.depends_on) ?? null)

  const key = targetKey(op)
  if (key !== null && !CREATOR_OP_TYPES.includes(op.op_type)) {
    for (const c of active) {
      if (
        c.op_id !== op.op_id &&
        CREATOR_OP_TYPES.includes(c.op_type) &&
        c.workspace_id === op.workspace_id &&
        c.created_at < op.created_at &&
        c.payload.id === key &&
        !deps.some((d) => d !== null && d.op_id === c.op_id)
      ) {
        deps.push(c)
      }
    }
  }

  let waiting = false
  for (const d of deps) {
    if (d === null) {
      return {
        fail: {
          code: 'DEPENDENCY_DISCARDED',
          message: 'Tidak dikirim karena operasi yang diandalkan sudah dibuang dari antrean.',
        },
        waiting: false,
      }
    }
    if (d.status === 'failed' && d.failure_kind !== null && REJECTION_KINDS.includes(d.failure_kind)) {
      const code = d.error_code ? ` dengan kode ${d.error_code}` : ''
      return {
        fail: {
          code: 'KPS_DEPENDENCY_REJECTED',
          message: `Tidak dikirim karena operasi yang diandalkan (${d.op_type}) ditolak${code}.`,
        },
        waiting: false,
      }
    }
    if (d.status !== 'done') waiting = true
  }
  return { fail: null, waiting }
}

export type Decision =
  | { kind: 'send'; op: QueuedOp }
  | { kind: 'fail_dependency'; op: QueuedOp; failure: DependencyFailure }
  | { kind: 'none'; nextWakeAt: number | null }

// Memilih langkah berikutnya dari antrean aktif (pending, syncing, failed) urut created_at.
// Operasi milik akun lain diabaikan (SYNC-017). Urutan per barang dijaga: operasi yang menunggu
// jadwal, menunggu dependensi, atau gagal karena batas percobaan menahan operasi berikutnya pada
// barang yang sama, supaya "perubahan terakhir menang" (SYNC-015) tidak terbalik.
export function decideNext(
  active: readonly QueuedOp[],
  explicit: ReadonlyMap<string, QueuedOp | undefined>,
  userId: string,
  now: number,
): Decision {
  const blocked = new Set<string>()
  let wake: number | null = null

  for (const op of active) {
    if (op.user_id !== userId) continue
    const key = targetKey(op)

    if (op.status === 'failed') {
      if (op.failure_kind === 'retry_exhausted' && key !== null) blocked.add(key)
      continue
    }
    if (op.status === 'syncing') {
      if (key !== null) blocked.add(key)
      continue
    }
    if (op.status !== 'pending') continue

    const dep = evaluateDependencies(op, active, explicit)
    if (dep.fail) return { kind: 'fail_dependency', op, failure: dep.fail }

    if (op.next_attempt_at !== null && op.next_attempt_at > now) {
      wake = wake === null ? op.next_attempt_at : Math.min(wake, op.next_attempt_at)
      if (key !== null) blocked.add(key)
      continue
    }
    if (dep.waiting || (key !== null && blocked.has(key))) {
      if (key !== null) blocked.add(key)
      continue
    }
    return { kind: 'send', op }
  }
  return { kind: 'none', nextWakeAt: wake }
}
KPS_EOF

put src/features/sync/drain.ts <<'KPS_EOF'
import type { KpsDb } from '../../lib/db'
import type { QueuedOp } from '../../lib/queue-types'
import { planRetry } from '../../lib/retry-schedule'
import { decideNext } from './drainRules'
import type { SendOutcome } from './outcome'

export type DrainStop = 'empty' | 'offline' | 'needs_login' | 'no_user' | 'unavailable'

export interface DrainDeps {
  db: KpsDb
  now: () => number
  isOnline: () => boolean
  getUserId: () => Promise<string | null>
  // Satu pengiriman dengan op_id milik operasi itu. Tidak boleh melempar galat.
  send: (op: QueuedOp) => Promise<SendOutcome>
}

export interface DrainReport {
  stoppedBy: DrainStop
  sent: number
  succeeded: number
  rejected: number
  retried: number
  exhausted: number
  dependencyFailed: number
  // Tipe operasi yang sudah dijawab server (diterima atau ditolak): bahan untuk menyelaraskan data lokal.
  touchedTypes: string[]
  nextWakeAt: number | null
}

const MAX_STEPS = 100_000

// Harus dipanggil oleh pemegang kunci drain. Status syncing yang tersisa pada awal drain pasti
// sisa sesi lama (pengirim lain akan memegang kunci), jadi dikembalikan ke pending di sini saja.
export async function drainQueue(deps: DrainDeps): Promise<DrainReport> {
  const { db } = deps
  const report: DrainReport = {
    stoppedBy: 'empty',
    sent: 0,
    succeeded: 0,
    rejected: 0,
    retried: 0,
    exhausted: 0,
    dependencyFailed: 0,
    touchedTypes: [],
    nextWakeAt: null,
  }

  await db.ops.where('status').equals('syncing').modify({ status: 'pending', updated_at: deps.now() })

  if (!deps.isOnline()) {
    report.stoppedBy = 'offline'
    return report
  }
  const userId = await deps.getUserId()
  if (!userId) {
    report.stoppedBy = 'no_user'
    return report
  }

  for (let step = 0; step < MAX_STEPS; step++) {
    if (!deps.isOnline()) {
      report.stoppedBy = 'offline'
      return report
    }

    const active = await db.ops.where('status').anyOf(['pending', 'syncing', 'failed']).sortBy('created_at')
    const depIds = Array.from(
      new Set(active.filter((o) => o.user_id === userId && o.depends_on !== null).map((o) => o.depends_on as string)),
    )
    const rows = depIds.length > 0 ? await db.ops.bulkGet(depIds) : []
    const explicit = new Map<string, QueuedOp | undefined>(depIds.map((id, i) => [id, rows[i]]))

    const decision = decideNext(active, explicit, userId, deps.now())

    if (decision.kind === 'none') {
      report.stoppedBy = 'empty'
      report.nextWakeAt = decision.nextWakeAt
      return report
    }

    if (decision.kind === 'fail_dependency') {
      await db.ops.update(decision.op.op_id, {
        status: 'failed',
        failure_kind: 'dependency',
        error_code: decision.failure.code,
        error_message: decision.failure.message,
        next_attempt_at: null,
        updated_at: deps.now(),
      })
      report.dependencyFailed += 1
      continue
    }

    const op = decision.op
    await db.ops.update(op.op_id, { status: 'syncing', updated_at: deps.now() })
    report.sent += 1

    let outcome: SendOutcome
    try {
      outcome = await deps.send(op)
    } catch (e) {
      outcome = {
        type: 'retryable',
        code: 'SERVER_ERROR',
        message: e instanceof Error ? e.message : 'Galat tak terduga saat mengirim.',
        network: false,
      }
    }
    const t = deps.now()

    switch (outcome.type) {
      case 'success':
        await db.ops.update(op.op_id, {
          status: 'done',
          attempts: op.attempts + 1,
          failure_kind: null,
          error_code: null,
          error_message: null,
          next_attempt_at: null,
          updated_at: t,
        })
        report.succeeded += 1
        report.touchedTypes.push(op.op_type)
        break

      case 'rejected':
        await db.ops.update(op.op_id, {
          status: 'failed',
          attempts: op.attempts + 1,
          failure_kind: outcome.kind,
          error_code: outcome.code,
          error_message: outcome.message,
          next_attempt_at: null,
          updated_at: t,
        })
        report.rejected += 1
        report.touchedTypes.push(op.op_type)
        break

      case 'retryable': {
        const plan = planRetry(op.attempts, deps.isOnline())
        const err = { error_code: outcome.code, error_message: outcome.message }
        if (plan.kind === 'wait_online') {
          await db.ops.update(op.op_id, { status: 'pending', next_attempt_at: null, updated_at: t, ...err })
          report.stoppedBy = 'offline'
          return report
        }
        if (plan.kind === 'retry_after') {
          await db.ops.update(op.op_id, {
            status: 'pending',
            attempts: plan.attempts,
            next_attempt_at: t + plan.delayMs,
            updated_at: t,
            ...err,
          })
          report.retried += 1
        } else {
          await db.ops.update(op.op_id, {
            status: 'failed',
            attempts: plan.attempts,
            failure_kind: 'retry_exhausted',
            next_attempt_at: null,
            updated_at: t,
            ...err,
          })
          report.exhausted += 1
        }
        break
      }

      case 'needs_login':
      case 'offline':
      case 'unavailable': {
        // Operasi tidak hilang dan percobaannya tidak terpakai.
        const err =
          outcome.type === 'offline' ? {} : { error_code: outcome.type.toUpperCase(), error_message: outcome.message }
        await db.ops.update(op.op_id, { status: 'pending', updated_at: t, ...err })
        report.stoppedBy = outcome.type === 'needs_login' ? 'needs_login' : outcome.type
        return report
      }
    }
  }
  return report
}
KPS_EOF

put src/features/sync/syncEngine.ts <<'KPS_EOF'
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
    if (at === null) return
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

    start: requestDrain,
    handleOnline: requestDrain,
    handleVisibility(state) {
      if (state === 'visible') requestDrain()
    },
  }
}
KPS_EOF

put src/features/sync/syncRuntime.ts <<'KPS_EOF'
import type { SupabaseClient } from '@supabase/supabase-js'
import { getDb } from '../../lib/db'
import { refreshSupabaseSession, sbClient } from '../belanja/rpcDeps'
import { sessionMessageForCode } from '../belanja/sessionErrors'
import { toRpcCall } from '../belanja/sessionRpc'
import { requestSessionRefresh } from '../belanja/sessionSync'
import { requestListRefresh } from '../daftar/listSync'
import { createSubmitter } from '../daftar/submitCore'
import { isOnline } from '../katalog/catalogStore'
import { createWebLock, type LockManagerLike } from './drainLock'
import { payloadForSend } from './opPayload'
import { outcomeFromResult, type SendOutcome } from './outcome'
import { refreshTargets } from './refreshTargets'
import { createSyncEngine, type SyncEngine } from './syncEngine'
import type { QueuedOp } from '../../lib/queue-types'

// Pengikat tipis ke dunia nyata. Memakai pemanggil RPC dan klasifikasi galat yang sudah ada
// (createSubmitter, toRpcCall, classifyOutcome di dalamnya); tidak ada pemanggil RPC baru.
const submit = createSubmitter({
  rpc: async (args) => {
    if (!sbClient) throw new Error('NO_CLIENT')
    const call = toRpcCall(args)
    const res = await (sbClient as SupabaseClient).rpc(call.fn, call.args)
    return { data: res.data as unknown, error: res.error as unknown, status: res.status }
  },
  refreshSession: refreshSupabaseSession,
  isOnline,
  newId: () => crypto.randomUUID(),
  messageFor: sessionMessageForCode,
  offlineMessage: 'Anda sedang offline. Perubahan akan dikirim saat koneksi tersedia.',
})

async function send(op: QueuedOp): Promise<SendOutcome> {
  if (!sbClient) return { type: 'unavailable', message: 'Supabase belum dikonfigurasi.' }
  // Pengiriman ulang memakai op_id yang sama: server menjawab replay tanpa memproses ulang (SYNC-004).
  const result = await submit(op.workspace_id, op.op_type, payloadForSend(op), { opId: op.op_id })
  return outcomeFromResult(result)
}

async function currentUserId(): Promise<string | null> {
  if (!sbClient) return null
  try {
    const { data } = await sbClient.auth.getSession()
    return data.session?.user.id ?? null
  } catch {
    return null
  }
}

let engine: SyncEngine | null = null

export function getSyncEngine(): SyncEngine {
  if (engine) return engine
  const locks = (typeof navigator !== 'undefined' ? (navigator as unknown as { locks?: LockManagerLike }).locks : undefined) ?? null
  engine = createSyncEngine({
    db: getDb(),
    now: () => Date.now(),
    isOnline,
    getUserId: currentUserId,
    send,
    lock: createWebLock(locks),
    timers: {
      set: (fn, ms) => window.setTimeout(fn, ms),
      clear: (handle) => window.clearTimeout(handle as number),
    },
    onSettled: (types) => {
      const t = refreshTargets(types)
      if (t.list) requestListRefresh()
      if (t.session) requestSessionRefresh()
    },
  })
  return engine
}

// Pemicu SYNC-002: dibuka, kembali aktif, online. Dipanggil dari 6B; belum dipasang di aplikasi.
export function startSyncRuntime(): () => void {
  const e = getSyncEngine()
  const onOnline = () => e.handleOnline()
  const onVisible = () => e.handleVisibility(document.visibilityState)
  window.addEventListener('online', onOnline)
  document.addEventListener('visibilitychange', onVisible)
  e.start()
  return () => {
    window.removeEventListener('online', onOnline)
    document.removeEventListener('visibilitychange', onVisible)
  }
}
KPS_EOF

put src/features/sync/syncTestkit.ts <<'KPS_EOF'
import type { QueuedOp } from '../../lib/queue-types'

// Alat bantu uji: bukan bagian aplikasi.
let seq = 0

export function makeOp(p: Partial<QueuedOp> = {}): QueuedOp {
  seq += 1
  const created = p.created_at ?? 1_000_000 + seq
  return {
    op_id: `op-${seq}`,
    op_type: 'list_set_quantity',
    payload: { item_id: `item-${seq}`, quantity: '1' },
    status: 'pending',
    attempts: 0,
    depends_on: null,
    created_at: created,
    user_id: 'u1',
    workspace_id: 'w1',
    failure_kind: null,
    error_code: null,
    error_message: null,
    next_attempt_at: null,
    updated_at: created,
    ...p,
  }
}

export function createClock(start = 50_000_000) {
  let t = start
  return {
    now: () => t,
    advance(ms: number) {
      t += ms
    },
  }
}

export function deferred<T = void>() {
  let resolve!: (v: T) => void
  const promise = new Promise<T>((r) => {
    resolve = r
  })
  return { promise, resolve }
}

export async function waitFor(cond: () => boolean | Promise<boolean>, timeoutMs = 2000): Promise<void> {
  const start = Date.now()
  while (!(await cond())) {
    if (Date.now() - start > timeoutMs) throw new Error('waitFor: waktu habis')
    await new Promise((r) => setTimeout(r, 5))
  }
}

export function fakeTimers() {
  const scheduled: Array<{ fn: () => void; ms: number; handle: number; cleared: boolean }> = []
  return {
    scheduled,
    set(fn: () => void, ms: number): unknown {
      const handle = scheduled.length + 1
      scheduled.push({ fn, ms, handle, cleared: false })
      return handle
    },
    clear(handle: unknown) {
      const s = scheduled.find((x) => x.handle === handle)
      if (s) s.cleared = true
    },
    last() {
      return scheduled[scheduled.length - 1]
    },
  }
}
KPS_EOF

put src/features/sync/outcome.test.ts <<'KPS_EOF'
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
KPS_EOF

put src/features/sync/drain.test.ts <<'KPS_EOF'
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
KPS_EOF

put src/features/sync/syncEngine.test.ts <<'KPS_EOF'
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
KPS_EOF

# ---------- VERIFIKASI ----------
echo "--- tsc ---"
npx tsc --noEmit -p .
echo "--- vitest ---"
npx vitest run
echo "SELESAI: Tahap 6A. Tempel keluaran tsc dan vitest ke chat."

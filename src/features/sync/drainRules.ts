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

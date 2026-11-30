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

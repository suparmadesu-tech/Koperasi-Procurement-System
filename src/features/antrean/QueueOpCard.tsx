import { useRef, useState } from 'react'
import ConfirmDialog from '../../components/ConfirmDialog'
import { btnSecondary } from '../../components/ui'
import type { QueuedOp } from '../../lib/queue-types'
import type { ActionResult } from '../sync/syncEngine'
import { actionsFor, describeOp, planDiscard, statusText, type NameLookup } from './queueView'

export function QueueOpCard({
  op,
  names,
  onRetry,
  onDiscard,
}: {
  op: QueuedOp
  names: NameLookup
  onRetry: (opId: string) => Promise<ActionResult>
  onDiscard: (opId: string) => Promise<ActionResult>
}) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [confirming, setConfirming] = useState(false)
  const locked = useRef(false)

  const text = describeOp(op, names)
  const status = statusText(op)
  const actions = actionsFor(op)
  const plan = planDiscard(text)

  async function run(fn: (opId: string) => Promise<ActionResult>) {
    if (locked.current) return
    locked.current = true
    setBusy(true)
    setError(null)
    try {
      const r = await fn(op.op_id)
      if (!r.ok) setError(r.reason)
    } finally {
      locked.current = false
      setBusy(false)
    }
  }

  if (!status) return null
  const failed = status.kind === 'failed'

  return (
    <li className="space-y-2 rounded-md bg-white p-3 ring-1 ring-black/20">
      <div>
        <p className="font-semibold">{text.title}</p>
        {text.summary ? <p className="break-words text-sm">{text.summary}</p> : null}
      </div>
      <div role={failed ? 'alert' : 'status'} className={`space-y-0.5 text-sm ${failed ? 'text-red-900' : ''}`}>
        <p className="font-semibold">{status.label}</p>
        {status.reason ? <p className="break-words">{status.reason}</p> : null}
        {status.attemptsText ? <p>{status.attemptsText}</p> : null}
        {status.nextText ? <p>{status.nextText}</p> : null}
      </div>
      {error ? (
        <p role="alert" className="break-words text-sm text-red-900">
          {error}
        </p>
      ) : null}
      {actions.canRetry || actions.canDiscard ? (
        <div className="flex flex-wrap gap-2">
          {actions.canRetry ? (
            <button type="button" className={btnSecondary} disabled={busy} onClick={() => void run(onRetry)}>
              Coba lagi
            </button>
          ) : null}
          {actions.canDiscard ? (
            <button type="button" className={btnSecondary} disabled={busy} onClick={() => setConfirming(true)}>
              Buang
            </button>
          ) : null}
        </div>
      ) : null}
      <ConfirmDialog
        open={confirming}
        title={plan.title}
        message={plan.message}
        confirmLabel={plan.confirmLabel}
        cancelLabel={plan.cancelLabel}
        onConfirm={() => {
          setConfirming(false)
          void run(onDiscard)
        }}
        onCancel={() => setConfirming(false)}
      />
    </li>
  )
}

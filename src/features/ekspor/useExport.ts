import { useCallback, useEffect, useRef, useState } from 'react'
import { callExport } from './exportApi'
import { createRunLock, type ExportFailure, type ExportFormat, type ParsedExport, type RunLock } from './exportLogic'

// Data ekspor hanya di memori komponen: tidak ke Dexie dan tidak ke localStorage.
export type ExportState =
  | { phase: 'idle' }
  | { phase: 'loading'; format: ExportFormat }
  | { phase: 'done'; format: ExportFormat; answer: ParsedExport }
  | { phase: 'error'; format: ExportFormat; failure: ExportFailure }

export function useExport(workspaceId: string) {
  const [state, setState] = useState<ExportState>({ phase: 'idle' })
  const lockRef = useRef<RunLock | null>(null)
  if (lockRef.current === null) lockRef.current = createRunLock()
  const alive = useRef(true)

  useEffect(() => {
    alive.current = true
    return () => {
      alive.current = false
    }
  }, [])

  const run = useCallback(
    async (format: ExportFormat) => {
      const lock = lockRef.current
      if (!lock || !lock.tryAcquire()) return
      setState({ phase: 'loading', format })
      try {
        const outcome = await callExport(workspaceId, format)
        if (!alive.current) return
        setState(
          outcome.ok
            ? { phase: 'done', format, answer: outcome.answer }
            : { phase: 'error', format, failure: outcome.failure },
        )
      } finally {
        lock.release()
      }
    },
    [workspaceId],
  )

  return { state, run }
}

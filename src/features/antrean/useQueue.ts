import { useEffect, useMemo, useState, useSyncExternalStore } from 'react'
import { describeError } from '../katalog/catalogStore'
import { getSyncEngine } from '../sync/syncRuntime'
import { queueCountsQuery, queueQuery, type QueueCounts, type QueueData } from './queueStore'

// data bernilai null selama pembacaan pertama dari Dexie belum selesai.
export function useQueue(userId: string | null) {
  const [data, setData] = useState<QueueData | null>(null)
  const [readError, setReadError] = useState<string | null>(null)
  useEffect(() => {
    if (!userId) {
      setData(null)
      return undefined
    }
    const sub = queueQuery(userId).subscribe({
      next: (v) => {
        setData(v)
        setReadError(null)
      },
      error: (e) => setReadError(describeError(e)),
    })
    return () => sub.unsubscribe()
  }, [userId])
  return { data, readError }
}

export function useQueueCounts(userId: string | null): QueueCounts | null {
  const [counts, setCounts] = useState<QueueCounts | null>(null)
  useEffect(() => {
    if (!userId) {
      setCounts(null)
      return undefined
    }
    const sub = queueCountsQuery(userId).subscribe({ next: setCounts, error: () => setCounts(null) })
    return () => sub.unsubscribe()
  }, [userId])
  return counts
}

// Keadaan mesin (mengirim, butuh login, galat). Hitungan operasi tidak diambil dari sini.
export function useEngine() {
  const engine = useMemo(() => getSyncEngine(), [])
  const snapshot = useSyncExternalStore(engine.subscribe, engine.getSnapshot, engine.getSnapshot)
  return { engine, snapshot }
}

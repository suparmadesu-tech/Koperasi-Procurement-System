import { liveQuery } from 'dexie'
import { useEffect, useMemo, useState } from 'react'
import { getDb } from '../../lib/db'
import type { QueuedOp } from '../../lib/queue-types'
import { describeError } from '../katalog/catalogStore'
import { getListRunStartedAt } from './listSync'
import { isListOp } from './listOverlay'
import type { ListItemRow } from './types'
import type { RefreshMark } from './overlaySettle'

const DONE_LOOKBACK_MS = 7 * 24 * 60 * 60 * 1000

// Operasi daftar milik pengguna ini: yang belum tersimpan di server, ditambah yang baru dijawab server.
export function listOpsQuery(userId: string, workspaceId: string, now: number) {
  return liveQuery(async (): Promise<QueuedOp[]> => {
    const db = getDb()
    const mine = (o: QueuedOp) => o.user_id === userId && o.workspace_id === workspaceId && isListOp(o)
    const open = await db.ops.where('status').anyOf(['pending', 'syncing', 'failed']).filter(mine).toArray()
    const done = await db.ops
      .where('created_at')
      .above(now - DONE_LOOKBACK_MS)
      .filter((o) => o.status === 'done' && mine(o))
      .toArray()
    return [...open, ...done]
  })
}

// ops bernilai null selama pembacaan pertama dari Dexie belum selesai.
export function useListOps(userId: string | null, workspaceId: string | null) {
  const [ops, setOps] = useState<QueuedOp[] | null>(null)
  const [readError, setReadError] = useState<string | null>(null)

  useEffect(() => {
    if (!userId || !workspaceId) {
      setOps(null)
      return undefined
    }
    const sub = listOpsQuery(userId, workspaceId, Date.now()).subscribe({
      next: (value) => {
        setOps(value)
        setReadError(null)
      },
      error: (e) => setReadError(describeError(e)),
    })
    return () => sub.unsubscribe()
  }, [userId, workspaceId])

  return { ops, readError }
}

// Dibaca saat render: komponen dirender ulang oleh perubahan status penyelarasan dan baris daftar.
export function useRefreshMark(items: ListItemRow[] | null): RefreshMark {
  const [itemsChangedAt, setItemsChangedAt] = useState<number | null>(null)
  useEffect(() => {
    if (items !== null) setItemsChangedAt(Date.now())
  }, [items])
  const startedAt = getListRunStartedAt()
  return useMemo(() => ({ startedAt, itemsChangedAt }), [startedAt, itemsChangedAt])
}

import { useCallback, useEffect, useRef, useState } from 'react'
import type { SessionItemRow, SessionRow } from '../belanja/types'
import { describeError, isOnline } from '../katalog/catalogStore'
import type { SyncState } from '../katalog/catalogSync'
import { fetchHistoryPage, fetchProfileNames, fetchSessionDetail } from './historyStore'
import { mergePages, nameIds, splitPage } from './historyView'

const INITIAL: SyncState = { status: 'idle', lastSyncedAt: null, error: null }

export function useHistoryList(workspaceId: string) {
  const [rows, setRows] = useState<SessionRow[]>([])
  const [hasMore, setHasMore] = useState(false)
  const [sync, setSync] = useState<SyncState>(INITIAL)
  const [loadingMore, setLoadingMore] = useState(false)
  const [moreError, setMoreError] = useState<string | null>(null)
  const gen = useRef(0)
  const offset = useRef(0)

  const reload = useCallback(async () => {
    const my = ++gen.current
    setMoreError(null)
    setLoadingMore(false)
    if (!isOnline()) {
      setSync((s) => ({ ...s, status: 'offline', error: null }))
      return
    }
    setSync((s) => ({ ...s, status: 'syncing', error: null }))
    try {
      const page = splitPage(await fetchHistoryPage(workspaceId, 0))
      if (my !== gen.current) return
      offset.current = page.rows.length
      setRows(mergePages([], page.rows))
      setHasMore(page.hasMore)
      setSync({ status: 'ok', lastSyncedAt: new Date().toISOString(), error: null })
    } catch (e) {
      if (my !== gen.current) return
      setSync((s) => ({ ...s, status: isOnline() ? 'error' : 'offline', error: describeError(e) }))
    }
  }, [workspaceId])

  const loadMore = useCallback(async () => {
    if (loadingMore || !hasMore) return
    const my = gen.current
    if (!isOnline()) {
      setMoreError('Offline. Sambungkan internet lalu coba lagi.')
      return
    }
    setLoadingMore(true)
    setMoreError(null)
    try {
      const page = splitPage(await fetchHistoryPage(workspaceId, offset.current))
      if (my !== gen.current) return
      offset.current += page.rows.length
      setRows((prev) => mergePages(prev, page.rows))
      setHasMore(page.hasMore)
    } catch (e) {
      if (my === gen.current) setMoreError(describeError(e))
    } finally {
      if (my === gen.current) setLoadingMore(false)
    }
  }, [workspaceId, hasMore, loadingMore])

  useEffect(() => {
    void reload()
  }, [reload])

  return { rows, hasMore, sync, loadingMore, moreError, reload, loadMore }
}

export function useHistoryDetail(workspaceId: string, sessionId: string | null) {
  const [data, setData] = useState<{ session: SessionRow | null; items: SessionItemRow[] }>({
    session: null,
    items: [],
  })
  const [sync, setSync] = useState<SyncState>(INITIAL)
  const [names, setNames] = useState<Record<string, string>>({})
  const gen = useRef(0)

  const reload = useCallback(async () => {
    const my = ++gen.current
    if (sessionId === null) return
    if (!isOnline()) {
      setSync((s) => ({ ...s, status: 'offline', error: null }))
      return
    }
    setSync((s) => ({ ...s, status: 'syncing', error: null }))
    try {
      const result = await fetchSessionDetail(workspaceId, sessionId)
      if (my !== gen.current) return
      setData(result)
      setSync({ status: 'ok', lastSyncedAt: new Date().toISOString(), error: null })
      if (result.session) {
        // Nama menyusul tanpa memengaruhi status memuat riwayat.
        void fetchProfileNames(nameIds(result.session)).then((map) => {
          if (my === gen.current) setNames(map)
        })
      }
    } catch (e) {
      if (my !== gen.current) return
      setSync((s) => ({ ...s, status: isOnline() ? 'error' : 'offline', error: describeError(e) }))
    }
  }, [workspaceId, sessionId])

  useEffect(() => {
    void reload()
  }, [reload])

  return { session: data.session, items: data.items, names, sync, reload }
}

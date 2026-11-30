import type { SupabaseClient } from '@supabase/supabase-js'
import { supabase } from '../../lib/supabase'
import { toSessionItemRow, toSessionRow } from '../belanja/rows'
import { SESSION_COLUMNS, SESSION_ITEM_COLUMNS } from '../belanja/sessionStore'
import type { ServerSession, ServerSessionItem, SessionItemRow, SessionRow } from '../belanja/types'
import { HISTORY_PAGE_SIZE, buildNameMap } from './historyView'

const sb = supabase as unknown as SupabaseClient

const ITEM_PAGE_SIZE = 1000

// Hanya SELECT langsung ke server (tanpa Dexie, tanpa RPC, tanpa tulis).
// Meminta satu baris lebih dari ukuran halaman agar tahu masih ada halaman berikutnya.
export async function fetchHistoryPage(workspaceId: string, offset: number): Promise<SessionRow[]> {
  const { data, error } = await sb
    .from('shopping_sessions')
    .select(SESSION_COLUMNS)
    .eq('workspace_id', workspaceId)
    .eq('status', 'completed')
    .order('ended_at', { ascending: false, nullsFirst: false })
    .order('id', { ascending: false })
    .range(offset, offset + HISTORY_PAGE_SIZE)
  if (error) throw error
  return ((data ?? []) as unknown as ServerSession[]).map(toSessionRow)
}

export async function fetchSessionDetail(
  workspaceId: string,
  sessionId: string,
): Promise<{ session: SessionRow | null; items: SessionItemRow[] }> {
  const head = await sb
    .from('shopping_sessions')
    .select(SESSION_COLUMNS)
    .eq('workspace_id', workspaceId)
    .eq('id', sessionId)
    .maybeSingle()
  if (head.error) throw head.error
  if (!head.data) return { session: null, items: [] }

  const rows: ServerSessionItem[] = []
  for (let from = 0; ; from += ITEM_PAGE_SIZE) {
    const { data, error } = await sb
      .from('shopping_session_items')
      .select(SESSION_ITEM_COLUMNS)
      .eq('workspace_id', workspaceId)
      .eq('session_id', sessionId)
      .is('deleted_at', null)
      .order('id')
      .range(from, from + ITEM_PAGE_SIZE - 1)
    if (error) throw error
    const page = (data ?? []) as unknown as ServerSessionItem[]
    rows.push(...page)
    if (page.length < ITEM_PAGE_SIZE) break
  }
  return { session: toSessionRow(head.data as unknown as ServerSession), items: rows.map(toSessionItemRow) }
}

// Nama pengguna untuk detail riwayat (FR-041). Galat baca atau baris yang disaring RLS
// bukan galat memuat riwayat: hasilnya kosong dan tampilan memakai teks cadangan.
export async function fetchProfileNames(ids: string[]): Promise<Record<string, string>> {
  if (ids.length === 0) return {}
  try {
    const { data, error } = await sb.from('profiles').select('id, full_name').in('id', ids)
    if (error) return {}
    return buildNameMap(data)
  } catch {
    return {}
  }
}

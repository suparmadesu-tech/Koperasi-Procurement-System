#!/usr/bin/env bash
# Tahap 5A: layar Riwayat belanja (hanya membaca). Jalankan dari akar repo.
set -euo pipefail

die() { echo "BERHENTI: $*" >&2; exit 1; }

# ---------- PREFLIGHT (tidak mengubah apa pun) ----------
command -v node >/dev/null 2>&1 || die "node tidak ditemukan"
command -v python3 >/dev/null 2>&1 || die "python3 tidak ditemukan"
[ -f package.json ] || die "jalankan dari akar repo (package.json tidak ada)"
[ -d src ] || die "folder src tidak ada"
grep -q '"vitest"' package.json || die "vitest tidak ada di package.json"
grep -q '"react-router-dom"' package.json || die "react-router-dom tidak ada di package.json"

chk() { # berkas, regex ERE, label
  [ -f "$1" ] || die "berkas tidak ada: $1"
  grep -qE "$2" "$1" || die "tanda tangan tidak cocok di $1: $3"
}

chk src/features/belanja/sessionStore.ts 'export const SESSION_COLUMNS' 'SESSION_COLUMNS'
chk src/features/belanja/sessionStore.ts 'export const SESSION_ITEM_COLUMNS' 'SESSION_ITEM_COLUMNS'
chk src/features/belanja/rows.ts 'export function toSessionRow\(r: ServerSession\): SessionRow' 'toSessionRow'
chk src/features/belanja/rows.ts 'export function toSessionItemRow\(r: ServerSessionItem\): SessionItemRow' 'toSessionItemRow'
chk src/features/belanja/sessionMath.ts 'export function itemSubtotal\(i: MathItem\): string \| null' 'itemSubtotal'
chk src/features/belanja/sessionMath.ts 'export function effectivePriceOf\(i: MathItem\): string \| null' 'effectivePriceOf'
chk src/features/belanja/sessionMath.ts 'export const isLiveItem' 'isLiveItem'
chk src/features/belanja/sessionView.ts 'export const STATUS_LABEL: Record<ItemStatus, string>' 'STATUS_LABEL'
chk src/features/belanja/format.ts 'export function formatDateTimeJakarta\(iso: string\): string' 'formatDateTimeJakarta'
chk src/features/belanja/types.ts 'export interface SessionRow' 'SessionRow'
chk src/features/belanja/types.ts 'export interface ServerSession ' 'ServerSession'
chk src/features/belanja/types.ts 'export interface ServerSessionItem' 'ServerSessionItem'
chk src/lib/money.ts 'export function formatRupiah\(v: string \| number \| Decimal\): string' 'formatRupiah'
chk src/features/daftar/format.ts 'export function formatQuantity\(q: string\): string' 'formatQuantity'
chk src/features/daftar/photoUrls.ts 'export function usePhotoUrls\(paths: string\[\], refreshKey: string \| null\): Record<string, string>' 'usePhotoUrls'
chk src/features/daftar/ListItemCard.tsx 'export function ItemPhoto\(\{ url, name \}: \{ url: string \| undefined; name: string \}\)' 'ItemPhoto'
chk src/features/daftar/listView.ts 'export (function|const) unpricedLabel' 'unpricedLabel'
chk src/features/daftar/listView.ts 'Belum mencakup' 'teks FR-046 di listView'
chk src/features/katalog/catalogStore.ts 'export const isOnline' 'isOnline'
chk src/features/katalog/catalogStore.ts 'export function describeError\(e: unknown\): string' 'describeError'
chk src/features/katalog/catalogSync.ts 'export interface SyncState' 'SyncState'
chk src/lib/supabase.ts 'export const supabase' 'supabase'
chk src/components/ui.ts 'export const btnSecondary' 'btnSecondary'
chk src/pages/Belanja.tsx 'state\.workspace\.id' 'pola state.workspace.id'
chk src/pages/Riwayat.tsx 'Dibuat di Tahap 5' 'Riwayat.tsx masih placeholder'
chk src/App.tsx "import Riwayat from './pages/Riwayat';" 'import Riwayat di App.tsx'

ROUTE_OLD='<Route path="/riwayat" element={<Riwayat />} />'
[ "$(grep -cF -- "$ROUTE_OLD" src/App.tsx)" = "1" ] || die "pola rute /riwayat di App.tsx harus cocok tepat 1x"
! grep -qF 'riwayat/:sessionId' src/App.tsx || die "rute detail sudah ada di App.tsx"

NEW_FILES="
src/features/riwayat/historyView.ts
src/features/riwayat/historyView.test.ts
src/features/riwayat/historyStore.ts
src/features/riwayat/useHistory.ts
src/features/riwayat/HistoryParts.tsx
src/features/riwayat/RiwayatList.tsx
src/features/riwayat/RiwayatDetail.tsx
"
for f in $NEW_FILES; do
  [ ! -e "$f" ] || die "sudah ada, tidak ditimpa: $f"
done
echo "Preflight lolos."

# ---------- TULIS BERKAS ----------
mkdir -p src/features/riwayat
put() { cat > "$1"; echo "dibuat: $1"; }

put src/features/riwayat/historyView.ts <<'KPS_EOF'
import { effectivePriceOf, isLiveItem, itemSubtotal } from '../belanja/sessionMath'
import { STATUS_LABEL } from '../belanja/sessionView'
import type { ItemStatus, SessionItemRow, SessionRow } from '../belanja/types'
import { unpricedLabel } from '../daftar/listView'

export const HISTORY_PAGE_SIZE = 20

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

export const isSessionId = (v: string | undefined): v is string => v !== undefined && UUID_RE.test(v)

// Nilai beku dari server; tidak pernah dihitung ulang di klien (FR-024, FR-050).
export interface FrozenAmount {
  total: string | null
  unpricedCount: number | null
}

// FR-046: penanda hanya bila ada barang tanpa harga. null atau 0 berarti tanpa penanda.
export function unpricedNote(count: number | null): string | null {
  return count !== null && count > 0 ? unpricedLabel(count) : null
}

const time = (iso: string | null): number => {
  const n = iso === null ? Number.NaN : Date.parse(iso)
  return Number.isNaN(n) ? Number.NEGATIVE_INFINITY : n
}

// ended_at menurun, lalu id menurun (sama dengan urutan di server).
function compareHistory(a: SessionRow, b: SessionRow): number {
  const ta = time(a.ended_at)
  const tb = time(b.ended_at)
  if (ta !== tb) return tb > ta ? 1 : -1
  return a.id < b.id ? 1 : a.id > b.id ? -1 : 0
}

// Hanya sesi completed; cancelled dan active tidak masuk riwayat (FR-040).
export function visibleHistory(rows: SessionRow[]): SessionRow[] {
  return rows.filter((s) => s.status === 'completed').sort(compareHistory)
}

// Halaman berikutnya tidak menggandakan baris; baris dengan id sama diganti yang terbaru.
export function mergePages(existing: SessionRow[], incoming: SessionRow[]): SessionRow[] {
  const byId = new Map<string, SessionRow>()
  for (const s of existing) byId.set(s.id, s)
  for (const s of incoming) byId.set(s.id, s)
  return visibleHistory([...byId.values()])
}

// Server diminta size + 1 baris; baris ekstra hanya penanda masih ada halaman berikutnya.
export function splitPage<T>(fetched: T[], size: number = HISTORY_PAGE_SIZE): { rows: T[]; hasMore: boolean } {
  return { rows: fetched.slice(0, size), hasMore: fetched.length > size }
}

export interface HistoryRowView {
  id: string
  startedAt: string
  endedAt: string | null
  estimate: FrozenAmount
  actual: FrozenAmount
}

export function toHistoryRowView(s: SessionRow): HistoryRowView {
  return {
    id: s.id,
    startedAt: s.started_at,
    endedAt: s.ended_at,
    estimate: { total: s.total_estimate, unpricedCount: s.unpriced_items_at_start },
    actual: { total: s.total_actual, unpricedCount: s.unpriced_items_purchased },
  }
}

export function buildHistoryList(rows: SessionRow[]): HistoryRowView[] {
  return visibleHistory(rows).map(toHistoryRowView)
}

export interface HistoryItemView {
  id: string
  name: string
  unitName: string
  status: ItemStatus
  statusLabel: string
  needed: string
  actual: string | null
  // Harga efektif (FR-053); null berarti tanpa harga, tidak pernah tampil Rp 0 (FR-019).
  price: string | null
  startPrice: string | null
  actualPrice: string | null
  subtotal: string | null
  // Hanya barang purchased yang masuk total aktual (BR-010).
  inActualTotal: boolean
  note: string | null
  photoPath: string | null
  direct: boolean
}

export interface HistoryDetailView {
  id: string
  startedAt: string
  endedAt: string | null
  startedByName: string | null
  endedByName: string | null
  estimate: FrozenAmount
  actual: FrozenAmount
  items: HistoryItemView[]
}

const byName = (a: SessionItemRow, b: SessionItemRow) =>
  a.product_name_snapshot.localeCompare(b.product_name_snapshot, 'id') || a.id.localeCompare(b.id)

function toItemView(i: SessionItemRow): HistoryItemView {
  const subtotal = itemSubtotal(i)
  return {
    id: i.id,
    name: i.product_name_snapshot,
    unitName: i.unit_snapshot,
    status: i.status,
    statusLabel: STATUS_LABEL[i.status],
    needed: i.quantity_needed,
    actual: i.quantity_actual,
    price: effectivePriceOf(i),
    startPrice: i.price_snapshot,
    actualPrice: i.price_actual,
    subtotal,
    inActualTotal: i.status === 'purchased' && subtotal !== null,
    note: i.note_snapshot,
    photoPath: i.photo_path_snapshot,
    direct: i.source_item_id === null,
  }
}

// Semua dari snapshot sesi: tanpa produk atau kategori katalog (FR-042).
// names: peta id pengguna ke nama; kosong bila nama tidak dapat dibaca.
export function buildHistoryDetail(
  session: SessionRow | null,
  items: SessionItemRow[],
  names: Record<string, string> = {},
): HistoryDetailView | null {
  if (session === null || session.status !== 'completed') return null
  const live = items.filter((i) => i.session_id === session.id && isLiveItem(i)).sort(byName)
  const nameOf = (id: string | null): string | null => (id === null ? null : (names[id] ?? null))
  return {
    id: session.id,
    startedAt: session.started_at,
    endedAt: session.ended_at,
    startedByName: nameOf(session.started_by),
    endedByName: nameOf(session.ended_by),
    estimate: { total: session.total_estimate, unpricedCount: session.unpriced_items_at_start },
    actual: { total: session.total_actual, unpricedCount: session.unpriced_items_purchased },
    items: live.map(toItemView),
  }
}
KPS_EOF

put src/features/riwayat/historyView.test.ts <<'KPS_EOF'
import { describe, expect, it } from 'vitest'
import type { SessionItemRow, SessionRow } from '../belanja/types'
import { unpricedLabel } from '../daftar/listView'
import {
  HISTORY_PAGE_SIZE,
  buildHistoryDetail,
  buildHistoryList,
  isSessionId,
  mergePages,
  splitPage,
  unpricedNote,
  visibleHistory,
} from './historyView'

const ID_A = '00000000-0000-4000-8000-00000000000a'
const ID_B = '00000000-0000-4000-8000-00000000000b'
const ID_C = '00000000-0000-4000-8000-00000000000c'

function session(p: Partial<SessionRow> = {}): SessionRow {
  return {
    id: ID_A,
    workspace_id: 'w',
    status: 'completed',
    started_by: 'u1',
    started_at: '2026-11-01T01:00:00Z',
    ended_by: 'u2',
    ended_at: '2026-11-01T03:00:00Z',
    total_estimate: '100000',
    unpriced_items_at_start: 0,
    total_actual: '80000',
    unpriced_items_purchased: 0,
    created_at: '2026-11-01T01:00:00Z',
    updated_at: '2026-11-01T03:00:00Z',
    ...p,
  }
}

function item(p: Partial<SessionItemRow> = {}): SessionItemRow {
  return {
    id: 'i1',
    session_id: ID_A,
    workspace_id: 'w',
    source_item_id: 's1',
    product_id: 'p1',
    product_name_snapshot: 'Beras',
    photo_path_snapshot: null,
    unit_snapshot: 'kg',
    unit_id_snapshot: 'u',
    allow_fraction_snapshot: true,
    note_snapshot: null,
    price_snapshot: '1000',
    price_actual: null,
    quantity_needed: '2',
    quantity_actual: '2',
    status: 'purchased',
    deleted_at: null,
    created_at: '2026-11-01T01:00:00Z',
    updated_at: '2026-11-01T02:00:00Z',
    ...p,
  }
}

describe('daftar riwayat', () => {
  it('sesi cancelled dan active tidak tampil (FR-040)', () => {
    const rows = [
      session({ id: ID_A }),
      session({ id: ID_B, status: 'cancelled', total_actual: null, unpriced_items_purchased: null }),
      session({ id: ID_C, status: 'active', ended_at: null, total_actual: null, unpriced_items_purchased: null }),
    ]
    expect(buildHistoryList(rows).map((r) => r.id)).toEqual([ID_A])
    expect(visibleHistory(rows)).toHaveLength(1)
  })

  it('urut ended_at menurun, lalu id menurun', () => {
    const rows = [
      session({ id: ID_A, ended_at: '2026-11-01T03:00:00Z' }),
      session({ id: ID_B, ended_at: '2026-11-02T03:00:00Z' }),
      session({ id: ID_C, ended_at: '2026-11-01T03:00:00Z' }),
    ]
    expect(buildHistoryList(rows).map((r) => r.id)).toEqual([ID_B, ID_C, ID_A])
  })

  it('nilai beku diambil dari server, bukan dihitung ulang klien', () => {
    const s = session({
      total_estimate: '123',
      unpriced_items_at_start: 3,
      total_actual: '999',
      unpriced_items_purchased: 1,
    })
    const row = buildHistoryList([s])[0]!
    expect(row.estimate).toEqual({ total: '123', unpricedCount: 3 })
    expect(row.actual).toEqual({ total: '999', unpricedCount: 1 })

    // Barang yang bila dihitung klien menghasilkan 10000 tidak mengubah nilai beku.
    const detail = buildHistoryDetail(s, [item({ price_actual: '5000', quantity_actual: '2' })])!
    expect(detail.items[0]!.subtotal).toBe('10000')
    expect(detail.actual.total).toBe('999')
    expect(detail.estimate.total).toBe('123')
  })

  it('dua hitungan baris tidak dicampur (FR-050)', () => {
    const row = buildHistoryList([session({ unpriced_items_at_start: 2, unpriced_items_purchased: 1 })])[0]!
    expect(row.estimate.unpricedCount).toBe(2)
    expect(row.actual.unpricedCount).toBe(1)
  })

  it('penanda belum lengkap hanya bila N > 0 (FR-046)', () => {
    expect(unpricedNote(0)).toBeNull()
    expect(unpricedNote(null)).toBeNull()
    const note = unpricedNote(2)
    expect(note).toBe(unpricedLabel(2))
    expect(note).toContain('Belum mencakup')
    expect(note).toContain('2')
  })
})

describe('halaman', () => {
  it('splitPage memakai baris ekstra hanya sebagai penanda halaman berikutnya', () => {
    const rows = Array.from({ length: HISTORY_PAGE_SIZE + 1 }, (_, i) => i)
    expect(splitPage(rows)).toEqual({ rows: rows.slice(0, HISTORY_PAGE_SIZE), hasMore: true })
    expect(splitPage(rows.slice(0, HISTORY_PAGE_SIZE)).hasMore).toBe(false)
    expect(splitPage([]).hasMore).toBe(false)
  })

  it('halaman berikutnya tidak menggandakan baris', () => {
    const first = [session({ id: ID_B, ended_at: '2026-11-02T03:00:00Z' }), session({ id: ID_A })]
    const next = [session({ id: ID_A }), session({ id: ID_C, ended_at: '2026-10-30T03:00:00Z' })]
    const merged = mergePages(first, next)
    expect(merged.map((s) => s.id)).toEqual([ID_B, ID_A, ID_C])
  })

  it('baris dengan id sama diganti yang terbaru dan cancelled tersaring', () => {
    const merged = mergePages([session({ id: ID_A, total_actual: '1' })], [
      session({ id: ID_A, total_actual: '2' }),
      session({ id: ID_B, status: 'cancelled' }),
    ])
    expect(merged).toHaveLength(1)
    expect(merged[0]!.total_actual).toBe('2')
  })
})

describe('detail sesi', () => {
  it('null untuk sesi tidak ada atau bukan completed', () => {
    expect(buildHistoryDetail(null, [])).toBeNull()
    expect(buildHistoryDetail(session({ status: 'cancelled' }), [])).toBeNull()
    expect(buildHistoryDetail(session({ status: 'active' }), [])).toBeNull()
  })

  it('barang yang dihapus pengguna tidak tampil (FR-048, BR-033)', () => {
    const items = [
      item({ id: 'live', product_name_snapshot: 'Gula' }),
      item({ id: 'gone', source_item_id: null, deleted_at: '2026-11-01T02:30:00Z' }),
    ]
    expect(buildHistoryDetail(session(), items)!.items.map((i) => i.id)).toEqual(['live'])
  })

  it('barang sesi lain tidak ikut', () => {
    const items = [item({ id: 'x', session_id: ID_B })]
    expect(buildHistoryDetail(session(), items)!.items).toHaveLength(0)
  })

  it('nama, satuan, dan harga berasal dari snapshot', () => {
    const v = buildHistoryDetail(
      session(),
      [item({ product_name_snapshot: 'Minyak', unit_snapshot: 'liter', price_snapshot: '15000' })],
    )!.items[0]!
    expect(v.name).toBe('Minyak')
    expect(v.unitName).toBe('liter')
    expect(v.startPrice).toBe('15000')
    expect(v.actualPrice).toBeNull()
  })

  it('subtotal memakai itemSubtotal, dibulatkan half away from zero (CK-06)', () => {
    const v = buildHistoryDetail(
      session(),
      [item({ price_snapshot: '3333', quantity_needed: '0.5', quantity_actual: '0.5' })],
    )!.items[0]!
    expect(v.subtotal).toBe('1667')
    expect(v.inActualTotal).toBe(true)
  })

  it('harga aktual 0 sah dan harga aktual menggantikan harga awal', () => {
    const zero = buildHistoryDetail(session(), [item({ price_actual: '0' })])!.items[0]!
    expect(zero.price).toBe('0')
    expect(zero.subtotal).toBe('0')
    const actual = buildHistoryDetail(session(), [item({ price_actual: '1500' })])!.items[0]!
    expect(actual.subtotal).toBe('3000')
    expect(actual.startPrice).toBe('1000')
    expect(actual.actualPrice).toBe('1500')
  })

  it('barang tanpa harga: tanpa subtotal dan tidak dianggap nol', () => {
    const v = buildHistoryDetail(session(), [item({ price_snapshot: null, price_actual: null })])!.items[0]!
    expect(v.price).toBeNull()
    expect(v.subtotal).toBeNull()
    expect(v.inActualTotal).toBe(false)
  })

  it('barang yang bukan purchased tidak masuk total aktual', () => {
    const v = buildHistoryDetail(session(), [item({ status: 'in_cart' })])!.items[0]!
    expect(v.subtotal).toBe('2000')
    expect(v.inActualTotal).toBe(false)
    const t = buildHistoryDetail(session(), [item({ status: 'to_buy', quantity_actual: null })])!.items[0]!
    expect(t.subtotal).toBeNull()
    expect(t.statusLabel).toBe('Belum dibeli')
  })

  it('nama pengguna kosong bila tidak tersedia, terisi bila peta diberikan', () => {
    expect(buildHistoryDetail(session(), [])!.startedByName).toBeNull()
    const v = buildHistoryDetail(session(), [], { u1: 'Sari', u2: 'Budi' })!
    expect(v.startedByName).toBe('Sari')
    expect(v.endedByName).toBe('Budi')
  })

  it('urut nama, lalu id', () => {
    const items = [
      item({ id: 'b', product_name_snapshot: 'Teh' }),
      item({ id: 'a', product_name_snapshot: 'Kopi' }),
    ]
    expect(buildHistoryDetail(session(), items)!.items.map((i) => i.id)).toEqual(['a', 'b'])
  })
})

describe('isSessionId', () => {
  it('menerima UUID dan menolak yang lain', () => {
    expect(isSessionId(ID_A)).toBe(true)
    expect(isSessionId('abc')).toBe(false)
    expect(isSessionId(undefined)).toBe(false)
  })
})
KPS_EOF

put src/features/riwayat/historyStore.ts <<'KPS_EOF'
import type { SupabaseClient } from '@supabase/supabase-js'
import { supabase } from '../../lib/supabase'
import { toSessionItemRow, toSessionRow } from '../belanja/rows'
import { SESSION_COLUMNS, SESSION_ITEM_COLUMNS } from '../belanja/sessionStore'
import type { ServerSession, ServerSessionItem, SessionItemRow, SessionRow } from '../belanja/types'
import { HISTORY_PAGE_SIZE } from './historyView'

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
KPS_EOF

put src/features/riwayat/useHistory.ts <<'KPS_EOF'
import { useCallback, useEffect, useRef, useState } from 'react'
import type { SessionItemRow, SessionRow } from '../belanja/types'
import { describeError, isOnline } from '../katalog/catalogStore'
import type { SyncState } from '../katalog/catalogSync'
import { fetchHistoryPage, fetchSessionDetail } from './historyStore'
import { mergePages, splitPage } from './historyView'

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
    } catch (e) {
      if (my !== gen.current) return
      setSync((s) => ({ ...s, status: isOnline() ? 'error' : 'offline', error: describeError(e) }))
    }
  }, [workspaceId, sessionId])

  useEffect(() => {
    void reload()
  }, [reload])

  return { session: data.session, items: data.items, sync, reload }
}
KPS_EOF

put src/features/riwayat/HistoryParts.tsx <<'KPS_EOF'
import { btnSecondary } from '../../components/ui'
import { formatRupiah } from '../../lib/money'
import { formatDateTimeJakarta } from '../belanja/format'
import type { SyncState } from '../katalog/catalogSync'
import { unpricedNote, type FrozenAmount } from './historyView'

// Status baca dari server. Tidak menyatakan apa pun tentang perangkat lain (SYNC-013).
export function LoadNotice({ state, onRetry }: { state: SyncState; onRetry: () => void }) {
  if (state.status === 'error') {
    return (
      <div role="alert" className="flex flex-wrap items-center gap-3 text-sm">
        <span>Riwayat belum dapat dimuat dari server: {state.error}</span>
        <button type="button" onClick={onRetry} className={btnSecondary}>
          Coba lagi
        </button>
      </div>
    )
  }
  if (state.status === 'offline') {
    return (
      <div role="status" className="flex flex-wrap items-center gap-3 text-sm">
        <span>Offline. Riwayat dibaca dari server; sambungkan internet lalu muat ulang.</span>
        <button type="button" onClick={onRetry} className={btnSecondary}>
          Muat ulang
        </button>
      </div>
    )
  }
  const text =
    state.status === 'syncing'
      ? 'Memuat dari server...'
      : state.status === 'ok' && state.lastSyncedAt
        ? `Dimuat dari server ${formatDateTimeJakarta(state.lastSyncedAt)} WIB.`
        : ''
  return (
    <p role="status" className="min-h-5 text-sm text-ink/75">
      {text}
    </p>
  )
}

// Satu angka beku dengan penandanya (FR-046). Harus berada di dalam <dl>.
export function FrozenAmountLine({ label, amount, large }: { label: string; amount: FrozenAmount; large?: boolean }) {
  const note = unpricedNote(amount.unpricedCount)
  return (
    <div className="space-y-0.5">
      <dt className="text-sm text-ink/75">{label}</dt>
      <dd className={large ? 'text-lg font-semibold' : 'font-semibold'}>
        {amount.total === null ? 'Tidak tersedia' : formatRupiah(amount.total)}
      </dd>
      {note ? (
        <dd className="text-sm">{note}.</dd>
      ) : amount.unpricedCount === null ? (
        <dd className="text-sm">Jumlah barang tanpa harga tidak tersedia.</dd>
      ) : null}
    </div>
  )
}
KPS_EOF

put src/features/riwayat/RiwayatList.tsx <<'KPS_EOF'
import { useMemo } from 'react'
import { Link } from 'react-router-dom'
import { btnSecondary } from '../../components/ui'
import { formatDateTimeJakarta } from '../belanja/format'
import { FrozenAmountLine, LoadNotice } from './HistoryParts'
import { buildHistoryList } from './historyView'
import { useHistoryList } from './useHistory'

export function RiwayatList({ workspaceId }: { workspaceId: string }) {
  const { rows, hasMore, sync, loadingMore, moreError, reload, loadMore } = useHistoryList(workspaceId)
  const list = useMemo(() => buildHistoryList(rows), [rows])

  return (
    <section className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Riwayat belanja</h1>
      <LoadNotice state={sync} onRetry={() => void reload()} />

      {list.length === 0 && sync.status === 'ok' ? (
        <p className="rounded-md bg-white px-4 py-3 text-base ring-1 ring-black/10">
          Belum ada sesi belanja yang selesai.
        </p>
      ) : null}

      {list.length > 0 ? (
        <ul aria-label="Sesi belanja yang selesai" className="space-y-3">
          {list.map((r) => (
            <li key={r.id}>
              <Link
                to={`/riwayat/${r.id}`}
                className="block min-h-12 space-y-3 rounded-md bg-white p-3 ring-1 ring-black/20"
              >
                <div>
                  <p className="font-semibold">
                    {r.endedAt ? `Selesai ${formatDateTimeJakarta(r.endedAt)} WIB` : 'Waktu selesai tidak tersedia'}
                  </p>
                  <p className="text-sm text-ink/75">Mulai {formatDateTimeJakarta(r.startedAt)} WIB</p>
                </div>
                <dl className="space-y-3">
                  <FrozenAmountLine label="Estimasi awal" amount={r.estimate} />
                  <FrozenAmountLine label="Total aktual" amount={r.actual} />
                </dl>
              </Link>
            </li>
          ))}
        </ul>
      ) : null}

      {moreError ? (
        <p role="alert" className="text-sm">
          Gagal memuat riwayat berikutnya: {moreError}
        </p>
      ) : null}
      {hasMore ? (
        <button
          type="button"
          className={`${btnSecondary} w-full`}
          disabled={loadingMore}
          aria-busy={loadingMore}
          onClick={() => void loadMore()}
        >
          {loadingMore ? 'Memuat...' : 'Muat lebih banyak'}
        </button>
      ) : null}
    </section>
  )
}
KPS_EOF

put src/features/riwayat/RiwayatDetail.tsx <<'KPS_EOF'
import { useMemo } from 'react'
import { Link } from 'react-router-dom'
import { btnSecondary } from '../../components/ui'
import { formatRupiah } from '../../lib/money'
import { formatQuantity } from '../daftar/format'
import { usePhotoUrls } from '../daftar/photoUrls'
import { ItemPhoto } from '../daftar/ListItemCard'
import { formatDateTimeJakarta } from '../belanja/format'
import { FrozenAmountLine, LoadNotice } from './HistoryParts'
import { buildHistoryDetail, isSessionId, type HistoryItemView } from './historyView'
import { useHistoryDetail } from './useHistory'

function HistoryItemCard({ item, photoUrl }: { item: HistoryItemView; photoUrl: string | undefined }) {
  const unit = item.unitName ? ` ${item.unitName}` : ''
  return (
    <li className="flex gap-3 rounded-md bg-white p-3 ring-1 ring-black/20">
      {item.photoPath ? <ItemPhoto key={photoUrl ?? 'tanpa-url'} url={photoUrl} name={item.name} /> : null}
      <div className="min-w-0 flex-1 space-y-1">
        <p className="break-words font-semibold">{item.name}</p>
        <p className="text-sm">Status akhir: {item.statusLabel}</p>
        <p className="text-sm">
          Dibutuhkan {formatQuantity(item.needed)}
          {unit}
          {item.actual !== null ? ` · Aktual ${formatQuantity(item.actual)}${unit}` : ''}
        </p>
        {item.note ? <p className="whitespace-pre-line break-words text-sm">Catatan: {item.note}</p> : null}
        {item.price === null ? (
          <p className="text-sm">Harga belum tersedia</p>
        ) : (
          <>
            <p className="text-sm">
              Harga awal sesi: {item.startPrice === null ? 'belum tersedia' : formatRupiah(item.startPrice)}
            </p>
            {item.actualPrice !== null ? (
              <p className="text-sm">Harga aktual: {formatRupiah(item.actualPrice)}</p>
            ) : null}
          </>
        )}
        {item.subtotal !== null ? (
          <p className="text-sm font-semibold">
            Subtotal {formatRupiah(item.subtotal)}
            {item.inActualTotal ? '' : ' (tidak masuk total aktual)'}
          </p>
        ) : (
          <p className="text-xs text-ink/75">Belum masuk total</p>
        )}
        {item.direct ? <p className="text-xs text-ink/75">Ditambahkan langsung ke sesi</p> : null}
      </div>
    </li>
  )
}

export function RiwayatDetail({ workspaceId, sessionId }: { workspaceId: string; sessionId: string }) {
  const valid = isSessionId(sessionId)
  const { session, items, sync, reload } = useHistoryDetail(workspaceId, valid ? sessionId : null)
  const view = useMemo(() => buildHistoryDetail(session, items), [session, items])
  const paths = useMemo(
    () => (view ? view.items.map((i) => i.photoPath).filter((p): p is string => p !== null) : []),
    [view],
  )
  const photoUrls = usePhotoUrls(paths, sync.lastSyncedAt)
  const notFound = !valid || (sync.status === 'ok' && view === null)

  return (
    <section className="flex flex-col gap-4">
      <Link to="/riwayat" className={`${btnSecondary} self-start`}>
        Kembali ke riwayat
      </Link>
      <h1 className="text-xl font-semibold">Detail belanja</h1>
      {valid ? <LoadNotice state={sync} onRetry={() => void reload()} /> : null}

      {notFound ? (
        <p role="alert" className="rounded-md bg-white px-4 py-3 text-base ring-1 ring-black/10">
          Sesi ini tidak ditemukan atau belum selesai.
        </p>
      ) : null}

      {view ? (
        <>
          <section aria-labelledby="ringkasan-riwayat" className="space-y-4 rounded-md bg-white p-4 ring-1 ring-black/20">
            <h2 id="ringkasan-riwayat" className="font-semibold">
              Ringkasan
            </h2>
            <dl className="space-y-4">
              <div className="space-y-0.5">
                <dt className="text-sm text-ink/75">Dimulai</dt>
                <dd>
                  {formatDateTimeJakarta(view.startedAt)} WIB oleh {view.startedByName ?? 'pengguna (nama tidak tersedia)'}
                </dd>
              </div>
              <div className="space-y-0.5">
                <dt className="text-sm text-ink/75">Selesai</dt>
                <dd>
                  {view.endedAt ? `${formatDateTimeJakarta(view.endedAt)} WIB` : 'Waktu tidak tersedia'} oleh{' '}
                  {view.endedByName ?? 'pengguna (nama tidak tersedia)'}
                </dd>
              </div>
              <FrozenAmountLine label="Total aktual (barang yang dibeli)" amount={view.actual} large />
              <FrozenAmountLine label="Estimasi awal (saat sesi dimulai)" amount={view.estimate} />
            </dl>
          </section>

          <h2 className="font-semibold">Barang ({view.items.length})</h2>
          {view.items.length === 0 ? (
            <p className="text-sm">Tidak ada barang yang tercatat pada sesi ini.</p>
          ) : (
            <ul aria-label="Barang pada sesi" className="space-y-3">
              {view.items.map((i) => (
                <HistoryItemCard key={i.id} item={i} photoUrl={i.photoPath ? photoUrls[i.photoPath] : undefined} />
              ))}
            </ul>
          )}
        </>
      ) : null}
    </section>
  )
}
KPS_EOF

# Ganti placeholder (sudah diperiksa di preflight).
cat > src/pages/Riwayat.tsx <<'KPS_EOF'
import { useParams } from 'react-router-dom';
import { useAuth } from '../auth/AuthProvider';
import { RiwayatDetail } from '../features/riwayat/RiwayatDetail';
import { RiwayatList } from '../features/riwayat/RiwayatList';

export default function Riwayat() {
  const { state } = useAuth();
  const { sessionId } = useParams();
  if (state.status !== 'ready') return null;
  const workspaceId = state.workspace.id;
  return sessionId ? (
    <RiwayatDetail key={sessionId} workspaceId={workspaceId} sessionId={sessionId} />
  ) : (
    <RiwayatList workspaceId={workspaceId} />
  );
}
KPS_EOF
echo "diganti: src/pages/Riwayat.tsx"

# ---------- PATCH App.tsx (cocok tepat 1x) ----------
python3 - <<'KPS_PY'
import os, sys
p = 'src/App.tsx'
s = open(p, encoding='utf-8').read()
old = '<Route path="/riwayat" element={<Riwayat />} />'
new = old + '\n            <Route path="/riwayat/:sessionId" element={<Riwayat />} />'
if s.count(old) != 1:
    sys.exit('BERHENTI: pola rute harus cocok tepat 1x, ditemukan %d' % s.count(old))
open(p + '.tmp', 'w', encoding='utf-8').write(s.replace(old, new, 1))
os.replace(p + '.tmp', p)
print('dipatch: src/App.tsx')
KPS_PY

# ---------- VERIFIKASI ----------
echo "--- tsc ---"
npx tsc --noEmit -p .
echo "--- vitest ---"
npx vitest run
echo "SELESAI: Tahap 5A. Tempel keluaran tsc dan vitest ke chat."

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

// Nama pengguna dari tabel profiles (FR-041). Baris tanpa nama dibuang: tampilan memakai
// teks cadangan, tidak menebak nama.
export function buildNameMap(rows: unknown): Record<string, string> {
  const out: Record<string, string> = {}
  if (!Array.isArray(rows)) return out
  for (const r of rows) {
    if (typeof r !== 'object' || r === null) continue
    const { id, full_name: fullName } = r as { id?: unknown; full_name?: unknown }
    if (typeof id !== 'string' || typeof fullName !== 'string') continue
    const name = fullName.trim()
    if (name !== '') out[id] = name
  }
  return out
}

// ID pengguna yang namanya perlu dicari untuk satu sesi.
export function nameIds(session: SessionRow): string[] {
  const ids = [session.started_by, session.ended_by].filter((v): v is string => v !== null)
  return Array.from(new Set(ids))
}

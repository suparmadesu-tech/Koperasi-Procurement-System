import { UNSYNCED_STATUSES, type QueuedOp } from '../../lib/queue-types'
import { MAX_SEND_ATTEMPTS } from '../../lib/retry-schedule'
import { formatQuantity, formatTimeJakarta } from '../daftar/format'
import { failureReason, TYPE_LABEL } from '../daftar/listOverlay'

// Logika layar antrean: murni, tanpa React. Hanya operasi milik pengguna ini yang dirinci;
// operasi akun lain hanya dihitung (BR-037).

const byCreated = (a: QueuedOp, b: QueuedOp) => a.created_at - b.created_at || a.op_id.localeCompare(b.op_id)

export interface QueueSplit {
  mine: QueuedOp[]
  // Hanya jumlah. Data operasi akun lain tidak pernah keluar dari sini.
  foreignCount: number
}

// Operasi yang belum tersimpan di server: menunggu, mengirim, gagal. Done tidak ikut.
export function splitQueue(ops: readonly QueuedOp[], userId: string): QueueSplit {
  const unsynced = ops.filter((o) => UNSYNCED_STATUSES.includes(o.status))
  const mine = unsynced.filter((o) => o.user_id === userId).sort(byCreated)
  return { mine, foreignCount: unsynced.length - mine.length }
}

const TITLES: Record<string, string> = {
  ...TYPE_LABEL,
  kps_add_catalog_to_session: 'Tambah dari katalog ke sesi',
  session_add_manual: 'Tambah barang manual ke sesi',
  session_set_status: 'Ubah status barang belanja',
  session_set_quantity_actual: 'Ubah jumlah aktual',
  session_set_price_actual: 'Ubah harga aktual',
  session_set_quantity_needed: 'Ubah jumlah kebutuhan',
  session_delete_item: 'Hapus barang dari sesi',
  session_set_photo: 'Pasang foto barang sesi',
}

export interface NameLookup {
  products: Record<string, string>
  items: Record<string, string>
}

export const EMPTY_LOOKUP: NameLookup = { products: {}, items: {} }

const str = (v: unknown): string | null => (typeof v === 'string' && v !== '' ? v : null)

export function lookupIds(mine: readonly QueuedOp[]): { itemIds: string[]; productIds: string[] } {
  const itemIds = new Set<string>()
  const productIds = new Set<string>()
  for (const o of mine) {
    const item = str(o.payload.item_id)
    if (item) itemIds.add(item)
    const product = str(o.payload.product_id)
    if (product) productIds.add(product)
  }
  return { itemIds: Array.from(itemIds), productIds: Array.from(productIds) }
}

export function buildNameLookup(
  mine: readonly QueuedOp[],
  products: ReadonlyArray<{ id: string; name: string }>,
  items: ReadonlyArray<{ id: string; product_id: string | null; manual_name: string | null }>,
): NameLookup {
  const productNames: Record<string, string> = {}
  for (const p of products) productNames[p.id] = p.name
  const itemNames: Record<string, string> = {}
  for (const i of items) {
    const name = i.manual_name ?? (i.product_id ? productNames[i.product_id] : undefined)
    if (name) itemNames[i.id] = name
  }
  // Barang manual yang penambahannya masih di antrean belum ada di tabel listItems.
  for (const o of mine) {
    if (o.op_type !== 'list_add_manual') continue
    const id = str(o.payload.id)
    const name = str(o.payload.name)
    if (id && name && !itemNames[id]) itemNames[id] = name
  }
  return { products: productNames, items: itemNames }
}

export interface OpText {
  title: string
  summary: string
}

const UNKNOWN_NAME = 'Barang (nama tidak tersedia)'

function qty(v: unknown): string | null {
  return typeof v === 'number' || typeof v === 'string' ? formatQuantity(String(v)) : null
}

// Data perubahan tetap terlihat, juga saat gagal (SYNC-016).
export function describeOp(op: Pick<QueuedOp, 'op_type' | 'payload'>, names: NameLookup = EMPTY_LOOKUP): OpText {
  const title = TITLES[op.op_type] ?? op.op_type
  const p = op.payload
  const q = qty(p.quantity)
  const productId = str(p.product_id)
  const itemId = str(p.item_id)
  const itemName = itemId ? (names.items[itemId] ?? UNKNOWN_NAME) : UNKNOWN_NAME

  switch (op.op_type) {
    case 'add_catalog_to_list':
      return { title, summary: `${productId ? (names.products[productId] ?? UNKNOWN_NAME) : UNKNOWN_NAME}${q ? ` · jumlah ${q}` : ''}` }
    case 'list_add_manual': {
      const unit = str(p.unit)
      return { title, summary: `${str(p.name) ?? UNKNOWN_NAME}${q ? ` · ${q}${unit ? ` ${unit}` : ''}` : ''}` }
    }
    case 'list_set_quantity':
      return { title, summary: `${itemName}${q ? ` · jumlah yang diminta ${q}` : ''}` }
    case 'list_delete':
      return { title, summary: `${itemName} · dihapus dari daftar` }
    case 'list_set_photo':
      return { title, summary: `${itemName} · pasang foto` }
    default:
      return { title, summary: '' }
  }
}

export interface OpStatusText {
  kind: 'pending' | 'syncing' | 'failed'
  label: string
  reason: string | null
  attemptsText: string | null
  nextText: string | null
}

export function nextAttemptText(ms: number): string {
  return `Percobaan berikutnya sekitar pukul ${formatTimeJakarta(new Date(ms).toISOString())} WIB.`
}

// Jujur: "Mengirim" hanya selama status syncing; tidak ada klaim tersimpan sebelum server menjawab.
export function statusText(op: QueuedOp): OpStatusText | null {
  const attemptsText =
    op.attempts > 0 ? `${op.attempts} dari ${MAX_SEND_ATTEMPTS} pengiriman sudah dicoba.` : null
  if (op.status === 'syncing') {
    return { kind: 'syncing', label: 'Mengirim', reason: null, attemptsText, nextText: null }
  }
  if (op.status === 'pending') {
    return {
      kind: 'pending',
      label: 'Menunggu dikirim',
      reason: op.attempts > 0 && op.error_message ? `Percobaan terakhir: ${op.error_message}` : null,
      attemptsText,
      nextText: op.next_attempt_at !== null ? nextAttemptText(op.next_attempt_at) : null,
    }
  }
  if (op.status === 'failed') {
    return { kind: 'failed', label: 'Gagal', reason: failureReason(op), attemptsText, nextText: null }
  }
  return null // done tidak ditampilkan
}

export interface OpActions {
  canRetry: boolean
  canDiscard: boolean
}

// Coba lagi hanya untuk gagal karena batas percobaan; yang ditolak server tidak dicoba ulang (SYNC-005).
export function actionsFor(op: Pick<QueuedOp, 'status' | 'failure_kind'>): OpActions {
  const failed = op.status === 'failed'
  return { canRetry: failed && op.failure_kind === 'retry_exhausted', canDiscard: failed }
}

export interface DiscardPlan {
  needsConfirm: true
  title: string
  message: string
  confirmLabel: string
  cancelLabel: string
}

// Membuang selalu lewat konfirmasi (BR-038, SYNC-005).
export function planDiscard(text: OpText): DiscardPlan {
  const what = text.summary ? `${text.title}: ${text.summary}` : text.title
  return {
    needsConfirm: true,
    title: 'Buang perubahan ini?',
    message: `Perubahan ini akan hilang dan tidak tersimpan di server. ${what}.`,
    confirmLabel: 'Buang',
    cancelLabel: 'Batal',
  }
}

export function planDiscardForeign(count: number): DiscardPlan {
  return {
    needsConfirm: true,
    title: 'Buang perubahan akun lain?',
    message: `${count} perubahan dari akun lain akan hilang dari perangkat ini dan tidak tersimpan di server. Perubahan itu tidak bisa dikirim atas nama akun yang sedang masuk.`,
    confirmLabel: 'Buang',
    cancelLabel: 'Batal',
  }
}

// Hanya jumlah; rincian data akun lain tidak ditampilkan (BR-037).
export function foreignNotice(count: number): { title: string; text: string } | null {
  if (count <= 0) return null
  return {
    title: 'Ada perubahan dari akun lain',
    text: `${count} perubahan di perangkat ini dibuat oleh akun lain. Perubahan itu tidak dikirim atas nama akun yang sedang masuk dan belum tersimpan di server.`,
  }
}

export function queueLinkLabel(own: number, foreign: number): { text: string; aria: string } | null {
  const total = own + foreign
  if (total <= 0) return null
  const parts = [`${own} perubahan belum tersimpan di server`]
  if (foreign > 0) parts.push(`${foreign} dari akun lain`)
  return { text: `Antrean (${total})`, aria: `Buka antrean: ${parts.join(', ')}` }
}

export interface EngineView {
  online: boolean
  needsLogin: boolean
  draining: boolean
  lastError: string | null
}

export type EngineStateKind = 'login' | 'offline' | 'sending' | 'error' | 'idle'

export const LOGIN_MESSAGE =
  'Perlu masuk lagi; perubahan Anda tidak dihapus dan dikirim setelah masuk dengan akun yang sama.'

export function engineStateText(v: EngineView): { kind: EngineStateKind; text: string } {
  if (v.needsLogin && v.online) return { kind: 'login', text: LOGIN_MESSAGE }
  if (!v.online) return { kind: 'offline', text: 'Menunggu koneksi' }
  if (v.draining) return { kind: 'sending', text: 'Sedang mengirim' }
  if (v.lastError) return { kind: 'error', text: `Pengiriman terhenti: ${v.lastError}` }
  return { kind: 'idle', text: 'Tidak ada pengiriman yang sedang berjalan.' }
}

export function sendNowState(v: { online: boolean; draining: boolean }): { disabled: boolean; reason: string | null } {
  if (!v.online) return { disabled: true, reason: 'Perangkat sedang offline. Pengiriman dilakukan saat koneksi tersedia.' }
  if (v.draining) return { disabled: true, reason: 'Sedang mengirim.' }
  return { disabled: false, reason: null }
}

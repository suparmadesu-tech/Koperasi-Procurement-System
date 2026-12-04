import { D } from '../../lib/money'
import type { QueuedOp } from '../../lib/queue-types'
import type { CatalogData } from '../katalog/types'
import { messageForCode } from './errors'
import { formatQuantity } from './format'
import { buildListView, type ListSummary, type ListViewRow } from './listView'
import type { ListItemRow } from './types'

// Tampilan Daftar = baris server + operasi antrean milik pengguna ini. Murni turunan: tidak menulis
// ke listItems dan tidak mengubah masukannya.

export const LIST_OP_TYPES: readonly string[] = [
  'add_catalog_to_list',
  'list_add_manual',
  'list_set_quantity',
  'list_delete',
  'list_set_photo',
]
export const isListOp = (op: Pick<QueuedOp, 'op_type'>): boolean => LIST_OP_TYPES.includes(op.op_type)

// Barang katalog yang baru ditambahkan belum punya ID dari server.
export const PROVISIONAL_PREFIX = 'pending:'

export type RowOpKind = 'pending' | 'syncing' | 'failed'

export interface RowOpStatus {
  kind: RowOpKind
  label: string
  detail: string | null
  opIds: string[]
}

export interface OverlayRow extends ListViewRow {
  status: RowOpStatus | null
  // Baris sementara: belum ada di server, belum dapat diubah atau dihapus.
  provisional: boolean
}

export interface UnattachedOp {
  opId: string
  kind: RowOpKind
  text: string
}

export interface OverlayView {
  rows: OverlayRow[]
  // Dari baris yang berlaku (server + operasi yang belum gagal); operasi gagal tidak ikut dihitung.
  summary: ListSummary
  // Operasi yang belum tersimpan di server: menunggu, mengirim, atau gagal.
  pendingCount: number
  unattached: UnattachedOp[]
}

export const pendingNote = (n: number): string | null =>
  n > 0 ? `Ada ${n} perubahan yang belum tersimpan di server` : null

export function failureReason(op: Pick<QueuedOp, 'failure_kind' | 'error_code' | 'error_message'>): string {
  if (op.failure_kind === 'retry_exhausted') {
    const why = op.error_message?.trim()
    return why ? `tidak terkirim setelah beberapa percobaan (${why})` : 'tidak terkirim setelah beberapa percobaan'
  }
  return messageForCode(op.error_code, op.error_message ?? undefined)
}

export const TYPE_LABEL: Record<string, string> = {
  add_catalog_to_list: 'Tambah dari katalog',
  list_add_manual: 'Tambah barang manual',
  list_set_quantity: 'Ubah jumlah',
  list_delete: 'Hapus barang',
  list_set_photo: 'Pasang foto',
}

const RANK: Record<RowOpKind, number> = { pending: 1, syncing: 2, failed: 3 }

function kindOf(op: QueuedOp): RowOpKind | null {
  if (op.status === 'pending' || op.status === 'syncing' || op.status === 'failed') return op.status
  return null // done: berlaku di tampilan, tanpa penanda
}

function labelFor(op: QueuedOp, kind: RowOpKind): string {
  if (kind === 'failed') return `Gagal: ${failureReason(op)}`
  return kind === 'syncing' ? 'Mengirim' : 'Menunggu dikirim'
}

interface Note {
  op: QueuedOp
  kind: RowOpKind
  detail: string | null
}

function statusFor(notes: Note[] | undefined): RowOpStatus | null {
  if (!notes || notes.length === 0) return null
  const top = notes.reduce((a, b) => (RANK[b.kind] > RANK[a.kind] ? b : a))
  const same = notes.filter((n) => n.kind === top.kind)
  const details = Array.from(new Set(same.flatMap((n) => (n.detail ? [n.detail] : []))))
  if (top.kind === 'failed' && same.length > 1) details.push(`${same.length - 1} perubahan lain pada barang ini juga gagal.`)
  return {
    kind: top.kind,
    label: labelFor(top.op, top.kind),
    detail: details.length > 0 ? details.join(' ') : null,
    opIds: same.map((n) => n.op.op_id),
  }
}

function str(v: unknown): string | null {
  return typeof v === 'string' && v !== '' ? v : null
}

function dec(v: unknown): InstanceType<typeof D> | null {
  if (typeof v !== 'number' && typeof v !== 'string') return null
  try {
    const d = new D(v)
    return d.isFinite() && d.gt(0) ? d : null
  } catch {
    return null
  }
}

function newRow(op: QueuedOp, id: string, over: Partial<ListItemRow>): ListItemRow {
  const at = new Date(op.created_at).toISOString()
  return {
    id,
    workspace_id: op.workspace_id,
    shopping_list_id: '',
    product_id: null,
    manual_name: null,
    manual_unit: null,
    photo_path: null,
    note: null,
    quantity_needed: '0',
    created_at: at,
    updated_at: at,
    ...over,
  }
}

const byCreated = (a: QueuedOp, b: QueuedOp) => a.created_at - b.created_at || a.op_id.localeCompare(b.op_id)

export function buildOverlayView(
  base: readonly ListItemRow[],
  catalog: CatalogData,
  ops: readonly QueuedOp[],
): OverlayView {
  const listOps = ops.filter(isListOp).sort(byCreated)
  const effective = new Map<string, ListItemRow>(base.map((r) => [r.id, r]))
  const failedRows = new Map<string, ListItemRow>()
  const notes = new Map<string, Note[]>()
  const unattached: UnattachedOp[] = []

  const note = (rowId: string, op: QueuedOp, detail: string | null = null) => {
    const kind = kindOf(op)
    if (kind === null) return
    const list = notes.get(rowId) ?? []
    list.push({ op, kind, detail })
    notes.set(rowId, list)
  }
  const orphan = (op: QueuedOp) => {
    const kind = kindOf(op)
    if (kind === null) return
    unattached.push({ opId: op.op_id, kind, text: `${TYPE_LABEL[op.op_type] ?? op.op_type}: ${labelFor(op, kind)}` })
  }
  const target = (id: string) => effective.get(id) ?? failedRows.get(id)

  for (const op of listOps) {
    const failed = op.status === 'failed'
    const p = op.payload

    if (op.op_type === 'add_catalog_to_list') {
      const pid = str(p.product_id)
      const qty = dec(p.quantity)
      if (!pid || !qty) {
        orphan(op)
        continue
      }
      const rowId = PROVISIONAL_PREFIX + op.op_id
      if (failed) {
        failedRows.set(rowId, newRow(op, rowId, { product_id: pid, quantity_needed: qty.toString() }))
        note(rowId, op)
        continue
      }
      // Meniru FR-016 hanya sebagai tampilan: digabung ke baris aktif produk yang sama.
      const existing = Array.from(effective.values()).find((r) => r.product_id === pid)
      if (existing) {
        const sum = new D(existing.quantity_needed).plus(qty).toString()
        effective.set(existing.id, { ...existing, quantity_needed: sum })
        note(existing.id, op)
      } else {
        effective.set(rowId, newRow(op, rowId, { product_id: pid, quantity_needed: qty.toString() }))
        note(rowId, op)
      }
      continue
    }

    if (op.op_type === 'list_add_manual') {
      const id = str(p.id)
      const name = str(p.name)
      const qty = dec(p.quantity)
      if (!id || !name || !qty) {
        orphan(op)
        continue
      }
      if (!effective.has(id) && !failedRows.has(id)) {
        const row = newRow(op, id, {
          manual_name: name,
          manual_unit: str(p.unit) ?? '',
          quantity_needed: qty.toString(),
          note: str(p.note),
          photo_path: str(p.photo_path),
        })
        if (failed) failedRows.set(id, row)
        else effective.set(id, row)
      }
      note(id, op)
      continue
    }

    const itemId = str(p.item_id)
    if (!itemId) {
      orphan(op)
      continue
    }

    if (op.op_type === 'list_set_quantity') {
      const qty = dec(p.quantity)
      if (failed) {
        if (target(itemId)) note(itemId, op, qty ? `Jumlah yang diminta: ${formatQuantity(qty.toString())}.` : null)
        else orphan(op)
        continue
      }
      const row = effective.get(itemId)
      if (row && qty) {
        effective.set(itemId, { ...row, quantity_needed: qty.toString() })
        note(itemId, op)
      } else if (op.status !== 'done') {
        orphan(op)
      }
      continue
    }

    if (op.op_type === 'list_delete') {
      if (failed) {
        if (target(itemId)) note(itemId, op, 'Penghapusan barang ini yang diminta.')
        else orphan(op)
        continue
      }
      if (effective.has(itemId)) effective.delete(itemId)
      else if (op.status !== 'done') orphan(op)
      continue
    }

    // list_set_photo: hanya penanda status; foto muncul setelah server menjawab.
    if (target(itemId)) note(itemId, op)
    else if (op.status !== 'done') orphan(op)
  }

  const shown = buildListView([...effective.values(), ...failedRows.values()], catalog)
  const counted = buildListView([...effective.values()], catalog)

  return {
    rows: shown.rows.map((r) => ({
      ...r,
      status: statusFor(notes.get(r.id)),
      provisional: r.id.startsWith(PROVISIONAL_PREFIX),
    })),
    summary: counted.summary,
    pendingCount: listOps.filter((o) => kindOf(o) !== null).length,
    unattached,
  }
}

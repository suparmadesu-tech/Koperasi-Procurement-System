import { addCatalogPayload, addManualPayload, deletePayload, setPhotoPayload, setQuantityPayload } from './payloads'
import { formatQuantity } from './format'
import type { ListOpType } from './types'

export type ListIntent =
  | { kind: 'add_catalog'; productId: string; quantity: string }
  | { kind: 'add_manual'; id: string; name: string; unit: string; quantity: string; note: string | null; photoPath: string | null }
  | { kind: 'set_quantity'; itemId: string; quantity: string }
  | { kind: 'delete'; itemId: string }
  | { kind: 'set_photo'; itemId: string; photoPath: string }

// Kunci payload mengikuti KPS-DB-Bagian-3, bagian 5 (lewat payloads.ts).
export function intentToOp(intent: ListIntent): { opType: ListOpType; payload: Record<string, unknown> } {
  switch (intent.kind) {
    case 'add_catalog':
      return { opType: 'add_catalog_to_list', payload: addCatalogPayload(intent.productId, intent.quantity) }
    case 'add_manual':
      return {
        opType: 'list_add_manual',
        payload: addManualPayload({
          id: intent.id,
          name: intent.name,
          unit: intent.unit,
          quantity: intent.quantity,
          note: intent.note,
          photoPath: intent.photoPath,
        }),
      }
    case 'set_quantity':
      return { opType: 'list_set_quantity', payload: setQuantityPayload(intent.itemId, intent.quantity) }
    case 'delete':
      return { opType: 'list_delete', payload: deletePayload(intent.itemId) }
    case 'set_photo':
      return { opType: 'list_set_photo', payload: setPhotoPayload(intent.itemId, intent.photoPath) }
  }
}

// ID barang manual dibuat sekali per formulir dan dipakai ulang bila memasukkan ke antrean diulang,
// sehingga satu barang tidak pernah punya dua ID. reset() hanya setelah operasi masuk antrean.
export interface IdSlot {
  get: () => string
  reset: () => void
}

export function createIdSlot(newId: () => string): IdSlot {
  let id: string | null = null
  return {
    get() {
      if (id === null) id = newId()
      return id
    },
    reset() {
      id = null
    },
  }
}

// Teks setelah operasi masuk antrean: belum ada konfirmasi server, jadi tidak boleh menyatakan
// tersimpan atau berhasil (SYNC-006).
export function queuedMessage(intent: ListIntent, name: string, extra: { unit?: string; photoPending?: boolean } = {}): string {
  const tail = 'menunggu dikirim ke server.'
  switch (intent.kind) {
    case 'add_catalog':
      return `Penambahan ${name} masuk antrean, ${tail}`
    case 'add_manual':
      return extra.photoPending
        ? `${name} masuk antrean, ${tail} Fotonya belum terunggah; gunakan tombol foto pada barang itu untuk mencoba lagi.`
        : `${name} masuk antrean, ${tail}`
    case 'set_quantity':
      return `Perubahan jumlah ${name} menjadi ${formatQuantity(intent.quantity)}${extra.unit ? ` ${extra.unit}` : ''} ${tail}`
    case 'delete':
      return `Penghapusan ${name} ${tail}`
    case 'set_photo':
      return `Pemasangan foto ${name} ${tail}`
  }
}

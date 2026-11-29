import { formatQuantity } from '../daftar/format'
import { parseNeededQuantityInput } from './sessionValidation'
import type { SessionItemView } from './sessionView'

type NeededItem = Pick<SessionItemView, 'needed' | 'allowFraction'>

export type NeededPlan = { kind: 'invalid'; message: string } | { kind: 'noop' } | { kind: 'send'; value: string }

export const neededPrefill = (item: Pick<SessionItemView, 'needed'>): string => item.needed.replace('.', ',')

// Jumlah kebutuhan harus lebih dari 0 dan mengikuti allow_fraction_snapshot; server tetap penentu (FR-048).
// Jumlah aktual tidak diubah dan selisihnya tidak divalidasi (T-21).
export function planNeededQuantity(item: NeededItem, text: string): NeededPlan {
  const q = parseNeededQuantityInput(text, { allowFraction: item.allowFraction })
  if (!q.ok) return { kind: 'invalid', message: q.message }
  return q.value === item.needed ? { kind: 'noop' } : { kind: 'send', value: q.value }
}

// Teks dipakai hanya setelah jawaban server diterima (SYNC-006).
export const neededOkText = (name: string, value: string, unit: string): string =>
  `Jumlah kebutuhan ${name} menjadi ${formatQuantity(value)}${unit ? ` ${unit}` : ''}. Jumlah aktual tidak ikut berubah (dikonfirmasi server).`

export const deleteOkText = (name: string): string =>
  `${name} dihapus dari sesi (dikonfirmasi server). Barang tidak dikembalikan ke daftar dan tidak dihitung dalam total.`

export const deleteDialogMessage = (name: string): string =>
  `Hapus "${name}" dari sesi? Barang tidak dikembalikan ke daftar kebutuhan dan tidak dihitung dalam total maupun jumlah barang tanpa harga. Penghapusan tidak dapat diurungkan.`

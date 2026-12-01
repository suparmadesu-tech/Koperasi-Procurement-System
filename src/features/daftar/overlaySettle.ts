import type { QueuedOp } from '../../lib/queue-types'

// Operasi done tetap ikut tampilan sampai penyelarasan server berikutnya benar-benar masuk ke Dexie
// (menghindari kedip). Operasi done dari sesi halaman sebelumnya tidak ikut: efeknya sudah ada di data server.
export interface RefreshMark {
  // Awal penyelarasan daftar terakhir yang dimulai (listSync).
  startedAt: number | null
  // Kapan baris daftar di Dexie terakhir berganti.
  itemsChangedAt: number | null
}

// Penyelarasan yang dimulai setelah operasi dijawab server pasti memuat efeknya, dan sudah masuk
// ke Dexie bila baris berganti setelah penyelarasan itu dimulai.
export function isSettled(op: Pick<QueuedOp, 'status' | 'updated_at'>, mark: RefreshMark): boolean {
  return (
    op.status === 'done' &&
    mark.startedAt !== null &&
    mark.startedAt >= op.updated_at &&
    mark.itemsChangedAt !== null &&
    mark.itemsChangedAt >= mark.startedAt
  )
}

export function filterUnsettledDone(ops: readonly QueuedOp[], mark: RefreshMark, sessionStart: number): QueuedOp[] {
  return ops.filter((o) => {
    if (o.status !== 'done') return true
    return o.updated_at >= sessionStart && !isSettled(o, mark)
  })
}

// Dipakai sebagai batas awal sesi halaman.
export const PAGE_SESSION_START = Date.now()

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

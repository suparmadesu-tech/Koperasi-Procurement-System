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

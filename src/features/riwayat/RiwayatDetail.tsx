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
  const { session, items, names, sync, reload } = useHistoryDetail(workspaceId, valid ? sessionId : null)
  const view = useMemo(() => buildHistoryDetail(session, items, names), [session, items, names])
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

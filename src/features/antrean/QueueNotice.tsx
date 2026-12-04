import { useId } from 'react'
import { Link, useLocation } from 'react-router-dom'
import { useAuth } from '../../auth/AuthProvider'
import { foreignNotice, queueLinkLabel } from './queueView'
import { useQueueCounts } from './useQueue'

function useCounts() {
  const { state } = useAuth()
  return useQueueCounts(state.status === 'ready' ? state.user.id : null)
}

// Tautan ke layar antrean di header; hanya muncul bila ada perubahan yang belum tersimpan di server.
export function QueueHeaderLink() {
  const counts = useCounts()
  const label = counts ? queueLinkLabel(counts.own, counts.foreign) : null
  if (!label) return null
  return (
    <Link to="/antrean" aria-label={label.aria} className="inline-flex min-h-12 shrink-0 items-center text-sm font-semibold underline">
      {label.text}
    </Link>
  )
}

// Terlihat di semua halaman setelah masuk: perubahan akun lain tidak dikirim atas nama akun ini (BR-037).
export function ForeignQueueBanner() {
  const counts = useCounts()
  const { pathname } = useLocation()
  const id = useId()
  const notice = counts ? foreignNotice(counts.foreign) : null
  if (!notice || pathname.startsWith('/antrean')) return null
  return (
    <section aria-labelledby={id} role="status" className="mb-4 space-y-1 rounded-md bg-white p-3 text-sm ring-1 ring-black/25">
      <h2 id={id} className="font-semibold">
        {notice.title}
      </h2>
      <p>{notice.text}</p>
      <Link to="/antrean" className="inline-flex min-h-12 items-center font-semibold underline">
        Buka antrean
      </Link>
    </section>
  )
}

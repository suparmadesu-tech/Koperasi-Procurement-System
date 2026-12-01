import type { RowOpStatus, UnattachedOp } from './listOverlay'

// Status operasi antrean pada satu baris (SYNC-016: operasi gagal tetap terlihat beserta datanya).
export function RowStatusLine({ status }: { status: RowOpStatus | null }) {
  if (!status) return null
  const failed = status.kind === 'failed'
  return (
    <div role={failed ? 'alert' : 'status'} className={`space-y-0.5 text-sm ${failed ? 'text-red-900' : ''}`}>
      <p className="break-words font-semibold">{status.label}</p>
      {status.detail ? <p className="break-words">{status.detail}</p> : null}
    </div>
  )
}

export function EnqueueError({ error }: { error: string | null }) {
  if (!error) return null
  return (
    <p role="alert" className="break-words text-sm text-red-900">
      {error}
    </p>
  )
}

// Perubahan antrean yang tidak menempel pada baris mana pun (misalnya barangnya sudah tidak ada).
export function UnattachedNotice({ items }: { items: UnattachedOp[] }) {
  return (
    <section aria-labelledby="perubahan-lepas" className="space-y-2 rounded-md bg-white p-3 text-sm ring-1 ring-black/25">
      <h2 id="perubahan-lepas" className="font-semibold">
        Perubahan yang belum dapat ditampilkan pada barang
      </h2>
      <ul className="space-y-1">
        {items.map((u) => (
          <li key={u.opId} role={u.kind === 'failed' ? 'alert' : undefined} className="break-words">
            {u.text}
          </li>
        ))}
      </ul>
    </section>
  )
}

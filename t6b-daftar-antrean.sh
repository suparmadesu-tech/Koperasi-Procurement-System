#!/usr/bin/env bash
# Tahap 6B: pasang mesin antrean 6A ke aplikasi dan ubah penulisan DAFTAR menjadi antrean (offline).
# Jalankan dari akar repo. Aman untuk BusyBox: tanpa pipa ke head, tanpa grep -m, tanpa fitur GNU.
set -euo pipefail

die() { echo "BERHENTI: $*" >&2; exit 1; }

# ---------- PREFLIGHT (tidak mengubah repo) ----------
command -v node >/dev/null 2>&1 || die "node tidak ditemukan"
command -v python3 >/dev/null 2>&1 || die "python3 tidak ditemukan"
[ -f package.json ] || die "jalankan dari akar repo (package.json tidak ada)"
[ -d src ] || die "folder src tidak ada"
grep -q '"vitest"' package.json || die "vitest tidak ada di package.json"
grep -q '"fake-indexeddb"' package.json || die "fake-indexeddb tidak ada di package.json"
grep -q '"dexie"' package.json || die "dexie tidak ada di package.json"

chk() { # berkas, regex ERE, label
  [ -f "$1" ] || die "berkas tidak ada: $1"
  grep -qE "$2" "$1" || die "tanda tangan tidak cocok di $1: $3"
}

chk src/lib/queue-types.ts 'export type QueuedOp' 'QueuedOp'
chk src/lib/queue-types.ts 'export type NewOpInput' 'NewOpInput'
chk src/lib/db.ts 'export function getDb\(\): KpsDb' 'getDb'
chk src/lib/db.ts 'export function closeDb\(\): boolean' 'closeDb'
chk src/lib/db.ts 'export class KpsDb' 'KpsDb'
chk src/lib/db.ts 'listItems' 'tabel listItems'
chk src/lib/local-data.ts 'export function clearLocalData\(\): Promise<void>' 'clearLocalData'
chk src/features/sync/syncEngine.ts 'export function createSyncEngine\(deps: EngineDeps\): SyncEngine' 'createSyncEngine'
chk src/features/sync/syncEngine.ts 'handleVisibility\(state: string\): void' 'handleVisibility'
chk src/features/sync/syncEngine.ts 'enqueue\(input: NewOpInput\): Promise<QueuedOp>' 'enqueue'
chk src/features/sync/syncRuntime.ts 'export function getSyncEngine\(\): SyncEngine' 'getSyncEngine'
chk src/features/sync/syncRuntime.ts 'export function startSyncRuntime\(\): \(\) => void' 'startSyncRuntime'
chk src/features/belanja/rpcDeps.ts 'export const sbClient' 'sbClient'
chk src/auth/AuthProvider.tsx 'export function useAuth\(\)' 'useAuth'
chk src/auth/AuthProvider.tsx "status: 'ready'" 'state ready'
chk src/features/daftar/payloads.ts 'export function addCatalogPayload' 'addCatalogPayload'
chk src/features/daftar/payloads.ts 'export function addManualPayload' 'addManualPayload'
chk src/features/daftar/payloads.ts 'export const setQuantityPayload' 'setQuantityPayload'
chk src/features/daftar/payloads.ts 'export const deletePayload' 'deletePayload'
chk src/features/daftar/payloads.ts 'export const setPhotoPayload' 'setPhotoPayload'
chk src/features/daftar/errors.ts 'export function messageForCode\(code: string \| null \| undefined, serverMessage\?: string\): string' 'messageForCode'
chk src/features/daftar/listView.ts 'export function buildListView\(items: ListItemRow\[\], catalog: CatalogData\): ListView' 'buildListView'
chk src/features/daftar/listView.ts 'export interface ListViewRow' 'ListViewRow'
chk src/features/daftar/listView.ts 'export interface ListSummary' 'ListSummary'
chk src/features/daftar/listSync.ts 'export const getListSyncState' 'getListSyncState'
chk src/features/daftar/listSync.ts 'export const requestListRefresh' 'requestListRefresh'
chk src/features/daftar/format.ts 'export (function|const) formatQuantity' 'formatQuantity'
chk src/features/daftar/catalogSearch.ts 'export (function|const) searchProducts' 'searchProducts'
chk src/features/daftar/catalogSearch.ts 'export (function|const) findHit' 'findHit'
chk src/features/daftar/validation.ts 'export (function|const) validateCatalogAddForm' 'validateCatalogAddForm'
chk src/features/daftar/validation.ts 'export (function|const) validateManualItemForm' 'validateManualItemForm'
chk src/features/daftar/validation.ts 'export (function|const) parseQuantityInput' 'parseQuantityInput'
chk src/features/daftar/pendingPhotos.ts 'export (function|const) usePendingPhoto' 'usePendingPhoto'
chk src/features/daftar/pendingPhotos.ts 'export (function|const) setPendingPhoto' 'setPendingPhoto'
chk src/features/daftar/pendingPhotos.ts 'export (function|const) clearPendingPhoto' 'clearPendingPhoto'
chk src/features/daftar/photoFlow.ts 'export (async function|function|const) preparePhoto' 'preparePhoto'
chk src/features/daftar/photoFlow.ts 'export (async function|function|const) uploadPrepared' 'uploadPrepared'
chk src/features/daftar/photoFlow.ts 'export type PhotoPrep' 'PhotoPrep'
chk src/features/daftar/photoDeps.ts 'export const photoDeps' 'photoDeps'
chk src/features/daftar/TextField.tsx 'export (function|const) TextField' 'TextField'
chk src/features/daftar/ListItemCard.tsx 'export function ListItemCard' 'ListItemCard'
chk src/components/ConfirmDialog.tsx 'export default function ConfirmDialog' 'ConfirmDialog'
chk src/components/ui.ts 'export const btnPrimary' 'btnPrimary'
chk src/components/ui.ts 'export const btnSecondary' 'btnSecondary'

# ---------- STAGING (isi berkas disiapkan di folder sementara, repo belum disentuh) ----------
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
put() { mkdir -p "$STAGE/$(dirname "$1")"; cat > "$STAGE/$1"; }

put src/features/daftar/AddCatalogForm.tsx <<'KPS_EOF'
import { useMemo, useState } from 'react'
import { btnPrimary, btnSecondary } from '../../components/ui'
import { formatRupiah } from '../../lib/money'
import { useCatalog } from '../katalog/useCatalog'
import { findHit, searchProducts } from './catalogSearch'
import { formatQuantity } from './format'
import { queuedMessage } from './listIntents'
import type { ListViewRow } from './listView'
import { EnqueueError } from './OpStatusLine'
import { TextField } from './TextField'
import { useListOp } from './useListOp'
import { validateCatalogAddForm } from './validation'

const RESULT_LIMIT = 8

export function AddCatalogForm({
  workspaceId,
  rows,
  online,
  onDone,
  onCancel,
}: {
  workspaceId: string
  rows: ListViewRow[]
  online: boolean
  onDone: (message: string) => void
  onCancel: () => void
}) {
  const { data } = useCatalog(workspaceId)
  const op = useListOp(workspaceId)
  const [query, setQuery] = useState('')
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [qtyText, setQtyText] = useState('1')
  const [errors, setErrors] = useState<Partial<Record<'productId' | 'quantity', string>>>({})

  const search = useMemo(() => (data ? searchProducts(data, query, RESULT_LIMIT) : null), [data, query])
  const selected = data && selectedId ? findHit(data, selectedId) : null
  const existing = selected ? rows.find((r) => r.productId === selected.id) : undefined

  async function submit() {
    if (!selected) return
    const v = validateCatalogAddForm({
      productId: selected.id,
      quantityText: qtyText,
      allowFraction: selected.allowFraction,
    })
    if (!v.ok) {
      setErrors(v.errors)
      return
    }
    setErrors({})
    const intent = { kind: 'add_catalog', productId: v.value.productId, quantity: v.value.quantity } as const
    await op.submit(intent, () => onDone(queuedMessage(intent, selected.name)))
  }

  if (!data || !search) return <p role="status">Memuat katalog dari perangkat...</p>

  if (search.activeCount === 0) {
    return (
      <div className="space-y-3">
        <p className="text-sm">
          Katalog belum memiliki barang aktif. Admin perlu menambahkan barang di menu Katalog lebih dulu, atau
          gunakan barang manual.
        </p>
        <button type="button" className={btnSecondary} onClick={onCancel}>
          Tutup
        </button>
      </div>
    )
  }

  if (!selected) {
    return (
      <div className="space-y-3">
        <TextField id="cari-katalog" label="Cari barang di katalog" value={query} onChange={setQuery} />
        {errors.productId ? <p className="text-sm text-red-900">{errors.productId}</p> : null}
        {search.hits.length === 0 ? (
          <p className="text-sm">Tidak ada barang aktif yang cocok dengan pencarian.</p>
        ) : (
          <ul className="space-y-2">
            {search.hits.map((h) => (
              <li key={h.id}>
                <button
                  type="button"
                  onClick={() => setSelectedId(h.id)}
                  className="flex min-h-12 w-full cursor-pointer flex-col items-start rounded-md bg-white px-3 py-2 text-left ring-1 ring-black/25 hover:bg-black/5 active:bg-black/10"
                >
                  <span className="break-words font-semibold">{h.name}</span>
                  <span className="text-sm">
                    {h.unitName}
                    {h.price !== null ? ` · ${formatRupiah(h.price)}` : ' · Harga belum tersedia'}
                  </span>
                </button>
              </li>
            ))}
          </ul>
        )}
        {search.total > search.hits.length ? (
          <p className="text-xs text-ink/75">
            Menampilkan {search.hits.length} dari {search.total} barang. Persempit pencarian untuk melihat yang lain.
          </p>
        ) : null}
        <button type="button" className={btnSecondary} onClick={onCancel}>
          Batal
        </button>
      </div>
    )
  }

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault()
        void submit()
      }}
      className="space-y-3"
    >
      <div className="space-y-2 rounded-md bg-black/5 p-3">
        <p className="break-words font-semibold">{selected.name}</p>
        <p className="text-sm">
          {selected.unitName}
          {selected.price !== null ? ` · ${formatRupiah(selected.price)}` : ' · Harga belum tersedia'}
        </p>
        <button type="button" className={btnSecondary} onClick={() => setSelectedId(null)} disabled={op.busy}>
          Ganti barang
        </button>
      </div>
      <TextField
        id="tambah-katalog-jumlah"
        label="Jumlah"
        value={qtyText}
        onChange={setQtyText}
        error={errors.quantity}
        inputMode={selected.allowFraction ? 'decimal' : 'numeric'}
        hint={
          selected.allowFraction
            ? 'Boleh berpecahan, maksimal 3 angka di belakang koma.'
            : 'Satuan ini hanya menerima bilangan bulat.'
        }
        readOnly={op.busy}
      />
      {existing ? (
        <p className="text-sm">
          Barang ini sudah ada di daftar ({formatQuantity(existing.quantity)} {existing.unitName}). Jumlah yang Anda
          masukkan akan digabung dengan jumlah tersebut.
        </p>
      ) : null}
      <EnqueueError error={op.error} />
      <div className="flex flex-wrap gap-2">
        <button type="submit" className={btnPrimary} disabled={op.busy}>
          {op.busy ? 'Memasukkan ke antrean...' : 'Tambahkan ke daftar'}
        </button>
        <button type="button" className={btnSecondary} onClick={onCancel} disabled={op.busy}>
          Batal
        </button>
      </div>
      {!online ? (
        <p className="text-sm">Anda sedang offline. Penambahan masuk antrean dan dikirim saat koneksi tersedia.</p>
      ) : null}
    </form>
  )
}
KPS_EOF

put src/features/daftar/AddManualForm.tsx <<'KPS_EOF'
import { useRef, useState } from 'react'
import { btnPrimary, btnSecondary } from '../../components/ui'
import { createIdSlot, queuedMessage, type IdSlot } from './listIntents'
import { EnqueueError } from './OpStatusLine'
import { setPendingPhoto } from './pendingPhotos'
import { photoDeps } from './photoDeps'
import { preparePhoto } from './photoFlow'
import { TextField } from './TextField'
import { useListOp } from './useListOp'
import { validateManualItemForm } from './validation'

type FieldKey = 'name' | 'unit' | 'quantity' | 'note'

export const OFFLINE_PHOTO_MESSAGE = 'Foto memerlukan koneksi internet.'

export function AddManualForm({
  workspaceId,
  online,
  onDone,
  onCancel,
}: {
  workspaceId: string
  online: boolean
  onDone: (message: string) => void
  onCancel: () => void
}) {
  const op = useListOp(workspaceId)
  const [name, setName] = useState('')
  const [qty, setQty] = useState('1')
  const [unit, setUnit] = useState('')
  const [note, setNote] = useState('')
  const [file, setFile] = useState<File | null>(null)
  const [errors, setErrors] = useState<Partial<Record<FieldKey, string>>>({})
  const [photoError, setPhotoError] = useState<string | null>(null)
  const [preparing, setPreparing] = useState(false)
  const locked = op.busy || preparing
  // ID barang dibuat sekali per formulir; dipakai ulang bila memasukkan ke antrean diulang.
  const idSlot = useRef<IdSlot | null>(null)
  if (idSlot.current === null) idSlot.current = createIdSlot(() => crypto.randomUUID())

  async function submit() {
    const v = validateManualItemForm({ name, unit, quantityText: qty, note })
    if (!v.ok) {
      setErrors(v.errors)
      return
    }
    setErrors({})
    setPhotoError(null)
    if (file && !online) {
      setPhotoError(`${OFFLINE_PHOTO_MESSAGE} Hapus pilihan foto atau tunggu sampai online.`)
      return
    }

    setPreparing(true)
    const prep = await preparePhoto(photoDeps, workspaceId, file)
    setPreparing(false)
    if (prep.kind === 'invalid') {
      setPhotoError(prep.message)
      return
    }

    const slot = idSlot.current
    if (slot === null) return
    const id = slot.get()
    const photoPath = prep.kind === 'ready' ? prep.path : null
    const later = prep.kind === 'upload_failed' ? prep : null
    const intent = { kind: 'add_manual', id, ...v.value, photoPath } as const
    await op.submit(intent, () => {
      slot.reset()
      if (later) setPendingPhoto(id, { blob: later.blob, mime: later.mime })
      onDone(queuedMessage(intent, v.value.name, { photoPending: later !== null }))
    })
  }

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault()
        void submit()
      }}
      className="space-y-3"
    >
      <TextField id="manual-nama" label="Nama barang" value={name} onChange={setName} error={errors.name} readOnly={locked} />
      <TextField
        id="manual-jumlah"
        label="Jumlah"
        value={qty}
        onChange={setQty}
        error={errors.quantity}
        inputMode="decimal"
        hint="Boleh berpecahan, maksimal 3 angka di belakang koma."
        readOnly={locked}
      />
      <TextField
        id="manual-satuan"
        label="Satuan"
        value={unit}
        onChange={setUnit}
        error={errors.unit}
        hint="Contoh: kg, pak, pcs."
        readOnly={locked}
      />
      <TextField
        id="manual-catatan"
        label="Catatan (opsional)"
        value={note}
        onChange={setNote}
        error={errors.note}
        multiline
        readOnly={locked}
      />
      <div className="space-y-1">
        <label htmlFor="manual-foto" className="block text-sm font-semibold">
          Foto (opsional)
        </label>
        <input
          id="manual-foto"
          type="file"
          accept="image/*"
          disabled={locked || !online}
          aria-describedby="manual-foto-info"
          onChange={(e) => setFile(e.target.files?.[0] ?? null)}
          className="block w-full text-base file:mr-3 file:min-h-12 file:cursor-pointer file:rounded-md file:border-0 file:bg-white file:px-4 file:ring-1 file:ring-black/25"
        />
        <p id="manual-foto-info" className="text-xs text-ink/75">
          {online
            ? 'Barang manual tidak memiliki harga di daftar. Harga diisi saat belanja.'
            : OFFLINE_PHOTO_MESSAGE}
        </p>
        {photoError ? <p className="text-sm text-red-900">{photoError}</p> : null}
      </div>
      <EnqueueError error={op.error} />
      <div className="flex flex-wrap gap-2">
        <button type="submit" className={btnPrimary} disabled={locked}>
          {preparing ? 'Memproses foto...' : op.busy ? 'Memasukkan ke antrean...' : 'Tambahkan ke daftar'}
        </button>
        <button type="button" className={btnSecondary} onClick={onCancel} disabled={locked}>
          Batal
        </button>
      </div>
      {!online ? (
        <p className="text-sm">Anda sedang offline. Penambahan masuk antrean dan dikirim saat koneksi tersedia.</p>
      ) : null}
    </form>
  )
}
KPS_EOF

put src/features/daftar/EditableItemCard.tsx <<'KPS_EOF'
import { useRef, useState, type ChangeEvent } from 'react'
import ConfirmDialog from '../../components/ConfirmDialog'
import { btnPrimary, btnSecondary } from '../../components/ui'
import type { SyncStatus } from '../katalog/catalogSync'
import { queuedMessage } from './listIntents'
import { ListItemCard } from './ListItemCard'
import type { OverlayRow } from './listOverlay'
import { EnqueueError, RowStatusLine } from './OpStatusLine'
import { clearPendingPhoto, setPendingPhoto, usePendingPhoto } from './pendingPhotos'
import { photoDeps } from './photoDeps'
import { preparePhoto, uploadPrepared, type PhotoPrep } from './photoFlow'
import { TextField } from './TextField'
import { useListOp } from './useListOp'
import { parseQuantityInput } from './validation'

export const PROVISIONAL_MESSAGE = 'Barang ini masih menunggu dikirim. Ubah atau hapus setelah terkirim.'
export const OFFLINE_PHOTO_MESSAGE = 'Foto memerlukan koneksi internet.'

export function EditableItemCard({
  row,
  photoUrl,
  catalogStatus,
  workspaceId,
  online,
  onFeedback,
}: {
  row: OverlayRow
  photoUrl: string | undefined
  catalogStatus: SyncStatus
  workspaceId: string
  online: boolean
  onFeedback: (message: string) => void
}) {
  const op = useListOp(workspaceId)
  const pendingPhoto = usePendingPhoto(row.id)
  const fileRef = useRef<HTMLInputElement>(null)
  const [editing, setEditing] = useState(false)
  const [qtyText, setQtyText] = useState('')
  const [qtyError, setQtyError] = useState<string | undefined>(undefined)
  const [confirmDelete, setConfirmDelete] = useState(false)
  const [photoBusy, setPhotoBusy] = useState(false)
  const [photoMsg, setPhotoMsg] = useState<string | null>(null)

  const blocked = op.busy || photoBusy || row.provisional
  const photoBlocked = blocked || !online
  const canAttachPhoto = row.kind === 'manual' && !row.photoPath && !row.provisional

  function startEdit() {
    setQtyText(row.quantity.replace('.', ','))
    setQtyError(undefined)
    setEditing(true)
  }

  function saveQuantity() {
    const q = parseQuantityInput(qtyText, { allowFraction: row.allowFraction })
    if (!q.ok) {
      setQtyError(q.message)
      return
    }
    setQtyError(undefined)
    if (q.value === row.quantity) {
      setEditing(false)
      return
    }
    const intent = { kind: 'set_quantity', itemId: row.id, quantity: q.value } as const
    void op.submit(intent, () => {
      setEditing(false)
      onFeedback(queuedMessage(intent, row.name, { unit: row.unitName }))
    })
  }

  function remove() {
    setConfirmDelete(false)
    const intent = { kind: 'delete', itemId: row.id } as const
    void op.submit(intent, () => onFeedback(queuedMessage(intent, row.name)))
  }

  async function attach(prep: PhotoPrep) {
    if (prep.kind === 'invalid') {
      setPhotoMsg(prep.message)
      return
    }
    if (prep.kind === 'upload_failed') {
      setPendingPhoto(row.id, { blob: prep.blob, mime: prep.mime })
      setPhotoMsg(`${prep.message} Foto disimpan sementara di perangkat ini sampai halaman dimuat ulang.`)
      return
    }
    if (prep.kind !== 'ready') return
    const intent = { kind: 'set_photo', itemId: row.id, photoPath: prep.path } as const
    await op.submit(intent, () => {
      clearPendingPhoto(row.id)
      onFeedback(queuedMessage(intent, row.name))
    })
  }

  async function onPick(e: ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0] ?? null
    e.target.value = ''
    if (!file) return
    setPhotoBusy(true)
    setPhotoMsg(null)
    const prep = await preparePhoto(photoDeps, workspaceId, file)
    setPhotoBusy(false)
    await attach(prep)
  }

  async function retryStoredPhoto() {
    if (!pendingPhoto) return
    setPhotoBusy(true)
    setPhotoMsg(null)
    const prep = await uploadPrepared(photoDeps, workspaceId, pendingPhoto.blob, pendingPhoto.mime)
    setPhotoBusy(false)
    await attach(prep)
  }

  return (
    <ListItemCard row={row} photoUrl={photoUrl} catalogStatus={catalogStatus}>
      <RowStatusLine status={row.status} />
      {row.provisional ? <p className="text-sm">{PROVISIONAL_MESSAGE}</p> : null}
      {editing ? (
        <form
          noValidate
          onSubmit={(e) => {
            e.preventDefault()
            saveQuantity()
          }}
          className="space-y-2 pt-1"
        >
          <TextField
            id={`jumlah-${row.id}`}
            label="Jumlah baru"
            value={qtyText}
            onChange={setQtyText}
            error={qtyError}
            inputMode={row.allowFraction ? 'decimal' : 'numeric'}
            hint={row.allowFraction ? 'Boleh berpecahan, maksimal 3 angka di belakang koma.' : 'Satuan ini hanya menerima bilangan bulat.'}
            readOnly={op.busy}
          />
          <div className="flex flex-wrap gap-2">
            <button type="submit" className={btnPrimary} disabled={op.busy}>
              {op.busy ? 'Memasukkan ke antrean...' : 'Simpan'}
            </button>
            <button type="button" className={btnSecondary} onClick={() => setEditing(false)} disabled={op.busy}>
              Batal
            </button>
          </div>
        </form>
      ) : (
        <div className="flex flex-wrap gap-2 pt-1">
          <button type="button" className={btnSecondary} onClick={startEdit} disabled={blocked}>
            Ubah jumlah
          </button>
          <button type="button" className={btnSecondary} onClick={() => setConfirmDelete(true)} disabled={blocked}>
            Hapus
          </button>
          {canAttachPhoto ? (
            pendingPhoto ? (
              <button type="button" className={btnSecondary} onClick={() => void retryStoredPhoto()} disabled={photoBlocked}>
                {photoBusy ? 'Mengunggah...' : 'Coba unggah foto lagi'}
              </button>
            ) : (
              <button type="button" className={btnSecondary} onClick={() => fileRef.current?.click()} disabled={photoBlocked}>
                {photoBusy ? 'Memproses foto...' : 'Tambah foto'}
              </button>
            )
          ) : null}
        </div>
      )}
      {canAttachPhoto && !online ? <p className="text-xs text-ink/75">{OFFLINE_PHOTO_MESSAGE}</p> : null}
      <EnqueueError error={op.error} />
      {photoMsg ? (
        <p role="alert" className="text-sm text-red-900">
          {photoMsg}
        </p>
      ) : null}
      <input ref={fileRef} type="file" accept="image/*" className="hidden" onChange={(e) => void onPick(e)} />
      <ConfirmDialog
        open={confirmDelete}
        title="Hapus barang?"
        message={`Hapus "${row.name}" dari daftar kebutuhan? Anda dapat menambahkannya lagi nanti.`}
        confirmLabel="Hapus"
        cancelLabel="Batal"
        onConfirm={remove}
        onCancel={() => setConfirmDelete(false)}
      />
    </ListItemCard>
  )
}
KPS_EOF

put src/features/daftar/OpStatusLine.tsx <<'KPS_EOF'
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
KPS_EOF

put src/features/daftar/listEnqueue.test.ts <<'KPS_EOF'
import { describe, expect, it, vi } from 'vitest'
import { ENQUEUE_FAILED_MESSAGE, createListSubmitter } from './listEnqueue'

const ctx = { workspaceId: 'w1', userId: 'u1' }

describe('createListSubmitter', () => {
  it('memasukkan operasi ke antrean dengan workspace dan pengguna sesi aktif', async () => {
    const enqueue = vi.fn(async () => ({ op_id: 'op-1' }))
    const submit = createListSubmitter(enqueue)
    const r = await submit(ctx, 'list_set_quantity', { item_id: 'x', quantity: 2 })
    expect(r).toEqual({ ok: true, opId: 'op-1' })
    expect(enqueue).toHaveBeenCalledWith({
      op_type: 'list_set_quantity',
      payload: { item_id: 'x', quantity: 2 },
      user_id: 'u1',
      workspace_id: 'w1',
    })
  })

  it('kunci payload diteruskan apa adanya', async () => {
    const seen: Array<Record<string, unknown>> = []
    const enqueue = async (input: { payload: Record<string, unknown> }) => {
      seen.push(input.payload)
      return { op_id: 'o' }
    }
    const payload = { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1.5 }
    await createListSubmitter(enqueue)(ctx, 'list_add_manual', payload)
    expect(seen[0]).toBe(payload)
  })

  it('op_id yang diberikan dipakai, tanpa membuat sendiri', async () => {
    const enqueue = vi.fn(async (i: { op_id?: string }) => ({ op_id: i.op_id ?? 'baru' }))
    const r = await createListSubmitter(enqueue)(ctx, 'list_delete', { item_id: 'x' }, { opId: 'tetap' })
    expect(r).toEqual({ ok: true, opId: 'tetap' })
  })

  it('gagal memasukkan ke antrean: pesan jujur, tanpa klaim tersimpan', async () => {
    const submit = createListSubmitter(async () => {
      throw new Error('IndexedDB penuh')
    })
    const r = await submit(ctx, 'list_delete', { item_id: 'x' })
    expect(r).toEqual({ ok: false, code: 'ENQUEUE_FAILED', message: ENQUEUE_FAILED_MESSAGE })
    expect(ENQUEUE_FAILED_MESSAGE).not.toMatch(/tersimpan|berhasil/i)
  })
})
KPS_EOF

put src/features/daftar/listEnqueue.ts <<'KPS_EOF'
import type { NewOpInput } from '../../lib/queue-types'
import type { ListOpType } from './types'

export type ListContext = { workspaceId: string; userId: string }

// Hasil memasukkan operasi ke antrean di perangkat ini. BUKAN konfirmasi server (SYNC-006).
export type EnqueueResult = { ok: true; opId: string } | { ok: false; code: string; message: string }

export type EnqueueFn = (input: NewOpInput) => Promise<{ op_id: string }>

export const ENQUEUE_FAILED_MESSAGE = 'Perubahan tidak dapat dimasukkan ke antrean di perangkat ini. Coba lagi.'

// Semua penulisan daftar masuk antrean, juga saat online. Pengiriman langsung di luar antrean dapat
// melompati operasi tertunda pada barang yang sama dan membalik "perubahan terakhir menang" (SYNC-015).
export function createListSubmitter(enqueue: EnqueueFn) {
  return async function submit(
    ctx: ListContext,
    opType: ListOpType,
    payload: Record<string, unknown>,
    options: { opId?: string } = {},
  ): Promise<EnqueueResult> {
    try {
      const op = await enqueue({
        ...(options.opId ? { op_id: options.opId } : {}),
        op_type: opType,
        payload,
        user_id: ctx.userId,
        workspace_id: ctx.workspaceId,
      })
      return { ok: true, opId: op.op_id }
    } catch {
      return { ok: false, code: 'ENQUEUE_FAILED', message: ENQUEUE_FAILED_MESSAGE }
    }
  }
}
KPS_EOF

put src/features/daftar/listIntents.test.ts <<'KPS_EOF'
import { describe, expect, it } from 'vitest'
import { createIdSlot, intentToOp, queuedMessage, type ListIntent } from './listIntents'

describe('intentToOp (kunci payload mengikuti DB Bagian 3, bagian 5)', () => {
  it('add_catalog_to_list', () => {
    expect(intentToOp({ kind: 'add_catalog', productId: 'p1', quantity: '2.5' })).toEqual({
      opType: 'add_catalog_to_list',
      payload: { product_id: 'p1', quantity: 2.5 },
    })
  })
  it('list_add_manual dengan dan tanpa catatan atau foto', () => {
    expect(
      intentToOp({ kind: 'add_manual', id: 'm1', name: 'Kunci', unit: 'pcs', quantity: '1', note: null, photoPath: null }),
    ).toEqual({ opType: 'list_add_manual', payload: { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 } })
    expect(
      intentToOp({ kind: 'add_manual', id: 'm1', name: 'K', unit: 'u', quantity: '1', note: 'n', photoPath: 'w/a.jpg' }).payload,
    ).toEqual({ id: 'm1', name: 'K', unit: 'u', quantity: 1, note: 'n', photo_path: 'w/a.jpg' })
  })
  it('list_set_quantity, list_delete, list_set_photo', () => {
    expect(intentToOp({ kind: 'set_quantity', itemId: 'i', quantity: '3' })).toEqual({
      opType: 'list_set_quantity',
      payload: { item_id: 'i', quantity: 3 },
    })
    expect(intentToOp({ kind: 'delete', itemId: 'i' })).toEqual({ opType: 'list_delete', payload: { item_id: 'i' } })
    expect(intentToOp({ kind: 'set_photo', itemId: 'i', photoPath: 'w/a.jpg' })).toEqual({
      opType: 'list_set_photo',
      payload: { item_id: 'i', photo_path: 'w/a.jpg' },
    })
  })
})

describe('createIdSlot', () => {
  it('ID sama selama belum di-reset, termasuk bila enqueue diulang', () => {
    let n = 0
    const slot = createIdSlot(() => `id-${++n}`)
    expect(slot.get()).toBe('id-1')
    expect(slot.get()).toBe('id-1')
    expect(n).toBe(1)
    slot.reset()
    expect(slot.get()).toBe('id-2')
  })
})

describe('queuedMessage (SYNC-006)', () => {
  const intents: ListIntent[] = [
    { kind: 'add_catalog', productId: 'p', quantity: '1' },
    { kind: 'add_manual', id: 'm', name: 'Kunci', unit: 'pcs', quantity: '1', note: null, photoPath: null },
    { kind: 'set_quantity', itemId: 'i', quantity: '3' },
    { kind: 'delete', itemId: 'i' },
    { kind: 'set_photo', itemId: 'i', photoPath: 'w/a.jpg' },
  ]
  it('menyebut antrean dan menunggu dikirim, tanpa klaim tersimpan atau berhasil', () => {
    for (const i of intents) {
      const m = queuedMessage(i, 'Beras', { unit: 'kg' })
      expect(m).toContain('menunggu dikirim ke server')
      expect(m).not.toMatch(/tersimpan|berhasil|disimpan|ditambahkan ke daftar/i)
    }
    expect(queuedMessage(intents[1]!, 'Kunci', { photoPending: true })).toContain('Fotonya belum terunggah')
  })
})
KPS_EOF

put src/features/daftar/listIntents.ts <<'KPS_EOF'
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
KPS_EOF

put src/features/daftar/listOverlay.test.ts <<'KPS_EOF'
import { describe, expect, it } from 'vitest'
import type { QueuedOp } from '../../lib/queue-types'
import type { CatalogData } from '../katalog/types'
import { buildOverlayView, failureReason, pendingNote, PROVISIONAL_PREFIX } from './listOverlay'
import type { ListItemRow } from './types'

const WS = 'w1'
let seq = 0

function op(type: string, payload: Record<string, unknown>, p: Partial<QueuedOp> = {}): QueuedOp {
  seq += 1
  return {
    op_id: `op-${seq}`,
    op_type: type,
    payload,
    status: 'pending',
    attempts: 0,
    depends_on: null,
    created_at: 1_000 + seq,
    user_id: 'u1',
    workspace_id: WS,
    failure_kind: null,
    error_code: null,
    error_message: null,
    next_attempt_at: null,
    updated_at: 1_000 + seq,
    ...p,
  }
}

const row = (p: Partial<ListItemRow> & { id: string }): ListItemRow => ({
  workspace_id: WS,
  shopping_list_id: 'l1',
  product_id: null,
  manual_name: null,
  manual_unit: null,
  photo_path: null,
  note: null,
  quantity_needed: '1',
  created_at: '2026-11-01T00:00:00Z',
  updated_at: '2026-11-01T00:00:00Z',
  ...p,
})

const catalog: CatalogData = {
  categories: [{ id: 'c1', workspace_id: WS, name: 'Umum', is_archived: false, updated_at: '' }],
  units: [{ id: 'u-kg', workspace_id: WS, name: 'kg', is_archived: false, updated_at: '', allow_fraction: true }],
  products: [
    { id: 'p-beras', workspace_id: WS, category_id: 'c1', unit_id: 'u-kg', name: 'Beras', photo_path: null, price: '10000', is_archived: false, updated_at: '' },
    { id: 'p-gula', workspace_id: WS, category_id: 'c1', unit_id: 'u-kg', name: 'Gula', photo_path: null, price: null, is_archived: false, updated_at: '' },
  ],
}

const deepFreeze = <T,>(o: T): T => {
  if (o && typeof o === 'object') {
    Object.values(o as object).forEach(deepFreeze)
    Object.freeze(o)
  }
  return o
}

const find = (v: ReturnType<typeof buildOverlayView>, id: string) => v.rows.find((r) => r.id === id)

describe('tanpa operasi', () => {
  it('sama dengan data server', () => {
    const v = buildOverlayView([row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' })], catalog, [])
    expect(v.rows).toHaveLength(1)
    expect(v.rows[0]).toMatchObject({ status: null, provisional: false, quantity: '2' })
    expect(v.summary.total).toBe('20000')
    expect(v.pendingCount).toBe(0)
  })
})

describe('add_catalog_to_list (meniru FR-016 sebagai tampilan)', () => {
  it('digabung ke baris aktif produk yang sama', () => {
    const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' })]
    const v = buildOverlayView(base, catalog, [op('add_catalog_to_list', { product_id: 'p-beras', quantity: 3 })])
    expect(v.rows).toHaveLength(1)
    expect(find(v, 'a')).toMatchObject({ quantity: '5', status: { kind: 'pending', label: 'Menunggu dikirim' } })
    expect(v.summary.total).toBe('50000')
  })

  it('membuat baris sementara bila produk belum ada, dan dua tambahan beruntun digabung', () => {
    const o1 = op('add_catalog_to_list', { product_id: 'p-beras', quantity: 1 })
    const o2 = op('add_catalog_to_list', { product_id: 'p-beras', quantity: 1.5 })
    const v = buildOverlayView([], catalog, [o2, o1])
    expect(v.rows).toHaveLength(1)
    const r = v.rows[0]!
    expect(r.id).toBe(PROVISIONAL_PREFIX + o1.op_id)
    expect(r).toMatchObject({ provisional: true, quantity: '2.5', name: 'Beras' })
  })

  it('setelah dihapus, penambahan membuat baris baru', () => {
    const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' })]
    const v = buildOverlayView(base, catalog, [
      op('list_delete', { item_id: 'a' }),
      op('add_catalog_to_list', { product_id: 'p-beras', quantity: 1 }),
    ])
    expect(v.rows).toHaveLength(1)
    expect(v.rows[0]).toMatchObject({ provisional: true, quantity: '1' })
  })
})

describe('list_add_manual, list_set_quantity, list_delete', () => {
  it('menambah baris manual dengan ID dari klien', () => {
    const v = buildOverlayView([], catalog, [op('list_add_manual', { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1.5, note: 'besar' })])
    expect(find(v, 'm1')).toMatchObject({ kind: 'manual', name: 'Kunci', unitName: 'pcs', quantity: '1.5', note: 'besar', provisional: false })
    expect(v.summary.unpricedCount).toBe(1)
  })

  it('tidak menggandakan bila server sudah memuat ID yang sama', () => {
    const v = buildOverlayView([row({ id: 'm1', manual_name: 'Kunci', manual_unit: 'pcs' })], catalog, [
      op('list_add_manual', { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 }, { status: 'done' }),
    ])
    expect(v.rows).toHaveLength(1)
    expect(v.rows[0]!.status).toBeNull()
  })

  it('urutan operasi pada barang yang sama terjaga: yang terakhir menang', () => {
    const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '1' })]
    const o1 = op('list_set_quantity', { item_id: 'a', quantity: 5 })
    const o2 = op('list_set_quantity', { item_id: 'a', quantity: 8 })
    expect(find(buildOverlayView(base, catalog, [o2, o1]), 'a')!.quantity).toBe('8') // urutan masukan tidak penting
    expect(find(buildOverlayView(base, catalog, [o1]), 'a')!.quantity).toBe('5')
  })

  it('ubah jumlah pada barang manual yang belum terkirim ikut ke baris itu', () => {
    const v = buildOverlayView([], catalog, [
      op('list_add_manual', { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 }),
      op('list_set_quantity', { item_id: 'm1', quantity: 4 }),
    ])
    expect(find(v, 'm1')!.quantity).toBe('4')
    expect(v.unattached).toHaveLength(0)
  })

  it('hapus menyembunyikan baris dan memotong estimasi', () => {
    const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' }), row({ id: 'b', product_id: 'p-gula' })]
    const v = buildOverlayView(base, catalog, [op('list_delete', { item_id: 'a' })])
    expect(v.rows.map((r) => r.id)).toEqual(['b'])
    expect(v.summary).toMatchObject({ total: '0', itemCount: 1, unpricedCount: 1 })
    expect(v.pendingCount).toBe(1)
  })
})

describe('penanda status', () => {
  const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '1' })]
  it('Menunggu dikirim, Mengirim', () => {
    expect(find(buildOverlayView(base, catalog, [op('list_set_quantity', { item_id: 'a', quantity: 2 })]), 'a')!.status).toMatchObject({ kind: 'pending', label: 'Menunggu dikirim' })
    expect(find(buildOverlayView(base, catalog, [op('list_set_quantity', { item_id: 'a', quantity: 2 }, { status: 'syncing' })]), 'a')!.status).toMatchObject({ kind: 'syncing', label: 'Mengirim' })
  })
  it('done tetap ikut berlaku tetapi tanpa penanda', () => {
    const v = buildOverlayView(base, catalog, [op('list_set_quantity', { item_id: 'a', quantity: 9 }, { status: 'done' })])
    expect(find(v, 'a')).toMatchObject({ quantity: '9', status: null })
    expect(v.pendingCount).toBe(0)
  })
  it('tidak ada klaim tersimpan atau berhasil pada penanda sebelum done', () => {
    const labels = ['pending', 'syncing', 'failed'].map((status) => {
      const o = op('list_set_quantity', { item_id: 'a', quantity: 2 }, { status: status as QueuedOp['status'], failure_kind: status === 'failed' ? 'rejected' : null, error_code: status === 'failed' ? 'KPS_ITEM_MOVED' : null })
      return find(buildOverlayView(base, catalog, [o]), 'a')!.status!.label
    })
    for (const l of labels) expect(l).not.toMatch(/tersimpan|berhasil|disimpan/i)
  })
})

describe('operasi gagal tetap terlihat (SYNC-016)', () => {
  const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' })]

  it('ubah jumlah gagal: baris tetap dengan jumlah lama, data yang diminta terlihat', () => {
    const o = op('list_set_quantity', { item_id: 'a', quantity: 7 }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_ITEM_MOVED' })
    const r = find(buildOverlayView(base, catalog, [o]), 'a')!
    expect(r.quantity).toBe('2')
    expect(r.status).toMatchObject({ kind: 'failed' })
    expect(r.status!.label).toContain('Gagal: Barang ini sudah dipindahkan ke sesi belanja')
    expect(r.status!.detail).toContain('Jumlah yang diminta: 7')
  })

  it('hapus gagal: baris tidak hilang', () => {
    const o = op('list_delete', { item_id: 'a' }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_TARGET_NOT_FOUND' })
    const v = buildOverlayView(base, catalog, [o])
    expect(v.rows.map((r) => r.id)).toEqual(['a'])
    expect(v.rows[0]!.status!.kind).toBe('failed')
  })

  it('tambah manual gagal: baris tetap terlihat tetapi tidak dihitung di estimasi dan jumlah barang', () => {
    const o = op('list_add_manual', { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_TEXT_TOO_LONG' })
    const v = buildOverlayView(base, catalog, [o])
    expect(v.rows.map((r) => r.id).sort()).toEqual(['a', 'm1'])
    expect(find(v, 'm1')!.status!.kind).toBe('failed')
    expect(v.summary.itemCount).toBe(1)
    expect(v.pendingCount).toBe(1)
  })

  it('tambah katalog gagal: baris sendiri, tidak menggabung ke baris yang ada', () => {
    const o = op('add_catalog_to_list', { product_id: 'p-beras', quantity: 3 }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_PRODUCT_ARCHIVED' })
    const v = buildOverlayView(base, catalog, [o])
    expect(find(v, 'a')!.quantity).toBe('2')
    expect(v.rows).toHaveLength(2)
    expect(v.summary.total).toBe('20000')
  })

  it('operasi lanjutan pada barang yang penambahannya gagal menempel pada baris itu, bukan hilang', () => {
    const add = op('list_add_manual', { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_CONFLICT' })
    const photo = op('list_set_photo', { item_id: 'm1', photo_path: 'w/a.jpg' }, { status: 'failed', failure_kind: 'dependency', error_code: 'KPS_DEPENDENCY_REJECTED', error_message: 'ditolak' })
    const v = buildOverlayView([], catalog, [add, photo])
    expect(v.unattached).toHaveLength(0)
    expect(find(v, 'm1')!.status!.detail).toContain('1 perubahan lain')
  })

  it('operasi tanpa barang sasaran tampil sebagai perubahan lepas', () => {
    const o = op('list_set_quantity', { item_id: 'hilang', quantity: 1 }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_ITEM_DELETED' })
    const v = buildOverlayView(base, catalog, [o])
    expect(v.unattached).toHaveLength(1)
    expect(v.unattached[0]!.text).toContain('Ubah jumlah: Gagal:')
  })

  it('alasan gagal karena batas percobaan', () => {
    expect(failureReason({ failure_kind: 'retry_exhausted', error_code: 'NETWORK', error_message: 'putus' })).toBe('tidak terkirim setelah beberapa percobaan (putus)')
    expect(failureReason({ failure_kind: 'rejected', error_code: 'KPS_ITEM_MOVED', error_message: null })).toContain('dipindahkan')
  })
})

describe('murni', () => {
  it('tidak mengubah masukan dan tidak menulis listItems', async () => {
    const base = deepFreeze([row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' })])
    const ops = deepFreeze([
      op('add_catalog_to_list', { product_id: 'p-beras', quantity: 1 }),
      op('list_set_quantity', { item_id: 'a', quantity: 4 }),
      op('list_delete', { item_id: 'zzz' }),
    ])
    const v = buildOverlayView(base, deepFreeze(catalog), ops)
    expect(v.rows.length).toBeGreaterThan(0)
    expect(base[0]!.quantity_needed).toBe('2')
  })
})

describe('estimasi dan keterangan belum tersimpan (FR-021)', () => {
  it('estimasi dari tampilan overlay dan jumlah perubahan yang belum tersimpan', () => {
    const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' })]
    const v = buildOverlayView(base, catalog, [
      op('list_set_quantity', { item_id: 'a', quantity: 5 }, { status: 'done' }),
      op('add_catalog_to_list', { product_id: 'p-beras', quantity: 1 }),
      op('list_add_manual', { id: 'm', name: 'Kunci', unit: 'pcs', quantity: 1 }, { status: 'syncing' }),
      op('list_delete', { item_id: 'x' }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_TARGET_NOT_FOUND' }),
    ])
    expect(v.summary.total).toBe('60000') // 5 + 1 beras
    expect(v.summary.unpricedCount).toBe(1) // barang manual
    expect(v.pendingCount).toBe(3) // pending, syncing, failed; done tidak dihitung
    expect(pendingNote(v.pendingCount)).toBe('Ada 3 perubahan yang belum tersimpan di server')
  })
  it('tanpa perubahan tertunda, tidak ada keterangan', () => {
    expect(pendingNote(0)).toBeNull()
  })
})
KPS_EOF

put src/features/daftar/listOverlay.ts <<'KPS_EOF'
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

const TYPE_LABEL: Record<string, string> = {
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
KPS_EOF

put src/features/daftar/overlaySettle.test.ts <<'KPS_EOF'
import { describe, expect, it } from 'vitest'
import type { QueuedOp } from '../../lib/queue-types'
import { filterUnsettledDone, isSettled } from './overlaySettle'

const op = (p: Partial<QueuedOp>): QueuedOp =>
  ({ op_id: 'o', op_type: 'add_catalog_to_list', payload: {}, status: 'done', attempts: 1, depends_on: null, created_at: 100, user_id: 'u', workspace_id: 'w', failure_kind: null, error_code: null, error_message: null, next_attempt_at: null, updated_at: 1000, ...p }) as QueuedOp

describe('isSettled', () => {
  it('menunggu penyelarasan yang dimulai setelah operasi dijawab dan sudah masuk ke Dexie', () => {
    const o = op({})
    expect(isSettled(o, { startedAt: null, itemsChangedAt: null })).toBe(false)
    expect(isSettled(o, { startedAt: 900, itemsChangedAt: 1500 })).toBe(false) // mulai sebelum operasi dijawab
    expect(isSettled(o, { startedAt: 1100, itemsChangedAt: 1050 })).toBe(false) // baris belum berganti
    expect(isSettled(o, { startedAt: 1100, itemsChangedAt: null })).toBe(false)
    expect(isSettled(o, { startedAt: 1100, itemsChangedAt: 1200 })).toBe(true)
    expect(isSettled(op({ status: 'pending' }), { startedAt: 1100, itemsChangedAt: 1200 })).toBe(false)
  })
})

describe('filterUnsettledDone', () => {
  it('menyisakan yang belum selesai, dan done yang belum terselaraskan dari sesi halaman ini', () => {
    const ops = [
      op({ op_id: 'p', status: 'pending' }),
      op({ op_id: 'f', status: 'failed' }),
      op({ op_id: 'lama', status: 'done', updated_at: 10 }), // sesi halaman sebelumnya
      op({ op_id: 'baru', status: 'done', updated_at: 1000 }),
      op({ op_id: 'selesai', status: 'done', updated_at: 1000 }),
    ]
    const mark = { startedAt: 1100, itemsChangedAt: 1200 }
    expect(filterUnsettledDone(ops.slice(0, 4), { startedAt: null, itemsChangedAt: null }, 500).map((o) => o.op_id)).toEqual(['p', 'f', 'baru'])
    expect(filterUnsettledDone(ops, mark, 500).map((o) => o.op_id)).toEqual(['p', 'f'])
  })
})
KPS_EOF

put src/features/daftar/overlaySettle.ts <<'KPS_EOF'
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
KPS_EOF

put src/features/daftar/submitListOp.ts <<'KPS_EOF'
import { getSyncEngine } from '../sync/syncRuntime'
import { createListSubmitter } from './listEnqueue'

export type { EnqueueResult, ListContext } from './listEnqueue'

// Titik tunggal penulisan daftar: enqueue ke antrean. Pengiriman ke server dikerjakan mesin sinkronisasi.
export const submitListOp = createListSubmitter((input) => getSyncEngine().enqueue(input))
KPS_EOF

put src/features/daftar/useListOp.ts <<'KPS_EOF'
import { useCallback, useRef, useState } from 'react'
import { useAuth } from '../../auth/AuthProvider'
import { intentToOp, type ListIntent } from './listIntents'
import { submitListOp } from './submitListOp'

// Memasukkan satu operasi daftar ke antrean. Selesai berarti operasi tercatat di perangkat dan menunggu
// dikirim, bukan tersimpan di server (SYNC-006). Percobaan ulang dikerjakan mesin sinkronisasi.
export function useListOp(workspaceId: string) {
  const { state } = useAuth()
  const userId = state.status === 'ready' ? state.user.id : null
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const locked = useRef(false)

  const submit = useCallback(
    async (intent: ListIntent, onQueued: () => void): Promise<boolean> => {
      if (locked.current) return false
      if (userId === null) {
        setError('Sesi login tidak ditemukan. Masuk kembali, lalu coba lagi.')
        return false
      }
      locked.current = true
      setBusy(true)
      setError(null)
      try {
        const { opType, payload } = intentToOp(intent)
        const r = await submitListOp({ workspaceId, userId }, opType, payload)
        if (!r.ok) {
          setError(r.message)
          return false
        }
        onQueued()
        return true
      } finally {
        locked.current = false
        setBusy(false)
      }
    },
    [workspaceId, userId],
  )

  return { busy, error, submit }
}
KPS_EOF

put src/features/daftar/useListOps.test.ts <<'KPS_EOF'
import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('./listSync', () => ({ getListRunStartedAt: () => null }))
vi.mock('../katalog/catalogStore', () => ({ describeError: (e: unknown) => String(e) }))

import { getDb } from '../../lib/db'
import type { QueuedOp } from '../../lib/queue-types'
import { listOpsQuery } from './useListOps'

const db = getDb()
const mk = (p: Partial<QueuedOp> & { op_id: string }): QueuedOp => ({
  op_type: 'list_set_quantity',
  payload: {},
  status: 'pending',
  attempts: 0,
  depends_on: null,
  created_at: Date.now(),
  user_id: 'u1',
  workspace_id: 'w1',
  failure_kind: null,
  error_code: null,
  error_message: null,
  next_attempt_at: null,
  updated_at: Date.now(),
  ...p,
})

function readOnce(userId: string, workspaceId: string): Promise<QueuedOp[]> {
  return new Promise((resolve, reject) => {
    const sub = listOpsQuery(userId, workspaceId, Date.now()).subscribe({
      next: (v) => {
        resolve(v)
        setTimeout(() => sub.unsubscribe(), 0)
      },
      error: reject,
    })
  })
}

beforeEach(async () => {
  await db.ops.clear()
})

describe('listOpsQuery', () => {
  it('hanya operasi daftar milik pengguna dan workspace ini', async () => {
    await db.ops.bulkAdd([
      mk({ op_id: 'ok1' }),
      mk({ op_id: 'ok2', status: 'failed', failure_kind: 'rejected' }),
      mk({ op_id: 'ok3', status: 'done' }),
      mk({ op_id: 'akun-lain', user_id: 'u2' }),
      mk({ op_id: 'ws-lain', workspace_id: 'w2' }),
      mk({ op_id: 'sesi', op_type: 'session_set_status' }),
    ])
    const ids = (await readOnce('u1', 'w1')).map((o) => o.op_id).sort()
    expect(ids).toEqual(['ok1', 'ok2', 'ok3'])
  })

  it('membaca tidak menulis apa pun ke tabel listItems', async () => {
    await db.listItems.clear()
    await db.listItems.add({ id: 'x', workspace_id: 'w1', shopping_list_id: 'l', product_id: null, manual_name: 'A', manual_unit: 'u', photo_path: null, note: null, quantity_needed: '1', created_at: '', updated_at: '' })
    await db.ops.add(mk({ op_id: 'ok1' }))
    await readOnce('u1', 'w1')
    expect(await db.listItems.count()).toBe(1)
    expect((await db.listItems.get('x'))?.quantity_needed).toBe('1')
  })

  it('operasi done yang lama (di luar jendela) tidak ikut', async () => {
    const old = Date.now() - 8 * 24 * 60 * 60 * 1000
    await db.ops.bulkAdd([mk({ op_id: 'lama', status: 'done', created_at: old }), mk({ op_id: 'baru', status: 'done' })])
    expect((await readOnce('u1', 'w1')).map((o) => o.op_id)).toEqual(['baru'])
  })
})
KPS_EOF

put src/features/daftar/useListOps.ts <<'KPS_EOF'
import { liveQuery } from 'dexie'
import { useEffect, useMemo, useState } from 'react'
import { getDb } from '../../lib/db'
import type { QueuedOp } from '../../lib/queue-types'
import { describeError } from '../katalog/catalogStore'
import { getListRunStartedAt } from './listSync'
import { isListOp } from './listOverlay'
import type { ListItemRow } from './types'
import type { RefreshMark } from './overlaySettle'

const DONE_LOOKBACK_MS = 7 * 24 * 60 * 60 * 1000

// Operasi daftar milik pengguna ini: yang belum tersimpan di server, ditambah yang baru dijawab server.
export function listOpsQuery(userId: string, workspaceId: string, now: number) {
  return liveQuery(async (): Promise<QueuedOp[]> => {
    const db = getDb()
    const mine = (o: QueuedOp) => o.user_id === userId && o.workspace_id === workspaceId && isListOp(o)
    const open = await db.ops.where('status').anyOf(['pending', 'syncing', 'failed']).filter(mine).toArray()
    const done = await db.ops
      .where('created_at')
      .above(now - DONE_LOOKBACK_MS)
      .filter((o) => o.status === 'done' && mine(o))
      .toArray()
    return [...open, ...done]
  })
}

// ops bernilai null selama pembacaan pertama dari Dexie belum selesai.
export function useListOps(userId: string | null, workspaceId: string | null) {
  const [ops, setOps] = useState<QueuedOp[] | null>(null)
  const [readError, setReadError] = useState<string | null>(null)

  useEffect(() => {
    if (!userId || !workspaceId) {
      setOps(null)
      return undefined
    }
    const sub = listOpsQuery(userId, workspaceId, Date.now()).subscribe({
      next: (value) => {
        setOps(value)
        setReadError(null)
      },
      error: (e) => setReadError(describeError(e)),
    })
    return () => sub.unsubscribe()
  }, [userId, workspaceId])

  return { ops, readError }
}

// Dibaca saat render: komponen dirender ulang oleh perubahan status penyelarasan dan baris daftar.
export function useRefreshMark(items: ListItemRow[] | null): RefreshMark {
  const [itemsChangedAt, setItemsChangedAt] = useState<number | null>(null)
  useEffect(() => {
    if (items !== null) setItemsChangedAt(Date.now())
  }, [items])
  const startedAt = getListRunStartedAt()
  return useMemo(() => ({ startedAt, itemsChangedAt }), [startedAt, itemsChangedAt])
}
KPS_EOF

put src/features/sync/SyncRuntimeBridge.tsx <<'KPS_EOF'
import { useEffect } from 'react'
import { useAuth } from '../../auth/AuthProvider'
import { sbClient } from '../belanja/rpcDeps'
import { getSyncEngine, startSyncRuntime } from './syncRuntime'

// Memasang pemicu sinkronisasi (SYNC-002) selama ada pengguna yang siap. Efek dijalankan ulang setiap
// kali pengguna berganti atau kembali ready, sehingga antrean dilanjutkan setelah login ulang (SYNC-017).
export function SyncRuntimeBridge() {
  const { state } = useAuth()
  const userId = state.status === 'ready' ? state.user.id : null

  useEffect(() => (userId === null ? undefined : startSyncRuntime()), [userId])

  // Sesi login pulih tanpa pergantian pengguna: kirim ulang antrean yang tertahan.
  useEffect(() => {
    if (userId === null || !sbClient) return undefined
    const { data } = sbClient.auth.onAuthStateChange((event) => {
      if (event !== 'SIGNED_IN') return
      // Jangan memanggil Supabase langsung di dalam callback ini.
      window.setTimeout(() => getSyncEngine().requestDrain(), 0)
    })
    return () => data.subscription.unsubscribe()
  }, [userId])

  return null
}
KPS_EOF

put src/features/sync/syncDispose.test.ts <<'KPS_EOF'
import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('../belanja/rpcDeps', () => ({ sbClient: null, refreshSupabaseSession: async () => true }))
vi.mock('../belanja/sessionErrors', () => ({ sessionMessageForCode: (c: string | null | undefined, m?: string) => m ?? String(c) }))
vi.mock('../belanja/sessionSync', () => ({ requestSessionRefresh: () => undefined }))
vi.mock('../daftar/listSync', () => ({ requestListRefresh: () => undefined }))
vi.mock('../katalog/catalogStore', () => ({ isOnline: () => true }))

import { closeDb, getDb } from '../../lib/db'
import { clearLocalData } from '../../lib/local-data'
import { createMemoryLock } from './drainLock'
import type { SendOutcome } from './outcome'
import { createSyncEngine } from './syncEngine'
import { disposeSyncEngine, getSyncEngine } from './syncRuntime'
import { createClock, deferred, fakeTimers, makeOp, waitFor } from './syncTestkit'

const db = getDb()
const OK: SendOutcome = { type: 'success', replayed: false }
const NET: SendOutcome = { type: 'retryable', code: 'NETWORK', message: 'putus', network: true }

function mk(send: () => Promise<SendOutcome>) {
  const clock = createClock()
  const timers = fakeTimers()
  const sendFn = vi.fn(send)
  const engine = createSyncEngine({
    db,
    now: clock.now,
    isOnline: () => true,
    getUserId: async () => 'u1',
    send: sendFn,
    lock: createMemoryLock(),
    timers,
  })
  return { engine, timers, sendFn }
}

beforeEach(async () => {
  // Uji runtime menutup lalu membuat ulang Dexie, jadi selalu ambil instance yang berlaku.
  await getDb().ops.clear()
})

describe('engine.dispose', () => {
  it('membersihkan timer jadwal ulang dan menolak drain berikutnya', async () => {
    const { engine, timers, sendFn } = mk(async () => NET)
    await db.ops.add(makeOp({ op_id: 'a' }))
    engine.requestDrain()
    await engine.whenIdle()
    const t = timers.last()!
    expect(t.cleared).toBe(false)
    await engine.dispose()
    expect(t.cleared).toBe(true)

    const calls = sendFn.mock.calls.length
    engine.requestDrain()
    engine.handleOnline()
    engine.handleVisibility('visible')
    await engine.whenIdle()
    expect(sendFn).toHaveBeenCalledTimes(calls)
  })

  it('menunggu drain yang sedang berjalan sebelum selesai', async () => {
    const gate = deferred()
    const { engine, sendFn } = mk(async () => {
      await gate.promise
      return OK
    })
    await db.ops.add(makeOp({ op_id: 'a' }))
    engine.requestDrain()
    await waitFor(() => sendFn.mock.calls.length === 1)
    let disposed = false
    const p = engine.dispose().then(() => {
      disposed = true
    })
    await new Promise((r) => setTimeout(r, 20))
    expect(disposed).toBe(false)
    gate.resolve()
    await p
    expect(disposed).toBe(true)
  })

  it('jadwal ulang baru tidak dibuat setelah dispose', async () => {
    const gate = deferred()
    const { engine, timers } = mk(async () => {
      await gate.promise
      return NET
    })
    await db.ops.add(makeOp({ op_id: 'a' }))
    engine.requestDrain()
    await waitFor(async () => (await db.ops.get('a'))?.status === 'syncing')
    const p = engine.dispose()
    gate.resolve()
    await p
    expect(timers.scheduled.filter((s) => !s.cleared)).toHaveLength(0)
  })
})

describe('runtime: engine mengikuti Dexie', () => {
  it('memakai engine yang sama selama Dexie sama, membuat ulang setelah Dexie dibuat ulang', async () => {
    const a = getSyncEngine()
    expect(getSyncEngine()).toBe(a)
    closeDb()
    const b = getSyncEngine()
    expect(b).not.toBe(a)
    const calls = vi.fn()
    a.subscribe(calls)
    a.requestDrain() // engine lama sudah dibuang: tidak ada drain
    await a.whenIdle()
    expect(a.getSnapshot().draining).toBe(false)
    await disposeSyncEngine()
  })

  it('clearLocalData menghentikan engine sebelum Dexie dihapus', async () => {
    const e = getSyncEngine()
    await clearLocalData()
    const next = getSyncEngine()
    expect(next).not.toBe(e)
    e.requestDrain()
    await e.whenIdle()
    expect(e.getSnapshot().lastDrainAt).toBeNull()
    await disposeSyncEngine()
  })
})
KPS_EOF

put src/lib/shutdown-hooks.test.ts <<'KPS_EOF'
import 'fake-indexeddb/auto';
import { describe, expect, it, vi } from 'vitest';
import { getDb } from './db';
import { clearLocalData } from './local-data';
import { registerBeforeClear, runBeforeClear } from './shutdown-hooks';

describe('shutdown-hooks', () => {
  it('menjalankan pengait berurutan dan dapat dilepas', async () => {
    const order: string[] = [];
    const off = registerBeforeClear(() => {
      order.push('a');
    });
    const off2 = registerBeforeClear(async () => {
      order.push('b');
    });
    await runBeforeClear();
    expect(order).toEqual(['a', 'b']);
    off();
    off2();
    await runBeforeClear();
    expect(order).toEqual(['a', 'b']);
  });

  it('pengait yang gagal tidak menghentikan yang lain', async () => {
    const ran = vi.fn();
    const off1 = registerBeforeClear(() => {
      throw new Error('gagal');
    });
    const off2 = registerBeforeClear(ran);
    await runBeforeClear();
    expect(ran).toHaveBeenCalledTimes(1);
    off1();
    off2();
  });

  it('pengait yang menggantung dilewati setelah batas waktu', async () => {
    const off = registerBeforeClear(() => new Promise<void>(() => undefined));
    const started = Date.now();
    await runBeforeClear(30);
    expect(Date.now() - started).toBeLessThan(1000);
    off();
  });

  it('clearLocalData menjalankan pengait sebelum Dexie ditutup', async () => {
    const db = getDb();
    await db.open();
    let openAtHook: boolean | null = null;
    const off = registerBeforeClear(() => {
      openAtHook = getDb().isOpen();
    });
    await clearLocalData();
    off();
    expect(openAtHook).toBe(true);
  });
});
KPS_EOF

put src/lib/shutdown-hooks.ts <<'KPS_EOF'
// Pekerjaan yang harus selesai sebelum data lokal dihapus (keluar akun). Contoh: menghentikan mesin
// antrean agar tidak memegang Dexie yang akan ditutup dan dihapus.
type Hook = () => Promise<void> | void;

const hooks = new Set<Hook>();

export function registerBeforeClear(hook: Hook): () => void {
  hooks.add(hook);
  return () => {
    hooks.delete(hook);
  };
}

// Setiap pengait diberi batas waktu dan galatnya diabaikan: penghapusan data lokal tetap berjalan.
export async function runBeforeClear(timeoutMs = 3000): Promise<void> {
  for (const hook of Array.from(hooks)) {
    let timer: ReturnType<typeof setTimeout> | undefined;
    const timeout = new Promise<void>((resolve) => {
      timer = setTimeout(resolve, timeoutMs);
    });
    try {
      await Promise.race([Promise.resolve().then(hook), timeout]);
    } catch {
      // pengait gagal: lanjut
    } finally {
      clearTimeout(timer);
    }
  }
}
KPS_EOF

cat > "$STAGE/apply.py" <<'KPS_PY'
import hashlib, os, re, sys

mode, stage = sys.argv[1], sys.argv[2]
if mode not in ('check', 'apply'):
    sys.exit('mode harus check atau apply')

def norm(t):
    return t.replace('\r\n', '\n').rstrip()

def sha(t):
    return hashlib.sha256(norm(t).encode('utf-8')).hexdigest()

def read(p):
    with open(p, encoding='utf-8', newline='') as f:
        return f.read()

def die(msg):
    sys.exit('BERHENTI: ' + msg)

NEW = ['src/features/daftar/OpStatusLine.tsx',
 'src/features/daftar/listEnqueue.test.ts',
 'src/features/daftar/listEnqueue.ts',
 'src/features/daftar/listIntents.test.ts',
 'src/features/daftar/listIntents.ts',
 'src/features/daftar/listOverlay.test.ts',
 'src/features/daftar/listOverlay.ts',
 'src/features/daftar/overlaySettle.test.ts',
 'src/features/daftar/overlaySettle.ts',
 'src/features/daftar/useListOps.test.ts',
 'src/features/daftar/useListOps.ts',
 'src/features/sync/SyncRuntimeBridge.tsx',
 'src/features/sync/syncDispose.test.ts',
 'src/lib/shutdown-hooks.test.ts',
 'src/lib/shutdown-hooks.ts']
FULL = {'src/features/daftar/AddCatalogForm.tsx': '99f19f2263c928d8272a0b61aa6c84ef7717f34b8b62a4b423b46740b6c73e53',
 'src/features/daftar/AddManualForm.tsx': 'd4b1fe4d6352189d86ca836a5283d923af6faa35b1044d9b555eef5e2cc1d77c',
 'src/features/daftar/EditableItemCard.tsx': '3e371db9bf07d168f6485b2e246de9b476cc6fc3b7b4d5614abc2c91ae62bc38',
 'src/features/daftar/submitListOp.ts': '3db15890c8a87b5abe8f67c1f9be954513432ff3206f3ae6c3b57cdecbf3770d',
 'src/features/daftar/useListOp.ts': '7ad597e1eb073ed82ae2d1f3ee18b5f93fa63fe230b9f22c2bb9d0f07a612c00'}
REPLACE = [('src/features/sync/syncEngine.ts',
  '  handleVisibility(state: string): void\n}',
  '  handleVisibility(state: string): void\n  // Menghentikan engine sebelum Dexie ditutup: timer dibersihkan, drain yang berjalan ditunggu.\n  dispose(): Promise<void>\n}'),
 ('src/features/sync/syncEngine.ts', '  let wakeHandle: unknown = null\n', '  let wakeHandle: unknown = null\n  let disposed = false\n'),
 ('src/features/sync/syncEngine.ts', '    if (at === null) return\n', '    if (at === null || disposed) return\n'),
 ('src/features/sync/syncEngine.ts', '  function requestDrain(): void {\n    void runDrain()\n  }', '  function requestDrain(): void {\n    if (disposed) return\n    void runDrain()\n  }'),
 ('src/features/sync/syncEngine.ts',
  '    start: requestDrain,\n',
  '    async dispose() {\n      disposed = true\n      if (wakeHandle !== null) deps.timers.clear(wakeHandle)\n      wakeHandle = null\n      await idle\n    },\n\n    start: requestDrain,\n'),
 ('src/features/sync/syncRuntime.ts', "import { getDb } from '../../lib/db'\n", "import { getDb, type KpsDb } from '../../lib/db'\nimport { registerBeforeClear } from '../../lib/shutdown-hooks'\n"),
 ('src/features/sync/syncRuntime.ts',
  'let engine: SyncEngine | null = null\n\nexport function getSyncEngine(): SyncEngine {\n  if (engine) return engine\n',
  'let engine: SyncEngine | null = null\n'
  'let engineDb: KpsDb | null = null\n'
  '\n'
  '// Engine memegang instance Dexie dari saat dibuat. Bila Dexie ditutup lalu dibuat ulang (keluar, masuk lagi),\n'
  '// engine lama dibuang dan yang baru dibuat di atas instance baru.\n'
  'export function getSyncEngine(): SyncEngine {\n'
  '  if (engine && engineDb === getDb()) return engine\n'
  '  if (engine) void engine.dispose()\n'),
 ('src/features/sync/syncRuntime.ts', '  engine = createSyncEngine({\n    db: getDb(),\n', '  engineDb = getDb()\n  engine = createSyncEngine({\n    db: engineDb,\n'),
 ('src/lib/local-data.ts', "import { closeDb } from './db';\n", "import { closeDb } from './db';\nimport { runBeforeClear } from './shutdown-hooks';\n"),
 ('src/lib/local-data.ts', 'export function clearLocalData(): Promise<void> {\n  try {', 'export async function clearLocalData(): Promise<void> {\n  await runBeforeClear();\n  try {'),
 ('src/App.tsx',
  "import { AuthProvider, useAuth } from './auth/AuthProvider';\n",
  "import { AuthProvider, useAuth } from './auth/AuthProvider';\nimport { SyncRuntimeBridge } from './features/sync/SyncRuntimeBridge';\n"),
 ('src/App.tsx', '      <AuthProvider>\n        <Gate />\n', '      <AuthProvider>\n        <SyncRuntimeBridge />\n        <Gate />\n'),
 ('src/features/daftar/listSync.ts', 'let running = false\nlet rerun = false\n', 'let running = false\nlet rerun = false\nlet runStartedAt: number | null = null\n'),
 ('src/features/daftar/listSync.ts',
  "  running = true\n  setState({ status: 'syncing', error: null })",
  "  running = true\n  runStartedAt = Date.now()\n  setState({ status: 'syncing', error: null })"),
 ('src/features/daftar/listSync.ts',
  'export const getListSyncState = (): SyncState => state\n',
  'export const getListSyncState = (): SyncState => state\n'
  '\n'
  '// Awal penyelarasan terakhir yang dimulai; dipakai tampilan Daftar untuk menyusun perubahan yang menunggu.\n'
  'export const getListRunStartedAt = (): number | null => runStartedAt\n'),
 ('src/features/daftar/useList.ts',
  "import { buildListView, type ListView } from './listView'\n",
  "import { useAuth } from '../../auth/AuthProvider'\n"
  "import { buildOverlayView, type OverlayView } from './listOverlay'\n"
  "import { filterUnsettledDone, PAGE_SESSION_START } from './overlaySettle'\n"
  "import { useListOps, useRefreshMark } from './useListOps'\n"),
 ('src/features/daftar/useList.ts',
  '  const view: ListView | null = useMemo(\n    () => (list.items && catalog.data ? buildListView(list.items, catalog.data) : null),\n    [list.items, catalog.data],\n  )\n',
  '  const { state } = useAuth()\n'
  "  const userId = state.status === 'ready' ? state.user.id : null\n"
  '  const opsState = useListOps(userId, workspaceId)\n'
  '  const mark = useRefreshMark(list.items)\n'
  '  // Baris server + operasi antrean milik pengguna ini; tidak menulis ke listItems.\n'
  '  const view: OverlayView | null = useMemo(\n'
  '    () =>\n'
  '      list.items && catalog.data && opsState.ops\n'
  '        ? buildOverlayView(list.items, catalog.data, filterUnsettledDone(opsState.ops, mark, PAGE_SESSION_START))\n'
  '        : null,\n'
  '    [list.items, catalog.data, opsState.ops, mark],\n'
  '  )\n'),
 ('src/features/daftar/useList.ts', '  const readError = list.readError ?? catalog.readError\n', '  const readError = list.readError ?? catalog.readError ?? opsState.readError\n'),
 ('src/features/daftar/DaftarView.tsx',
  "import { ListSummaryCard } from './ListSummaryCard'\n",
  "import { ListSummaryCard } from './ListSummaryCard'\nimport { UnattachedNotice } from './OpStatusLine'\n"),
 ('src/features/daftar/DaftarView.tsx',
  '              Anda sedang offline. Daftar di bawah adalah data terakhir yang tersimpan di perangkat dan mungkin\n'
  '              belum terbaru. Foto, penambahan, dan perubahan barang memerlukan koneksi internet.\n',
  '              Anda sedang offline. Daftar di bawah adalah data terakhir dari server yang ada di perangkat, ditambah\n'
  '              perubahan Anda yang menunggu dikirim. Daftar di server bisa berbeda. Foto memerlukan koneksi internet.\n'),
 ('src/features/daftar/DaftarView.tsx',
  '          {view.rows.length === 0 ? (\n',
  '          {view.unattached.length > 0 ? <UnattachedNotice items={view.unattached} /> : null}\n          {view.rows.length === 0 ? (\n'),
 ('src/features/daftar/DaftarView.tsx', '<ListSummaryCard summary={view.summary} />', '<ListSummaryCard summary={view.summary} pendingCount={view.pendingCount} />'),
 ('src/features/daftar/AddArea.tsx', "onClick={() => setMode('catalog')} disabled={!online}>", "onClick={() => setMode('catalog')}>"),
 ('src/features/daftar/AddArea.tsx', "onClick={() => setMode('manual')} disabled={!online}>", "onClick={() => setMode('manual')}>"),
 ('src/features/daftar/AddArea.tsx',
  'Anda sedang offline. Menambah, mengubah, dan menghapus barang memerlukan koneksi internet.',
  'Anda sedang offline. Perubahan akan masuk antrean dan dikirim saat koneksi tersedia.'),
 ('src/features/daftar/ListSummaryCard.tsx',
  "import { unpricedLabel, type ListSummary } from './listView'\n",
  "import { pendingNote } from './listOverlay'\nimport { unpricedLabel, type ListSummary } from './listView'\n"),
 ('src/features/daftar/ListSummaryCard.tsx',
  'export function ListSummaryCard({ summary }: { summary: ListSummary }) {\n',
  'export function ListSummaryCard({ summary, pendingCount = 0 }: { summary: ListSummary; pendingCount?: number }) {\n  const pending = pendingNote(pendingCount)\n'),
 ('src/features/daftar/ListSummaryCard.tsx',
  '      <p className="text-sm">{summary.itemCount} barang</p>\n',
  '      <p className="text-sm">{summary.itemCount} barang</p>\n'
  '      {pending ? (\n'
  '        <p role="status" className="text-sm font-semibold">\n'
  '          {pending}.\n'
  '        </p>\n'
  '      ) : null}\n')]
APPEND = [('src/features/sync/syncRuntime.ts',
  'export async function disposeSyncEngine',
  '\n'
  '// Menghentikan engine sebelum Dexie dihapus: timer dibersihkan dan drain yang berjalan ditunggu (dengan batas waktu).\n'
  'export async function disposeSyncEngine(timeoutMs = 3000): Promise<void> {\n'
  '  const e = engine\n'
  '  engine = null\n'
  '  engineDb = null\n'
  '  if (!e) return\n'
  '  await Promise.race([e.dispose(), new Promise<void>((resolve) => setTimeout(resolve, timeoutMs))])\n'
  '}\n'
  '\n'
  'registerBeforeClear(() => disposeSyncEngine())\n')]
ALLOWED_IMPORTERS = ['src/features/daftar/AddCatalogForm.tsx',
 'src/features/daftar/AddManualForm.tsx',
 'src/features/daftar/EditableItemCard.tsx',
 'src/features/daftar/useListOp.ts',
 'src/features/daftar/submitListOp.ts']
ASIDE_MODULES = 'submitListOp|useListOp|AddCatalogForm|AddManualForm|EditableItemCard'

# ---- pemeriksaan ----
for p in NEW:
    if os.path.exists(p):
        die('sudah ada, tidak ditimpa: ' + p)
    if not os.path.isfile(os.path.join(stage, p)):
        die('isi berkas baru tidak ditemukan di staging: ' + p)

for p, h in FULL.items():
    if not os.path.isfile(p):
        die('berkas tidak ada: ' + p)
    if sha(read(p)) != h:
        die(p + ' sudah berbeda dari versi lampiran konteks; tidak diganti. Kirim konteks terbaru.')
    if not os.path.isfile(os.path.join(stage, p)):
        die('isi pengganti tidak ditemukan di staging: ' + p)

texts = {}
def load(p):
    if p not in texts:
        if not os.path.isfile(p):
            die('berkas tidak ada: ' + p)
        t = read(p)
        if '\r' in t:
            die(p + ' memakai CRLF; patch dihentikan agar tidak merusak baris')
        texts[p] = t
    return texts[p]

for p, old, new in REPLACE:
    t = load(p)
    n = t.count(old)
    if n != 1:
        die('pola di %s harus cocok tepat 1x, ditemukan %d:\n%s' % (p, n, old))
    texts[p] = t.replace(old, new, 1)
for p, marker, text in APPEND:
    t = load(p)
    if marker in t:
        die('%s sudah memuat %s' % (p, marker))
    if not t.endswith('\n'):
        t += '\n'
    texts[p] = t + text

# berkas lain yang masih memakai API yang diganti
unexpected = []
informational = []
for root, _dirs, files in os.walk('src'):
    for f in files:
        if not f.endswith(('.ts', '.tsx')):
            continue
        p = os.path.join(root, f).replace(os.sep, '/')
        t = read(p)
        is_test = '.test.' in f
        if not is_test and p not in ALLOWED_IMPORTERS and re.search(r"(useListOp|submitListOp)['\"]|\bOpOk\b", t):
            unexpected.append(p)
        if not is_test and 'attemptRunner' in t and not p.endswith('attemptRunner.ts'):
            informational.append(p)
if unexpected:
    die('berkas lain memakai API daftar yang diganti (useListOp, submitListOp, OpOk): ' + ', '.join(unexpected))

aside = []
pat = re.compile(r"['\"](?:\./|\.\./daftar/)(?:%s)['\"]" % ASIDE_MODULES)
for root, _dirs, files in os.walk('src'):
    for f in files:
        if '.test.' not in f or not f.endswith(('.ts', '.tsx')):
            continue
        p = os.path.join(root, f).replace(os.sep, '/')
        if p in NEW:
            continue
        if pat.search(read(p)):
            if os.path.exists(p + '.t6b-lama'):
                die('sudah ada: ' + p + '.t6b-lama')
            aside.append(p)

if mode == 'check':
    print('Pola patch cocok: %d ganti-utuh, %d ganti-sebagian, %d tambah-akhir, %d berkas baru.' % (len(FULL), len(REPLACE), len(APPEND), len(NEW)))
    print('Uji lama yang disisihkan (perilakunya berubah): ' + (', '.join(aside) if aside else 'tidak ada'))
    print('Pengguna attemptRunner selain daftar: ' + (', '.join(informational) if informational else 'tidak ada'))
    sys.exit(0)

# ---- terapkan ----
def write(p, t):
    d = os.path.dirname(p)
    if d:
        os.makedirs(d, exist_ok=True)
    with open(p + '.tmp', 'w', encoding='utf-8', newline='') as f:
        f.write(t)
    os.replace(p + '.tmp', p)

for p in aside:
    os.rename(p, p + '.t6b-lama')
    print('disisihkan: %s -> %s.t6b-lama' % (p, p))
for p in NEW:
    write(p, read(os.path.join(stage, p)))
    print('dibuat: ' + p)
for p in FULL:
    write(p, read(os.path.join(stage, p)))
    print('diganti: ' + p)
for p, t in texts.items():
    write(p, t)
    print('dipatch: ' + p)
KPS_PY

# ---------- PERIKSA POLA PATCH (belum menulis apa pun) ----------
python3 "$STAGE/apply.py" check "$STAGE"
echo "Preflight lolos."

# ---------- TERAPKAN ----------
python3 "$STAGE/apply.py" apply "$STAGE"

# ---------- VERIFIKASI ----------
echo "--- tsc ---"
npx tsc --noEmit -p .
echo "--- vitest ---"
npx vitest run
echo "SELESAI: Tahap 6B. Tempel keluaran skrip, tsc, dan vitest ke chat."

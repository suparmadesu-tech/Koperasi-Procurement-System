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

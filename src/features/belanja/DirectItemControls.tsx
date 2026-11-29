import { useRef, useState, useSyncExternalStore, type ChangeEvent } from 'react'
import ConfirmDialog from '../../components/ConfirmDialog'
import { btnPrimary, btnSecondary } from '../../components/ui'
import { usePendingPhoto } from '../daftar/pendingPhotos'
import { TextField } from '../daftar/TextField'
import { deleteDialogMessage, deleteOkText, neededOkText, neededPrefill, planNeededQuantity } from './directForms'
import { deleteItemPayload, setQuantityNeededPayload } from './sessionPayloads'
import type { SessionItemView } from './sessionView'
import type { Checklist } from './useChecklist'
import type { DirectItems } from './useDirectItems'

// Hanya dirender untuk barang yang ditambahkan langsung ke sesi (FR-048). Galat operasi tampil di kartu induk.
export function DirectItemControls({
  item,
  checklist,
  direct,
  online,
}: {
  item: SessionItemView
  checklist: Checklist
  direct: DirectItems
  online: boolean
}) {
  const { items: itemOps, bulk } = checklist
  const op = useSyncExternalStore(
    itemOps.subscribe,
    () => itemOps.getItem(item.id),
    () => itemOps.getItem(item.id),
  )
  const photo = useSyncExternalStore(
    direct.subscribe,
    () => direct.getPhoto(item.id),
    () => direct.getPhoto(item.id),
  )
  const bulkState = useSyncExternalStore(bulk.subscribe, bulk.getState, bulk.getState)
  const pending = usePendingPhoto(item.id)
  const fileRef = useRef<HTMLInputElement>(null)
  const [editing, setEditing] = useState(false)
  const [text, setText] = useState('')
  const [error, setError] = useState<string | undefined>(undefined)
  const [confirmDelete, setConfirmDelete] = useState(false)

  const uploading = photo.phase === 'uploading'
  const sending = op.phase === 'sending'
  const awaitingRetry = op.phase === 'failed' && op.failure !== null && op.failure.retryable
  const bulkHolds = bulkState.phase === 'confirm' || bulkState.phase === 'running' || bulkState.phase === 'halted'
  const blocked = sending || uploading || awaitingRetry || bulkHolds || !online
  const locked = sending || awaitingRetry
  const canAttachPhoto = item.manual && item.photoPath === null

  function openNeeded() {
    setText(neededPrefill(item))
    setError(undefined)
    setEditing(true)
  }

  async function saveNeeded() {
    const plan = planNeededQuantity(item, text)
    if (plan.kind === 'invalid') {
      setError(plan.message)
      return
    }
    setError(undefined)
    if (plan.kind === 'noop') {
      setEditing(false)
      return
    }
    const out = await itemOps.run(
      item.id,
      'session_set_quantity_needed',
      setQuantityNeededPayload(item.id, plan.value),
      neededOkText(item.name, plan.value, item.unitName),
    )
    if (out.status === 'ok') setEditing(false)
  }

  function remove() {
    setConfirmDelete(false)
    void itemOps.run(item.id, 'session_delete_item', deleteItemPayload(item.id), deleteOkText(item.name))
  }

  async function onPick(e: ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0] ?? null
    e.target.value = ''
    if (!file) return
    await direct.attach(item.id, item.name, { kind: 'file', file })
  }

  async function attachStored() {
    if (!pending) return
    await direct.attach(item.id, item.name, { kind: 'stored', photo: pending })
  }

  return (
    <div className="space-y-2 border-t border-black/10 pt-2">
      {editing ? (
        <form
          noValidate
          onSubmit={(e) => {
            e.preventDefault()
            void saveNeeded()
          }}
          className="space-y-2"
        >
          <TextField
            id={`jumlah-kebutuhan-${item.id}`}
            label="Jumlah kebutuhan"
            value={text}
            onChange={setText}
            error={error}
            inputMode={item.allowFraction ? 'decimal' : 'numeric'}
            hint={
              item.allowFraction
                ? 'Harus lebih dari 0, boleh berpecahan, maksimal 3 angka di belakang koma.'
                : 'Harus lebih dari 0. Satuan ini hanya menerima bilangan bulat.'
            }
            readOnly={locked}
          />
          <p className="text-xs text-ink/75">Jumlah aktual tidak ikut berubah dan selisihnya tidak diperiksa.</p>
          <div className="flex flex-wrap gap-2">
            <button type="submit" className={btnPrimary} disabled={blocked}>
              {sending ? 'Menyimpan...' : 'Simpan'}
            </button>
            <button type="button" className={btnSecondary} onClick={() => setEditing(false)} disabled={locked}>
              Batal
            </button>
          </div>
        </form>
      ) : (
        <div className="flex flex-wrap gap-2">
          <button type="button" className={btnSecondary} onClick={openNeeded} disabled={blocked}>
            Ubah jumlah kebutuhan
          </button>
          <button type="button" className={btnSecondary} onClick={() => setConfirmDelete(true)} disabled={blocked}>
            Hapus dari sesi
          </button>
        </div>
      )}

      {canAttachPhoto ? (
        <div className="space-y-2">
          <p className="text-xs text-ink/75">Foto belum terpasang pada barang ini. Foto hanya dapat dipasang satu kali.</p>
          {uploading ? (
            <p role="status" className="text-sm">
              Mengunggah foto...
            </p>
          ) : null}
          <div className="flex flex-wrap gap-2">
            {pending ? (
              <button type="button" className={btnSecondary} onClick={() => void attachStored()} disabled={blocked}>
                Pasang foto tersimpan
              </button>
            ) : null}
            <button type="button" className={btnSecondary} onClick={() => fileRef.current?.click()} disabled={blocked}>
              {pending ? 'Pilih foto lain' : 'Tambah foto'}
            </button>
          </div>
          {photo.phase === 'failed' && photo.message ? (
            <div role="alert" className="space-y-2 rounded-md bg-white p-3 text-sm text-red-900 ring-1 ring-red-800/60">
              <p className="break-words">{photo.message}</p>
              <p>Foto belum terpasang. Anda dapat mencoba lagi.</p>
              <button type="button" className={btnSecondary} onClick={() => direct.dismissPhoto(item.id)}>
                Tutup
              </button>
            </div>
          ) : null}
        </div>
      ) : null}

      <input ref={fileRef} type="file" accept="image/*" className="hidden" onChange={(e) => void onPick(e)} />
      <ConfirmDialog
        open={confirmDelete}
        title="Hapus dari sesi?"
        message={deleteDialogMessage(item.name)}
        confirmLabel="Hapus dari sesi"
        cancelLabel="Batal"
        onConfirm={remove}
        onCancel={() => setConfirmDelete(false)}
      />
    </div>
  )
}

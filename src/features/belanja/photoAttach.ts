import type { PendingPhoto } from '../daftar/pendingPhotos'
import { preparePhoto, uploadPrepared, type PhotoFlowDeps } from '../daftar/photoFlow'
import type { ItemOps, RunOutcome } from './itemOps'
import { setSessionPhotoPayload } from './sessionPayloads'

// Sumber foto: berkas yang baru dipilih, atau hasil kompres tersimpan di memori (setelah unggah gagal di 3C).
export type PhotoSource = { kind: 'file'; file: File } | { kind: 'stored'; photo: PendingPhoto }

export type PhotoAttachPhase = 'idle' | 'uploading' | 'failed'
export interface PhotoAttachState {
  phase: PhotoAttachPhase
  message: string | null
}
export type AttachOutcome = 'ok' | 'failed' | 'ignored'

export interface PhotoAttachConfig {
  workspaceId: string
  // Slot per barang yang sama dengan checklist, jadi kunci dan kirim ulang dipakai bersama.
  ops: Pick<ItemOps, 'run' | 'retry' | 'dismiss' | 'getItem'>
  photo: PhotoFlowDeps
  pending: { set: (itemId: string, photo: PendingPhoto) => void; clear: (itemId: string) => void }
  isOnline: () => boolean
}

const IDLE: PhotoAttachState = { phase: 'idle', message: null }
const UPLOADING: PhotoAttachState = { phase: 'uploading', message: null }
const OFFLINE_MESSAGE = 'Anda sedang offline. Memasang foto memerlukan koneksi internet.'
const UNEXPECTED_MESSAGE = 'Terjadi galat tak terduga saat memproses foto. Coba lagi.'

export const photoOkText = (name: string): string => `Foto ${name} terpasang (dikonfirmasi server).`

const failed = (message: string): PhotoAttachState => ({ phase: 'failed', message })

// Foto susulan barang manual langsung ke sesi (T-F, SYNC-019): unggah ke path baru lebih dulu (FR-013),
// baru kirim session_set_photo. Foto yang gagal diunggah tidak pernah dikirim atau dianggap terpasang.
// Hasil kompres di memori dihapus hanya setelah server mengonfirmasi, atau setelah foto ternyata sudah terpasang.
export function createPhotoAttach(cfg: PhotoAttachConfig) {
  const slots = new Map<string, PhotoAttachState>()
  // Barang yang sedang menahan percobaan session_set_photo; dipakai membersihkan memori saat retry berhasil.
  const settingPhoto = new Set<string>()
  const listeners = new Set<() => void>()

  const emit = () => listeners.forEach((l) => l())
  const setSlot = (id: string, next: PhotoAttachState) => {
    slots.set(id, next)
    emit()
  }

  function finishSet(id: string, out: RunOutcome): AttachOutcome {
    if (out.status === 'ok') {
      settingPhoto.delete(id)
      cfg.pending.clear(id)
      return 'ok'
    }
    if (out.status === 'failed') {
      if (!out.failure.retryable) {
        settingPhoto.delete(id)
        // Foto sudah terpasang sebelumnya: hasil kompres tidak berguna lagi.
        if (out.failure.code === 'KPS_SNAPSHOT_IMMUTABLE') cfg.pending.clear(id)
      }
      return 'failed'
    }
    settingPhoto.delete(id)
    return 'ignored'
  }

  // Fase 'uploading' dipasang sebelum await pertama, jadi pemasangan ganda berikutnya langsung diabaikan.
  async function attach(id: string, name: string, source: PhotoSource): Promise<AttachOutcome> {
    const op = cfg.ops.getItem(id)
    const holdsAttempt = op.phase === 'failed' && op.failure !== null && op.failure.retryable
    if (getPhoto(id).phase === 'uploading' || op.phase === 'sending' || holdsAttempt) return 'ignored'
    if (!cfg.isOnline()) {
      setSlot(id, failed(OFFLINE_MESSAGE))
      return 'failed'
    }
    setSlot(id, UPLOADING)
    try {
      const prep =
        source.kind === 'file'
          ? await preparePhoto(cfg.photo, cfg.workspaceId, source.file)
          : await uploadPrepared(cfg.photo, cfg.workspaceId, source.photo.blob, source.photo.mime)
      if (prep.kind === 'invalid') {
        setSlot(id, failed(prep.message))
        return 'failed'
      }
      if (prep.kind === 'upload_failed') {
        // Simpan agar dapat dicoba lagi tanpa memilih ulang; foto tetap "belum terpasang".
        cfg.pending.set(id, { blob: prep.blob, mime: prep.mime })
        setSlot(id, failed(prep.message))
        return 'failed'
      }
      if (prep.kind === 'none') {
        setSlot(id, IDLE)
        return 'ignored'
      }
      // Unggah berhasil: simpan sampai server mengonfirmasi, supaya penolakan (misalnya berkas belum ada) dapat diulang.
      cfg.pending.set(id, { blob: prep.blob, mime: prep.mime })
      settingPhoto.add(id)
      const running = cfg.ops.run(id, 'session_set_photo', setSessionPhotoPayload(id, prep.path), photoOkText(name))
      setSlot(id, IDLE)
      return finishSet(id, await running)
    } catch {
      setSlot(id, failed(UNEXPECTED_MESSAGE))
      return 'failed'
    }
  }

  // Kirim ulang percobaan yang menunggu (op_id sama, path foto yang sama, tanpa unggah ulang).
  async function retry(id: string): Promise<RunOutcome> {
    const out = await cfg.ops.retry(id)
    if (settingPhoto.has(id) && out.status !== 'ignored') finishSet(id, out)
    return out
  }

  // Menutup galat atau menghentikan percobaan yang menunggu (layar disegarkan oleh itemOps).
  function dismiss(id: string): void {
    cfg.ops.dismiss(id)
    settingPhoto.delete(id)
    if (getPhoto(id).phase !== 'uploading') setSlot(id, IDLE)
  }

  function dismissPhoto(id: string): void {
    if (getPhoto(id).phase === 'failed') setSlot(id, IDLE)
  }

  function getPhoto(id: string): PhotoAttachState {
    return slots.get(id) ?? IDLE
  }

  return {
    getPhoto,
    subscribe: (listener: () => void): (() => void) => {
      listeners.add(listener)
      return () => {
        listeners.delete(listener)
      }
    },
    attach,
    retry,
    dismiss,
    dismissPhoto,
  }
}

export type PhotoAttach = ReturnType<typeof createPhotoAttach>

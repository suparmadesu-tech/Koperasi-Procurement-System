import { useMemo } from 'react'
import { clearPendingPhoto, setPendingPhoto } from '../daftar/pendingPhotos'
import { photoDeps } from '../daftar/photoDeps'
import { isOnline } from '../katalog/catalogStore'
import { createPhotoAttach } from './photoAttach'
import type { Checklist } from './useChecklist'

// Memakai slot per barang milik checklist, jadi kunci dan kirim ulang satu sumber. Alur foto Tahap 3 dipakai ulang.
export function useDirectItems(workspaceId: string, checklist: Checklist) {
  return useMemo(
    () =>
      createPhotoAttach({
        workspaceId,
        ops: checklist.items,
        photo: photoDeps,
        pending: { set: setPendingPhoto, clear: clearPendingPhoto },
        isOnline,
      }),
    [workspaceId, checklist],
  )
}

export type DirectItems = ReturnType<typeof useDirectItems>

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

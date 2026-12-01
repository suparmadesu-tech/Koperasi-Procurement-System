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

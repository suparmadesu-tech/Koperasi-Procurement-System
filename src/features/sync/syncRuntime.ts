import type { SupabaseClient } from '@supabase/supabase-js'
import { getDb } from '../../lib/db'
import { refreshSupabaseSession, sbClient } from '../belanja/rpcDeps'
import { sessionMessageForCode } from '../belanja/sessionErrors'
import { toRpcCall } from '../belanja/sessionRpc'
import { requestSessionRefresh } from '../belanja/sessionSync'
import { requestListRefresh } from '../daftar/listSync'
import { createSubmitter } from '../daftar/submitCore'
import { isOnline } from '../katalog/catalogStore'
import { createWebLock, type LockManagerLike } from './drainLock'
import { payloadForSend } from './opPayload'
import { outcomeFromResult, type SendOutcome } from './outcome'
import { refreshTargets } from './refreshTargets'
import { createSyncEngine, type SyncEngine } from './syncEngine'
import type { QueuedOp } from '../../lib/queue-types'

// Pengikat tipis ke dunia nyata. Memakai pemanggil RPC dan klasifikasi galat yang sudah ada
// (createSubmitter, toRpcCall, classifyOutcome di dalamnya); tidak ada pemanggil RPC baru.
const submit = createSubmitter({
  rpc: async (args) => {
    if (!sbClient) throw new Error('NO_CLIENT')
    const call = toRpcCall(args)
    const res = await (sbClient as SupabaseClient).rpc(call.fn, call.args)
    return { data: res.data as unknown, error: res.error as unknown, status: res.status }
  },
  refreshSession: refreshSupabaseSession,
  isOnline,
  newId: () => crypto.randomUUID(),
  messageFor: sessionMessageForCode,
  offlineMessage: 'Anda sedang offline. Perubahan akan dikirim saat koneksi tersedia.',
})

async function send(op: QueuedOp): Promise<SendOutcome> {
  if (!sbClient) return { type: 'unavailable', message: 'Supabase belum dikonfigurasi.' }
  // Pengiriman ulang memakai op_id yang sama: server menjawab replay tanpa memproses ulang (SYNC-004).
  const result = await submit(op.workspace_id, op.op_type, payloadForSend(op), { opId: op.op_id })
  return outcomeFromResult(result)
}

async function currentUserId(): Promise<string | null> {
  if (!sbClient) return null
  try {
    const { data } = await sbClient.auth.getSession()
    return data.session?.user.id ?? null
  } catch {
    return null
  }
}

let engine: SyncEngine | null = null

export function getSyncEngine(): SyncEngine {
  if (engine) return engine
  const locks = (typeof navigator !== 'undefined' ? (navigator as unknown as { locks?: LockManagerLike }).locks : undefined) ?? null
  engine = createSyncEngine({
    db: getDb(),
    now: () => Date.now(),
    isOnline,
    getUserId: currentUserId,
    send,
    lock: createWebLock(locks),
    timers: {
      set: (fn, ms) => window.setTimeout(fn, ms),
      clear: (handle) => window.clearTimeout(handle as number),
    },
    onSettled: (types) => {
      const t = refreshTargets(types)
      if (t.list) requestListRefresh()
      if (t.session) requestSessionRefresh()
    },
  })
  return engine
}

// Pemicu SYNC-002: dibuka, kembali aktif, online. Dipanggil dari 6B; belum dipasang di aplikasi.
export function startSyncRuntime(): () => void {
  const e = getSyncEngine()
  const onOnline = () => e.handleOnline()
  const onVisible = () => e.handleVisibility(document.visibilityState)
  window.addEventListener('online', onOnline)
  document.addEventListener('visibilitychange', onVisible)
  e.start()
  return () => {
    window.removeEventListener('online', onOnline)
    document.removeEventListener('visibilitychange', onVisible)
  }
}

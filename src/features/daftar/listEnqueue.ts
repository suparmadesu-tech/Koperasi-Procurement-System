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

import type { QueuedOp } from '../../lib/queue-types'
import { toRpcCall } from '../belanja/sessionRpc'

// depends_on hanya dikenal kps_apply_op (DB Bagian 3, bagian 5). RPC langsung (mulai, akhiri,
// batalkan, tambah katalog ke sesi) tidak memilikinya, jadi tidak dikirim ke sana. Klien tetap
// menahan operasi yang bergantung; server hanya lapisan kedua (SYNC-018).
export function payloadForSend(
  op: Pick<QueuedOp, 'op_id' | 'op_type' | 'payload' | 'depends_on' | 'workspace_id'>,
): Record<string, unknown> {
  if (!op.depends_on) return op.payload
  const route = toRpcCall({
    p_workspace_id: op.workspace_id,
    p_op_id: op.op_id,
    p_op_type: op.op_type,
    p_payload: op.payload,
  })
  return route.fn === 'kps_apply_op' ? { ...op.payload, depends_on: op.depends_on } : op.payload
}

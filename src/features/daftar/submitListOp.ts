import { getSyncEngine } from '../sync/syncRuntime'
import { createListSubmitter } from './listEnqueue'

export type { EnqueueResult, ListContext } from './listEnqueue'

// Titik tunggal penulisan daftar: enqueue ke antrean. Pengiriman ke server dikerjakan mesin sinkronisasi.
export const submitListOp = createListSubmitter((input) => getSyncEngine().enqueue(input))

import { liveQuery } from 'dexie'
import { getDb } from '../../lib/db'
import { UNSYNCED_STATUSES, type QueuedOp } from '../../lib/queue-types'
import { buildNameLookup, lookupIds, splitQueue, type NameLookup } from './queueView'

export interface QueueData {
  mine: QueuedOp[]
  foreignCount: number
  names: NameLookup
}

const present = <T>(v: T | undefined): v is T => v !== undefined

// Dibaca langsung dari Dexie (bukan dari snapshot mesin). Operasi akun lain dibuang di splitQueue,
// sebelum hasilnya keluar dari query ini.
export function queueQuery(userId: string) {
  return liveQuery(async (): Promise<QueueData> => {
    const db = getDb()
    const all = await db.ops.where('status').anyOf(UNSYNCED_STATUSES).toArray()
    const { mine, foreignCount } = splitQueue(all, userId)
    const { itemIds, productIds } = lookupIds(mine)
    const items = (await db.listItems.bulkGet(itemIds)).filter(present)
    const allProductIds = new Set(productIds)
    for (const i of items) if (i.product_id) allProductIds.add(i.product_id)
    const products = (await db.products.bulkGet(Array.from(allProductIds))).filter(present)
    return { mine, foreignCount, names: buildNameLookup(mine, products, items) }
  })
}

export interface QueueCounts {
  own: number
  foreign: number
}

export function queueCountsQuery(userId: string) {
  return liveQuery(async (): Promise<QueueCounts> => {
    const all = await getDb().ops.where('status').anyOf(UNSYNCED_STATUSES).toArray()
    const { mine, foreignCount } = splitQueue(all, userId)
    return { own: mine.length, foreign: foreignCount }
  })
}

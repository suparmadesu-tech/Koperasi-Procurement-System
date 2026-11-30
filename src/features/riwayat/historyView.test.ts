import { describe, expect, it } from 'vitest'
import type { SessionItemRow, SessionRow } from '../belanja/types'
import { unpricedLabel } from '../daftar/listView'
import {
  HISTORY_PAGE_SIZE,
  buildHistoryDetail,
  buildHistoryList,
  isSessionId,
  mergePages,
  splitPage,
  unpricedNote,
  visibleHistory,
} from './historyView'

const ID_A = '00000000-0000-4000-8000-00000000000a'
const ID_B = '00000000-0000-4000-8000-00000000000b'
const ID_C = '00000000-0000-4000-8000-00000000000c'

function session(p: Partial<SessionRow> = {}): SessionRow {
  return {
    id: ID_A,
    workspace_id: 'w',
    status: 'completed',
    started_by: 'u1',
    started_at: '2026-11-01T01:00:00Z',
    ended_by: 'u2',
    ended_at: '2026-11-01T03:00:00Z',
    total_estimate: '100000',
    unpriced_items_at_start: 0,
    total_actual: '80000',
    unpriced_items_purchased: 0,
    created_at: '2026-11-01T01:00:00Z',
    updated_at: '2026-11-01T03:00:00Z',
    ...p,
  }
}

function item(p: Partial<SessionItemRow> = {}): SessionItemRow {
  return {
    id: 'i1',
    session_id: ID_A,
    workspace_id: 'w',
    source_item_id: 's1',
    product_id: 'p1',
    product_name_snapshot: 'Beras',
    photo_path_snapshot: null,
    unit_snapshot: 'kg',
    unit_id_snapshot: 'u',
    allow_fraction_snapshot: true,
    note_snapshot: null,
    price_snapshot: '1000',
    price_actual: null,
    quantity_needed: '2',
    quantity_actual: '2',
    status: 'purchased',
    deleted_at: null,
    created_at: '2026-11-01T01:00:00Z',
    updated_at: '2026-11-01T02:00:00Z',
    ...p,
  }
}

describe('daftar riwayat', () => {
  it('sesi cancelled dan active tidak tampil (FR-040)', () => {
    const rows = [
      session({ id: ID_A }),
      session({ id: ID_B, status: 'cancelled', total_actual: null, unpriced_items_purchased: null }),
      session({ id: ID_C, status: 'active', ended_at: null, total_actual: null, unpriced_items_purchased: null }),
    ]
    expect(buildHistoryList(rows).map((r) => r.id)).toEqual([ID_A])
    expect(visibleHistory(rows)).toHaveLength(1)
  })

  it('urut ended_at menurun, lalu id menurun', () => {
    const rows = [
      session({ id: ID_A, ended_at: '2026-11-01T03:00:00Z' }),
      session({ id: ID_B, ended_at: '2026-11-02T03:00:00Z' }),
      session({ id: ID_C, ended_at: '2026-11-01T03:00:00Z' }),
    ]
    expect(buildHistoryList(rows).map((r) => r.id)).toEqual([ID_B, ID_C, ID_A])
  })

  it('nilai beku diambil dari server, bukan dihitung ulang klien', () => {
    const s = session({
      total_estimate: '123',
      unpriced_items_at_start: 3,
      total_actual: '999',
      unpriced_items_purchased: 1,
    })
    const row = buildHistoryList([s])[0]!
    expect(row.estimate).toEqual({ total: '123', unpricedCount: 3 })
    expect(row.actual).toEqual({ total: '999', unpricedCount: 1 })

    // Barang yang bila dihitung klien menghasilkan 10000 tidak mengubah nilai beku.
    const detail = buildHistoryDetail(s, [item({ price_actual: '5000', quantity_actual: '2' })])!
    expect(detail.items[0]!.subtotal).toBe('10000')
    expect(detail.actual.total).toBe('999')
    expect(detail.estimate.total).toBe('123')
  })

  it('dua hitungan baris tidak dicampur (FR-050)', () => {
    const row = buildHistoryList([session({ unpriced_items_at_start: 2, unpriced_items_purchased: 1 })])[0]!
    expect(row.estimate.unpricedCount).toBe(2)
    expect(row.actual.unpricedCount).toBe(1)
  })

  it('penanda belum lengkap hanya bila N > 0 (FR-046)', () => {
    expect(unpricedNote(0)).toBeNull()
    expect(unpricedNote(null)).toBeNull()
    const note = unpricedNote(2)
    expect(note).toBe(unpricedLabel(2))
    expect(note).toContain('Belum mencakup')
    expect(note).toContain('2')
  })
})

describe('halaman', () => {
  it('splitPage memakai baris ekstra hanya sebagai penanda halaman berikutnya', () => {
    const rows = Array.from({ length: HISTORY_PAGE_SIZE + 1 }, (_, i) => i)
    expect(splitPage(rows)).toEqual({ rows: rows.slice(0, HISTORY_PAGE_SIZE), hasMore: true })
    expect(splitPage(rows.slice(0, HISTORY_PAGE_SIZE)).hasMore).toBe(false)
    expect(splitPage([]).hasMore).toBe(false)
  })

  it('halaman berikutnya tidak menggandakan baris', () => {
    const first = [session({ id: ID_B, ended_at: '2026-11-02T03:00:00Z' }), session({ id: ID_A })]
    const next = [session({ id: ID_A }), session({ id: ID_C, ended_at: '2026-10-30T03:00:00Z' })]
    const merged = mergePages(first, next)
    expect(merged.map((s) => s.id)).toEqual([ID_B, ID_A, ID_C])
  })

  it('baris dengan id sama diganti yang terbaru dan cancelled tersaring', () => {
    const merged = mergePages([session({ id: ID_A, total_actual: '1' })], [
      session({ id: ID_A, total_actual: '2' }),
      session({ id: ID_B, status: 'cancelled' }),
    ])
    expect(merged).toHaveLength(1)
    expect(merged[0]!.total_actual).toBe('2')
  })
})

describe('detail sesi', () => {
  it('null untuk sesi tidak ada atau bukan completed', () => {
    expect(buildHistoryDetail(null, [])).toBeNull()
    expect(buildHistoryDetail(session({ status: 'cancelled' }), [])).toBeNull()
    expect(buildHistoryDetail(session({ status: 'active' }), [])).toBeNull()
  })

  it('barang yang dihapus pengguna tidak tampil (FR-048, BR-033)', () => {
    const items = [
      item({ id: 'live', product_name_snapshot: 'Gula' }),
      item({ id: 'gone', source_item_id: null, deleted_at: '2026-11-01T02:30:00Z' }),
    ]
    expect(buildHistoryDetail(session(), items)!.items.map((i) => i.id)).toEqual(['live'])
  })

  it('barang sesi lain tidak ikut', () => {
    const items = [item({ id: 'x', session_id: ID_B })]
    expect(buildHistoryDetail(session(), items)!.items).toHaveLength(0)
  })

  it('nama, satuan, dan harga berasal dari snapshot', () => {
    const v = buildHistoryDetail(
      session(),
      [item({ product_name_snapshot: 'Minyak', unit_snapshot: 'liter', price_snapshot: '15000' })],
    )!.items[0]!
    expect(v.name).toBe('Minyak')
    expect(v.unitName).toBe('liter')
    expect(v.startPrice).toBe('15000')
    expect(v.actualPrice).toBeNull()
  })

  it('subtotal memakai itemSubtotal, dibulatkan half away from zero (CK-06)', () => {
    const v = buildHistoryDetail(
      session(),
      [item({ price_snapshot: '3333', quantity_needed: '0.5', quantity_actual: '0.5' })],
    )!.items[0]!
    expect(v.subtotal).toBe('1667')
    expect(v.inActualTotal).toBe(true)
  })

  it('harga aktual 0 sah dan harga aktual menggantikan harga awal', () => {
    const zero = buildHistoryDetail(session(), [item({ price_actual: '0' })])!.items[0]!
    expect(zero.price).toBe('0')
    expect(zero.subtotal).toBe('0')
    const actual = buildHistoryDetail(session(), [item({ price_actual: '1500' })])!.items[0]!
    expect(actual.subtotal).toBe('3000')
    expect(actual.startPrice).toBe('1000')
    expect(actual.actualPrice).toBe('1500')
  })

  it('barang tanpa harga: tanpa subtotal dan tidak dianggap nol', () => {
    const v = buildHistoryDetail(session(), [item({ price_snapshot: null, price_actual: null })])!.items[0]!
    expect(v.price).toBeNull()
    expect(v.subtotal).toBeNull()
    expect(v.inActualTotal).toBe(false)
  })

  it('barang yang bukan purchased tidak masuk total aktual', () => {
    const v = buildHistoryDetail(session(), [item({ status: 'in_cart' })])!.items[0]!
    expect(v.subtotal).toBe('2000')
    expect(v.inActualTotal).toBe(false)
    const t = buildHistoryDetail(session(), [item({ status: 'to_buy', quantity_actual: null })])!.items[0]!
    expect(t.subtotal).toBeNull()
    expect(t.statusLabel).toBe('Belum dibeli')
  })

  it('nama pengguna kosong bila tidak tersedia, terisi bila peta diberikan', () => {
    expect(buildHistoryDetail(session(), [])!.startedByName).toBeNull()
    const v = buildHistoryDetail(session(), [], { u1: 'Sari', u2: 'Budi' })!
    expect(v.startedByName).toBe('Sari')
    expect(v.endedByName).toBe('Budi')
  })

  it('urut nama, lalu id', () => {
    const items = [
      item({ id: 'b', product_name_snapshot: 'Teh' }),
      item({ id: 'a', product_name_snapshot: 'Kopi' }),
    ]
    expect(buildHistoryDetail(session(), items)!.items.map((i) => i.id)).toEqual(['a', 'b'])
  })
})

describe('isSessionId', () => {
  it('menerima UUID dan menolak yang lain', () => {
    expect(isSessionId(ID_A)).toBe(true)
    expect(isSessionId('abc')).toBe(false)
    expect(isSessionId(undefined)).toBe(false)
  })
})

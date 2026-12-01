import { describe, expect, it } from 'vitest'
import type { QueuedOp } from '../../lib/queue-types'
import type { CatalogData } from '../katalog/types'
import { buildOverlayView, failureReason, pendingNote, PROVISIONAL_PREFIX } from './listOverlay'
import type { ListItemRow } from './types'

const WS = 'w1'
let seq = 0

function op(type: string, payload: Record<string, unknown>, p: Partial<QueuedOp> = {}): QueuedOp {
  seq += 1
  return {
    op_id: `op-${seq}`,
    op_type: type,
    payload,
    status: 'pending',
    attempts: 0,
    depends_on: null,
    created_at: 1_000 + seq,
    user_id: 'u1',
    workspace_id: WS,
    failure_kind: null,
    error_code: null,
    error_message: null,
    next_attempt_at: null,
    updated_at: 1_000 + seq,
    ...p,
  }
}

const row = (p: Partial<ListItemRow> & { id: string }): ListItemRow => ({
  workspace_id: WS,
  shopping_list_id: 'l1',
  product_id: null,
  manual_name: null,
  manual_unit: null,
  photo_path: null,
  note: null,
  quantity_needed: '1',
  created_at: '2026-11-01T00:00:00Z',
  updated_at: '2026-11-01T00:00:00Z',
  ...p,
})

const catalog: CatalogData = {
  categories: [{ id: 'c1', workspace_id: WS, name: 'Umum', is_archived: false, updated_at: '' }],
  units: [{ id: 'u-kg', workspace_id: WS, name: 'kg', is_archived: false, updated_at: '', allow_fraction: true }],
  products: [
    { id: 'p-beras', workspace_id: WS, category_id: 'c1', unit_id: 'u-kg', name: 'Beras', photo_path: null, price: '10000', is_archived: false, updated_at: '' },
    { id: 'p-gula', workspace_id: WS, category_id: 'c1', unit_id: 'u-kg', name: 'Gula', photo_path: null, price: null, is_archived: false, updated_at: '' },
  ],
}

const deepFreeze = <T,>(o: T): T => {
  if (o && typeof o === 'object') {
    Object.values(o as object).forEach(deepFreeze)
    Object.freeze(o)
  }
  return o
}

const find = (v: ReturnType<typeof buildOverlayView>, id: string) => v.rows.find((r) => r.id === id)

describe('tanpa operasi', () => {
  it('sama dengan data server', () => {
    const v = buildOverlayView([row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' })], catalog, [])
    expect(v.rows).toHaveLength(1)
    expect(v.rows[0]).toMatchObject({ status: null, provisional: false, quantity: '2' })
    expect(v.summary.total).toBe('20000')
    expect(v.pendingCount).toBe(0)
  })
})

describe('add_catalog_to_list (meniru FR-016 sebagai tampilan)', () => {
  it('digabung ke baris aktif produk yang sama', () => {
    const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' })]
    const v = buildOverlayView(base, catalog, [op('add_catalog_to_list', { product_id: 'p-beras', quantity: 3 })])
    expect(v.rows).toHaveLength(1)
    expect(find(v, 'a')).toMatchObject({ quantity: '5', status: { kind: 'pending', label: 'Menunggu dikirim' } })
    expect(v.summary.total).toBe('50000')
  })

  it('membuat baris sementara bila produk belum ada, dan dua tambahan beruntun digabung', () => {
    const o1 = op('add_catalog_to_list', { product_id: 'p-beras', quantity: 1 })
    const o2 = op('add_catalog_to_list', { product_id: 'p-beras', quantity: 1.5 })
    const v = buildOverlayView([], catalog, [o2, o1])
    expect(v.rows).toHaveLength(1)
    const r = v.rows[0]!
    expect(r.id).toBe(PROVISIONAL_PREFIX + o1.op_id)
    expect(r).toMatchObject({ provisional: true, quantity: '2.5', name: 'Beras' })
  })

  it('setelah dihapus, penambahan membuat baris baru', () => {
    const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' })]
    const v = buildOverlayView(base, catalog, [
      op('list_delete', { item_id: 'a' }),
      op('add_catalog_to_list', { product_id: 'p-beras', quantity: 1 }),
    ])
    expect(v.rows).toHaveLength(1)
    expect(v.rows[0]).toMatchObject({ provisional: true, quantity: '1' })
  })
})

describe('list_add_manual, list_set_quantity, list_delete', () => {
  it('menambah baris manual dengan ID dari klien', () => {
    const v = buildOverlayView([], catalog, [op('list_add_manual', { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1.5, note: 'besar' })])
    expect(find(v, 'm1')).toMatchObject({ kind: 'manual', name: 'Kunci', unitName: 'pcs', quantity: '1.5', note: 'besar', provisional: false })
    expect(v.summary.unpricedCount).toBe(1)
  })

  it('tidak menggandakan bila server sudah memuat ID yang sama', () => {
    const v = buildOverlayView([row({ id: 'm1', manual_name: 'Kunci', manual_unit: 'pcs' })], catalog, [
      op('list_add_manual', { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 }, { status: 'done' }),
    ])
    expect(v.rows).toHaveLength(1)
    expect(v.rows[0]!.status).toBeNull()
  })

  it('urutan operasi pada barang yang sama terjaga: yang terakhir menang', () => {
    const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '1' })]
    const o1 = op('list_set_quantity', { item_id: 'a', quantity: 5 })
    const o2 = op('list_set_quantity', { item_id: 'a', quantity: 8 })
    expect(find(buildOverlayView(base, catalog, [o2, o1]), 'a')!.quantity).toBe('8') // urutan masukan tidak penting
    expect(find(buildOverlayView(base, catalog, [o1]), 'a')!.quantity).toBe('5')
  })

  it('ubah jumlah pada barang manual yang belum terkirim ikut ke baris itu', () => {
    const v = buildOverlayView([], catalog, [
      op('list_add_manual', { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 }),
      op('list_set_quantity', { item_id: 'm1', quantity: 4 }),
    ])
    expect(find(v, 'm1')!.quantity).toBe('4')
    expect(v.unattached).toHaveLength(0)
  })

  it('hapus menyembunyikan baris dan memotong estimasi', () => {
    const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' }), row({ id: 'b', product_id: 'p-gula' })]
    const v = buildOverlayView(base, catalog, [op('list_delete', { item_id: 'a' })])
    expect(v.rows.map((r) => r.id)).toEqual(['b'])
    expect(v.summary).toMatchObject({ total: '0', itemCount: 1, unpricedCount: 1 })
    expect(v.pendingCount).toBe(1)
  })
})

describe('penanda status', () => {
  const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '1' })]
  it('Menunggu dikirim, Mengirim', () => {
    expect(find(buildOverlayView(base, catalog, [op('list_set_quantity', { item_id: 'a', quantity: 2 })]), 'a')!.status).toMatchObject({ kind: 'pending', label: 'Menunggu dikirim' })
    expect(find(buildOverlayView(base, catalog, [op('list_set_quantity', { item_id: 'a', quantity: 2 }, { status: 'syncing' })]), 'a')!.status).toMatchObject({ kind: 'syncing', label: 'Mengirim' })
  })
  it('done tetap ikut berlaku tetapi tanpa penanda', () => {
    const v = buildOverlayView(base, catalog, [op('list_set_quantity', { item_id: 'a', quantity: 9 }, { status: 'done' })])
    expect(find(v, 'a')).toMatchObject({ quantity: '9', status: null })
    expect(v.pendingCount).toBe(0)
  })
  it('tidak ada klaim tersimpan atau berhasil pada penanda sebelum done', () => {
    const labels = ['pending', 'syncing', 'failed'].map((status) => {
      const o = op('list_set_quantity', { item_id: 'a', quantity: 2 }, { status: status as QueuedOp['status'], failure_kind: status === 'failed' ? 'rejected' : null, error_code: status === 'failed' ? 'KPS_ITEM_MOVED' : null })
      return find(buildOverlayView(base, catalog, [o]), 'a')!.status!.label
    })
    for (const l of labels) expect(l).not.toMatch(/tersimpan|berhasil|disimpan/i)
  })
})

describe('operasi gagal tetap terlihat (SYNC-016)', () => {
  const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' })]

  it('ubah jumlah gagal: baris tetap dengan jumlah lama, data yang diminta terlihat', () => {
    const o = op('list_set_quantity', { item_id: 'a', quantity: 7 }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_ITEM_MOVED' })
    const r = find(buildOverlayView(base, catalog, [o]), 'a')!
    expect(r.quantity).toBe('2')
    expect(r.status).toMatchObject({ kind: 'failed' })
    expect(r.status!.label).toContain('Gagal: Barang ini sudah dipindahkan ke sesi belanja')
    expect(r.status!.detail).toContain('Jumlah yang diminta: 7')
  })

  it('hapus gagal: baris tidak hilang', () => {
    const o = op('list_delete', { item_id: 'a' }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_TARGET_NOT_FOUND' })
    const v = buildOverlayView(base, catalog, [o])
    expect(v.rows.map((r) => r.id)).toEqual(['a'])
    expect(v.rows[0]!.status!.kind).toBe('failed')
  })

  it('tambah manual gagal: baris tetap terlihat tetapi tidak dihitung di estimasi dan jumlah barang', () => {
    const o = op('list_add_manual', { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_TEXT_TOO_LONG' })
    const v = buildOverlayView(base, catalog, [o])
    expect(v.rows.map((r) => r.id).sort()).toEqual(['a', 'm1'])
    expect(find(v, 'm1')!.status!.kind).toBe('failed')
    expect(v.summary.itemCount).toBe(1)
    expect(v.pendingCount).toBe(1)
  })

  it('tambah katalog gagal: baris sendiri, tidak menggabung ke baris yang ada', () => {
    const o = op('add_catalog_to_list', { product_id: 'p-beras', quantity: 3 }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_PRODUCT_ARCHIVED' })
    const v = buildOverlayView(base, catalog, [o])
    expect(find(v, 'a')!.quantity).toBe('2')
    expect(v.rows).toHaveLength(2)
    expect(v.summary.total).toBe('20000')
  })

  it('operasi lanjutan pada barang yang penambahannya gagal menempel pada baris itu, bukan hilang', () => {
    const add = op('list_add_manual', { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_CONFLICT' })
    const photo = op('list_set_photo', { item_id: 'm1', photo_path: 'w/a.jpg' }, { status: 'failed', failure_kind: 'dependency', error_code: 'KPS_DEPENDENCY_REJECTED', error_message: 'ditolak' })
    const v = buildOverlayView([], catalog, [add, photo])
    expect(v.unattached).toHaveLength(0)
    expect(find(v, 'm1')!.status!.detail).toContain('1 perubahan lain')
  })

  it('operasi tanpa barang sasaran tampil sebagai perubahan lepas', () => {
    const o = op('list_set_quantity', { item_id: 'hilang', quantity: 1 }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_ITEM_DELETED' })
    const v = buildOverlayView(base, catalog, [o])
    expect(v.unattached).toHaveLength(1)
    expect(v.unattached[0]!.text).toContain('Ubah jumlah: Gagal:')
  })

  it('alasan gagal karena batas percobaan', () => {
    expect(failureReason({ failure_kind: 'retry_exhausted', error_code: 'NETWORK', error_message: 'putus' })).toBe('tidak terkirim setelah beberapa percobaan (putus)')
    expect(failureReason({ failure_kind: 'rejected', error_code: 'KPS_ITEM_MOVED', error_message: null })).toContain('dipindahkan')
  })
})

describe('murni', () => {
  it('tidak mengubah masukan dan tidak menulis listItems', async () => {
    const base = deepFreeze([row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' })])
    const ops = deepFreeze([
      op('add_catalog_to_list', { product_id: 'p-beras', quantity: 1 }),
      op('list_set_quantity', { item_id: 'a', quantity: 4 }),
      op('list_delete', { item_id: 'zzz' }),
    ])
    const v = buildOverlayView(base, deepFreeze(catalog), ops)
    expect(v.rows.length).toBeGreaterThan(0)
    expect(base[0]!.quantity_needed).toBe('2')
  })
})

describe('estimasi dan keterangan belum tersimpan (FR-021)', () => {
  it('estimasi dari tampilan overlay dan jumlah perubahan yang belum tersimpan', () => {
    const base = [row({ id: 'a', product_id: 'p-beras', quantity_needed: '2' })]
    const v = buildOverlayView(base, catalog, [
      op('list_set_quantity', { item_id: 'a', quantity: 5 }, { status: 'done' }),
      op('add_catalog_to_list', { product_id: 'p-beras', quantity: 1 }),
      op('list_add_manual', { id: 'm', name: 'Kunci', unit: 'pcs', quantity: 1 }, { status: 'syncing' }),
      op('list_delete', { item_id: 'x' }, { status: 'failed', failure_kind: 'rejected', error_code: 'KPS_TARGET_NOT_FOUND' }),
    ])
    expect(v.summary.total).toBe('60000') // 5 + 1 beras
    expect(v.summary.unpricedCount).toBe(1) // barang manual
    expect(v.pendingCount).toBe(3) // pending, syncing, failed; done tidak dihitung
    expect(pendingNote(v.pendingCount)).toBe('Ada 3 perubahan yang belum tersimpan di server')
  })
  it('tanpa perubahan tertunda, tidak ada keterangan', () => {
    expect(pendingNote(0)).toBeNull()
  })
})

import { describe, expect, it } from 'vitest'
import { createIdSlot, intentToOp, queuedMessage, type ListIntent } from './listIntents'

describe('intentToOp (kunci payload mengikuti DB Bagian 3, bagian 5)', () => {
  it('add_catalog_to_list', () => {
    expect(intentToOp({ kind: 'add_catalog', productId: 'p1', quantity: '2.5' })).toEqual({
      opType: 'add_catalog_to_list',
      payload: { product_id: 'p1', quantity: 2.5 },
    })
  })
  it('list_add_manual dengan dan tanpa catatan atau foto', () => {
    expect(
      intentToOp({ kind: 'add_manual', id: 'm1', name: 'Kunci', unit: 'pcs', quantity: '1', note: null, photoPath: null }),
    ).toEqual({ opType: 'list_add_manual', payload: { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 } })
    expect(
      intentToOp({ kind: 'add_manual', id: 'm1', name: 'K', unit: 'u', quantity: '1', note: 'n', photoPath: 'w/a.jpg' }).payload,
    ).toEqual({ id: 'm1', name: 'K', unit: 'u', quantity: 1, note: 'n', photo_path: 'w/a.jpg' })
  })
  it('list_set_quantity, list_delete, list_set_photo', () => {
    expect(intentToOp({ kind: 'set_quantity', itemId: 'i', quantity: '3' })).toEqual({
      opType: 'list_set_quantity',
      payload: { item_id: 'i', quantity: 3 },
    })
    expect(intentToOp({ kind: 'delete', itemId: 'i' })).toEqual({ opType: 'list_delete', payload: { item_id: 'i' } })
    expect(intentToOp({ kind: 'set_photo', itemId: 'i', photoPath: 'w/a.jpg' })).toEqual({
      opType: 'list_set_photo',
      payload: { item_id: 'i', photo_path: 'w/a.jpg' },
    })
  })
})

describe('createIdSlot', () => {
  it('ID sama selama belum di-reset, termasuk bila enqueue diulang', () => {
    let n = 0
    const slot = createIdSlot(() => `id-${++n}`)
    expect(slot.get()).toBe('id-1')
    expect(slot.get()).toBe('id-1')
    expect(n).toBe(1)
    slot.reset()
    expect(slot.get()).toBe('id-2')
  })
})

describe('queuedMessage (SYNC-006)', () => {
  const intents: ListIntent[] = [
    { kind: 'add_catalog', productId: 'p', quantity: '1' },
    { kind: 'add_manual', id: 'm', name: 'Kunci', unit: 'pcs', quantity: '1', note: null, photoPath: null },
    { kind: 'set_quantity', itemId: 'i', quantity: '3' },
    { kind: 'delete', itemId: 'i' },
    { kind: 'set_photo', itemId: 'i', photoPath: 'w/a.jpg' },
  ]
  it('menyebut antrean dan menunggu dikirim, tanpa klaim tersimpan atau berhasil', () => {
    for (const i of intents) {
      const m = queuedMessage(i, 'Beras', { unit: 'kg' })
      expect(m).toContain('menunggu dikirim ke server')
      expect(m).not.toMatch(/tersimpan|berhasil|disimpan|ditambahkan ke daftar/i)
    }
    expect(queuedMessage(intents[1]!, 'Kunci', { photoPending: true })).toContain('Fotonya belum terunggah')
  })
})

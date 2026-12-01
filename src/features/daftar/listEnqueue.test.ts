import { describe, expect, it, vi } from 'vitest'
import { ENQUEUE_FAILED_MESSAGE, createListSubmitter } from './listEnqueue'

const ctx = { workspaceId: 'w1', userId: 'u1' }

describe('createListSubmitter', () => {
  it('memasukkan operasi ke antrean dengan workspace dan pengguna sesi aktif', async () => {
    const enqueue = vi.fn(async () => ({ op_id: 'op-1' }))
    const submit = createListSubmitter(enqueue)
    const r = await submit(ctx, 'list_set_quantity', { item_id: 'x', quantity: 2 })
    expect(r).toEqual({ ok: true, opId: 'op-1' })
    expect(enqueue).toHaveBeenCalledWith({
      op_type: 'list_set_quantity',
      payload: { item_id: 'x', quantity: 2 },
      user_id: 'u1',
      workspace_id: 'w1',
    })
  })

  it('kunci payload diteruskan apa adanya', async () => {
    const seen: Array<Record<string, unknown>> = []
    const enqueue = async (input: { payload: Record<string, unknown> }) => {
      seen.push(input.payload)
      return { op_id: 'o' }
    }
    const payload = { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1.5 }
    await createListSubmitter(enqueue)(ctx, 'list_add_manual', payload)
    expect(seen[0]).toBe(payload)
  })

  it('op_id yang diberikan dipakai, tanpa membuat sendiri', async () => {
    const enqueue = vi.fn(async (i: { op_id?: string }) => ({ op_id: i.op_id ?? 'baru' }))
    const r = await createListSubmitter(enqueue)(ctx, 'list_delete', { item_id: 'x' }, { opId: 'tetap' })
    expect(r).toEqual({ ok: true, opId: 'tetap' })
  })

  it('gagal memasukkan ke antrean: pesan jujur, tanpa klaim tersimpan', async () => {
    const submit = createListSubmitter(async () => {
      throw new Error('IndexedDB penuh')
    })
    const r = await submit(ctx, 'list_delete', { item_id: 'x' })
    expect(r).toEqual({ ok: false, code: 'ENQUEUE_FAILED', message: ENQUEUE_FAILED_MESSAGE })
    expect(ENQUEUE_FAILED_MESSAGE).not.toMatch(/tersimpan|berhasil/i)
  })
})

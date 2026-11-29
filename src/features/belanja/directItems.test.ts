import { describe, expect, it } from 'vitest'
import type { ListOpResult } from '../daftar/types'
import { createItemOps, type ItemOpsConfig } from './itemOps'
import { deleteItemPayload, setQuantityNeededPayload } from './sessionPayloads'

const ok = (opId: string, data: Record<string, unknown> = {}): ListOpResult => ({ ok: true, opId, data, replayed: false })
const bad = (opId: string, code: string, retryable: boolean): ListOpResult => ({
  ok: false,
  opId,
  code,
  message: `pesan ${code}`,
  retryable,
})

function setup(over: Partial<ItemOpsConfig> = {}) {
  const calls: Array<{ type: string; payload: Record<string, unknown>; opId: string | undefined }> = []
  const results: Array<ListOpResult | Error> = []
  let n = 0
  let discards = 0
  const ops = createItemOps({
    submit: async (type, payload, options) => {
      calls.push({ type, payload, opId: options.opId })
      const r = results.shift()
      if (!r) throw new Error('tidak ada hasil terjadwal')
      if (r instanceof Error) throw r
      return r
    },
    newId: () => `op-${++n}`,
    isOnline: () => true,
    onDiscard: () => {
      discards += 1
    },
    ...over,
  })
  return { ops, calls, results, discards: () => discards }
}

describe('hapus barang langsung (FR-048, BR-033)', () => {
  it('mengirim session_delete_item dan menandai sukses setelah jawaban server', async () => {
    const t = setup()
    t.results.push(ok('op-1', { item_id: 'a' }))
    const out = await t.ops.run('a', 'session_delete_item', deleteItemPayload('a'), 'a dihapus.')
    expect(out).toEqual({ status: 'ok' })
    expect(t.calls).toEqual([{ type: 'session_delete_item', payload: { item_id: 'a' }, opId: 'op-1' }])
    expect(t.ops.getLast()?.text).toBe('a dihapus.')
  })

  it('barang yang sudah terhapus: server menjawab noop dan itu dianggap sukses, bukan galat', async () => {
    const t = setup()
    t.results.push(ok('op-1', { item_id: 'a', noop: true }))
    const out = await t.ops.run('a', 'session_delete_item', deleteItemPayload('a'), 'a dihapus.')
    expect(out).toEqual({ status: 'ok' })
    expect(t.ops.getItem('a')).toEqual({ phase: 'idle', failure: null })
    expect(t.ops.getLast()).not.toBeNull()
  })

  it('KPS_SNAPSHOT_IMMUTABLE (barang dari daftar) ditolak dan tidak dicoba ulang', async () => {
    const t = setup()
    t.results.push(bad('x', 'KPS_SNAPSHOT_IMMUTABLE', false))
    const out = await t.ops.run('a', 'session_delete_item', deleteItemPayload('a'), 'x')
    expect(out).toMatchObject({ status: 'failed', failure: { kind: 'rejected', code: 'KPS_SNAPSHOT_IMMUTABLE', retryable: false } })
    expect(await t.ops.retry('a')).toEqual({ status: 'ignored' })
    expect(t.calls).toHaveLength(1)
  })

  it('klik ganda pada hapus hanya mengirim satu operasi', async () => {
    let release!: (r: ListOpResult) => void
    const gate = new Promise<ListOpResult>((res) => {
      release = res
    })
    const sent: Array<string | undefined> = []
    const t = setup({
      submit: async (_t, _p, o) => {
        sent.push(o.opId)
        return gate
      },
    })
    const p1 = t.ops.run('a', 'session_delete_item', deleteItemPayload('a'), 'x')
    const p2 = t.ops.run('a', 'session_delete_item', deleteItemPayload('a'), 'x')
    release(ok('op-1'))
    expect(await Promise.all([p1, p2])).toEqual([{ status: 'ok' }, { status: 'ignored' }])
    expect(sent).toEqual(['op-1'])
  })
})

describe('ubah jumlah kebutuhan (FR-048, T-21)', () => {
  it('mengirim session_set_quantity_needed; jumlah aktual tidak disentuh klien', async () => {
    const t = setup()
    t.results.push(ok('op-1', { item_id: 'a', quantity_needed: 3 }))
    await t.ops.run('a', 'session_set_quantity_needed', setQuantityNeededPayload('a', '3'), 'x')
    expect(t.calls).toEqual([
      { type: 'session_set_quantity_needed', payload: { item_id: 'a', quantity: 3 }, opId: 'op-1' },
    ])
    expect(Object.keys(t.calls[0]!.payload)).toEqual(['item_id', 'quantity'])
  })

  it('gagal jaringan: retry memakai op_id dan payload yang sama, tanpa pengiriman ganda', async () => {
    const t = setup()
    t.results.push(bad('x', 'NETWORK', true), ok('op-1'))
    await t.ops.run('a', 'session_set_quantity_needed', setQuantityNeededPayload('a', '3'), 'x')
    expect(await t.ops.run('a', 'session_set_quantity_needed', setQuantityNeededPayload('a', '9'), 'y')).toEqual({ status: 'ignored' })
    expect(await t.ops.retry('a')).toEqual({ status: 'ok' })
    expect(t.calls).toHaveLength(2)
    expect(t.calls[1]).toEqual(t.calls[0])
  })

  it('penolakan KPS_FRACTION_NOT_ALLOWED dan KPS_INVALID_QUANTITY tidak dicoba ulang', async () => {
    const t = setup()
    t.results.push(bad('x', 'KPS_FRACTION_NOT_ALLOWED', false), bad('x', 'KPS_INVALID_QUANTITY', false))
    for (const _ of [1, 2]) {
      const out = await t.ops.run('a', 'session_set_quantity_needed', setQuantityNeededPayload('a', '1.5'), 'x')
      expect(out).toMatchObject({ status: 'failed', failure: { retryable: false } })
      t.ops.dismiss('a')
    }
    expect(t.calls.map((c) => c.opId)).toEqual(['op-1', 'op-2'])
    expect(t.discards()).toBe(0)
  })

  it('operasi hapus dan ubah jumlah pada barang yang sama saling mengunci', async () => {
    let release!: (r: ListOpResult) => void
    const gate = new Promise<ListOpResult>((res) => {
      release = res
    })
    const t = setup({ submit: () => gate })
    const p1 = t.ops.run('a', 'session_set_quantity_needed', setQuantityNeededPayload('a', '3'), 'x')
    expect(await t.ops.run('a', 'session_delete_item', deleteItemPayload('a'), 'y')).toEqual({ status: 'ignored' })
    release(ok('op-1'))
    await p1
  })
})

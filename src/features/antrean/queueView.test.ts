import { describe, expect, it } from 'vitest'
import type { QueuedOp } from '../../lib/queue-types'
import {
  actionsFor,
  buildNameLookup,
  describeOp,
  engineStateText,
  foreignNotice,
  LOGIN_MESSAGE,
  lookupIds,
  planDiscard,
  planDiscardForeign,
  queueLinkLabel,
  sendNowState,
  splitQueue,
  statusText,
} from './queueView'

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
    workspace_id: 'w1',
    failure_kind: null,
    error_code: null,
    error_message: null,
    next_attempt_at: null,
    updated_at: 1_000 + seq,
    ...p,
  }
}

const failed = (kind: NonNullable<QueuedOp['failure_kind']>, p: Partial<QueuedOp> = {}) =>
  op('list_delete', { item_id: 'i1' }, { status: 'failed', failure_kind: kind, error_code: 'KPS_ITEM_MOVED', ...p })

describe('splitQueue', () => {
  it('hanya menunggu, mengirim, dan gagal; done tidak ikut; urut dibuat', () => {
    const ops = [
      op('list_delete', { item_id: 'c' }, { created_at: 30 }),
      op('list_delete', { item_id: 'a' }, { created_at: 10, status: 'syncing' }),
      op('list_delete', { item_id: 'b' }, { created_at: 20, status: 'failed', failure_kind: 'rejected' }),
      op('list_delete', { item_id: 'd' }, { created_at: 5, status: 'done' }),
    ]
    const s = splitQueue(ops, 'u1')
    expect(s.mine.map((o) => o.payload.item_id)).toEqual(['a', 'b', 'c'])
    expect(s.foreignCount).toBe(0)
  })

  it('operasi akun lain hanya terhitung jumlahnya dan datanya tidak ikut keluar', () => {
    const ops = [
      op('list_add_manual', { id: 'x', name: 'RAHASIA-AKUN-LAIN', unit: 'pcs', quantity: 9 }, { user_id: 'u2' }),
      op('list_delete', { item_id: 'y' }, { user_id: 'u2', status: 'failed', failure_kind: 'rejected' }),
      op('list_delete', { item_id: 'z' }, { user_id: 'u2', status: 'done' }),
      op('list_delete', { item_id: 'mine' }),
    ]
    const s = splitQueue(ops, 'u1')
    expect(s.foreignCount).toBe(2) // done tidak terhitung
    expect(s.mine).toHaveLength(1)
    expect(JSON.stringify(s)).not.toContain('RAHASIA-AKUN-LAIN')
  })
})

describe('describeOp (SYNC-016: data perubahan tetap terlihat)', () => {
  const names = buildNameLookup(
    [op('list_add_manual', { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 })],
    [{ id: 'p1', name: 'Beras' }],
    [{ id: 'i1', product_id: 'p1', manual_name: null }, { id: 'i2', product_id: null, manual_name: 'Lakban' }],
  )

  it('tiap jenis operasi daftar dalam bahasa Indonesia dengan data dari payload', () => {
    expect(describeOp(op('add_catalog_to_list', { product_id: 'p1', quantity: 2.5 }), names)).toEqual({
      title: 'Tambah dari katalog',
      summary: 'Beras · jumlah 2,5',
    })
    expect(describeOp(op('list_add_manual', { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 }), names)).toEqual({
      title: 'Tambah barang manual',
      summary: 'Kunci · 1 pcs',
    })
    expect(describeOp(op('list_set_quantity', { item_id: 'i1', quantity: 7 }), names).summary).toBe('Beras · jumlah yang diminta 7')
    expect(describeOp(op('list_set_quantity', { item_id: 'i2', quantity: 3 }), names).summary).toContain('Lakban')
    expect(describeOp(op('list_delete', { item_id: 'i2' }), names)).toEqual({ title: 'Hapus barang', summary: 'Lakban · dihapus dari daftar' })
    expect(describeOp(op('list_set_photo', { item_id: 'i2', photo_path: 'w/a.jpg' }), names).title).toBe('Pasang foto')
  })

  it('nama barang manual yang penambahannya masih di antrean dikenali', () => {
    expect(describeOp(op('list_set_quantity', { item_id: 'm1', quantity: 4 }), names).summary).toBe('Kunci · jumlah yang diminta 4')
  })

  it('nama tidak ditemukan: teks cadangan, bukan tebakan', () => {
    expect(describeOp(op('list_delete', { item_id: 'hilang' }), names).summary).toContain('nama tidak tersedia')
    expect(describeOp(op('add_catalog_to_list', { product_id: 'zzz', quantity: 1 }), names).summary).toContain('nama tidak tersedia')
  })

  it('jenis lain memakai judul sesi atau nama jenisnya', () => {
    expect(describeOp(op('session_set_status', {})).title).toBe('Ubah status barang belanja')
    expect(describeOp(op('jenis_baru', {})).title).toBe('jenis_baru')
  })

  it('lookupIds mengumpulkan ID barang dan produk dari payload', () => {
    const ids = lookupIds([op('add_catalog_to_list', { product_id: 'p1', quantity: 1 }), op('list_delete', { item_id: 'i1' })])
    expect(ids).toEqual({ itemIds: ['i1'], productIds: ['p1'] })
  })
})

describe('statusText', () => {
  it('Mengirim hanya selama syncing', () => {
    expect(statusText(op('list_delete', {}, { status: 'syncing' }))?.label).toBe('Mengirim')
    expect(statusText(op('list_delete', {}, { status: 'pending' }))?.label).toBe('Menunggu dikirim')
    expect(statusText(op('list_delete', {}, { status: 'failed', failure_kind: 'rejected' }))?.label).toBe('Gagal')
  })

  it('menunggu: jumlah percobaan dan waktu berikutnya dalam WIB', () => {
    const s = statusText(
      op('list_delete', {}, { attempts: 2, next_attempt_at: Date.UTC(2026, 10, 30, 7, 5), error_message: 'Koneksi putus.' }),
    )!
    expect(s.attemptsText).toBe('2 dari 5 pengiriman sudah dicoba.')
    expect(s.nextText).toMatch(/14[.:]05 WIB/)
    expect(s.reason).toBe('Percobaan terakhir: Koneksi putus.')
  })

  it('baru dibuat: tanpa keterangan percobaan', () => {
    const s = statusText(op('list_delete', {}))!
    expect(s.attemptsText).toBeNull()
    expect(s.nextText).toBeNull()
    expect(s.reason).toBeNull()
  })

  it('gagal: alasan dari failureReason, termasuk batas percobaan dan operasi bergantung', () => {
    expect(statusText(failed('rejected'))!.reason).toContain('dipindahkan')
    expect(statusText(failed('retry_exhausted', { error_code: 'NETWORK', error_message: 'putus' }))!.reason).toBe(
      'tidak terkirim setelah beberapa percobaan (putus)',
    )
    expect(statusText(failed('dependency', { error_code: 'KPS_DEPENDENCY_REJECTED' }))!.reason).toContain('Perubahan sebelumnya ditolak')
  })

  it('done tidak ditampilkan', () => {
    expect(statusText(op('list_delete', {}, { status: 'done' }))).toBeNull()
  })

  it('tidak ada klaim tersimpan atau berhasil untuk operasi yang belum done', () => {
    const rows = [
      op('list_set_quantity', { item_id: 'i', quantity: 2 }),
      op('list_set_quantity', { item_id: 'i', quantity: 2 }, { status: 'syncing' }),
      op('list_set_quantity', { item_id: 'i', quantity: 2 }, { attempts: 3, next_attempt_at: 5_000, error_message: 'putus' }),
      failed('rejected'),
      failed('retry_exhausted'),
    ]
    for (const o of rows) {
      const s = statusText(o)!
      const all = [describeOp(o).title, describeOp(o).summary, s.label, s.reason ?? '', s.attemptsText ?? '', s.nextText ?? ''].join(' ')
      expect(all).not.toMatch(/tersimpan|berhasil|disimpan/i)
    }
  })
})

describe('aksi per operasi', () => {
  it('Coba lagi hanya untuk gagal karena batas percobaan (SYNC-005)', () => {
    expect(actionsFor(failed('retry_exhausted')).canRetry).toBe(true)
    for (const k of ['rejected', 'invalid', 'forbidden', 'dependency'] as const) {
      expect(actionsFor(failed(k)).canRetry).toBe(false)
    }
    expect(actionsFor(op('list_delete', {})).canRetry).toBe(false)
    expect(actionsFor(op('list_delete', {}, { status: 'syncing' })).canRetry).toBe(false)
  })

  it('Buang untuk semua gagal, tidak untuk menunggu atau mengirim', () => {
    for (const k of ['retry_exhausted', 'rejected', 'invalid', 'forbidden', 'dependency'] as const) {
      expect(actionsFor(failed(k)).canDiscard).toBe(true)
    }
    expect(actionsFor(op('list_delete', {})).canDiscard).toBe(false)
    expect(actionsFor(op('list_delete', {}, { status: 'syncing' })).canDiscard).toBe(false)
  })

  it('membuang selalu lewat konfirmasi dengan teks hilang dan tidak tersimpan di server (BR-038)', () => {
    for (const k of ['retry_exhausted', 'rejected', 'invalid', 'forbidden', 'dependency'] as const) {
      const plan = planDiscard(describeOp(failed(k)))
      expect(plan.needsConfirm).toBe(true)
      expect(plan.message).toContain('Perubahan ini akan hilang dan tidak tersimpan di server')
      expect(plan.cancelLabel).toBe('Batal')
    }
    const foreign = planDiscardForeign(3)
    expect(foreign.needsConfirm).toBe(true)
    expect(foreign.message).toContain('3 perubahan dari akun lain')
    expect(foreign.message).toContain('tidak tersimpan di server')
  })
})

describe('akun lain (BR-037, AK-07)', () => {
  it('pemberitahuan hanya berisi jumlah', () => {
    expect(foreignNotice(0)).toBeNull()
    const n = foreignNotice(3)!
    expect(n.text).toContain('3 perubahan')
    expect(n.text).toContain('tidak dikirim atas nama akun yang sedang masuk')
  })
  it('label tautan menghitung perubahan sendiri dan akun lain', () => {
    expect(queueLinkLabel(0, 0)).toBeNull()
    expect(queueLinkLabel(2, 1)).toEqual({ text: 'Antrean (3)', aria: 'Buka antrean: 2 perubahan belum tersimpan di server, 1 dari akun lain' })
    expect(queueLinkLabel(2, 0)!.aria).not.toContain('akun lain')
  })
})

describe('keadaan mesin dan Kirim sekarang', () => {
  const base = { online: true, needsLogin: false, draining: false, lastError: null }
  it('login, offline, mengirim, galat, diam', () => {
    expect(engineStateText({ ...base, needsLogin: true })).toEqual({ kind: 'login', text: LOGIN_MESSAGE })
    expect(LOGIN_MESSAGE).toContain('tidak dihapus')
    expect(LOGIN_MESSAGE).toContain('akun yang sama')
    expect(engineStateText({ ...base, online: false })).toEqual({ kind: 'offline', text: 'Menunggu koneksi' })
    expect(engineStateText({ ...base, online: false, needsLogin: true }).kind).toBe('offline')
    expect(engineStateText({ ...base, draining: true }).kind).toBe('sending')
    expect(engineStateText({ ...base, lastError: 'boom' }).text).toContain('boom')
    expect(engineStateText(base).kind).toBe('idle')
  })
  it('Kirim sekarang nonaktif saat offline atau mengirim, dengan alasan terbaca', () => {
    expect(sendNowState({ online: true, draining: false })).toEqual({ disabled: false, reason: null })
    expect(sendNowState({ online: false, draining: false })).toMatchObject({ disabled: true })
    expect(sendNowState({ online: false, draining: false }).reason).toContain('offline')
    expect(sendNowState({ online: true, draining: true }).disabled).toBe(true)
  })
})

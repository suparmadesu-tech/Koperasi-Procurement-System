import { describe, expect, it } from 'vitest'
import type { PendingPhoto } from '../daftar/pendingPhotos'
import type { PhotoFlowDeps } from '../daftar/photoFlow'
import type { ListOpResult } from '../daftar/types'
import { createItemOps } from './itemOps'
import { createPhotoAttach } from './photoAttach'

const ok = (opId: string, data: Record<string, unknown> = {}): ListOpResult => ({ ok: true, opId, data, replayed: false })
const bad = (opId: string, code: string, retryable: boolean): ListOpResult => ({
  ok: false,
  opId,
  code,
  message: `pesan ${code}`,
  retryable,
})

function setup() {
  const log: string[] = []
  const calls: Array<{ type: string; payload: Record<string, unknown>; opId: string | undefined }> = []
  const results: Array<ListOpResult | Error> = []
  const env = { online: true }
  const mode = { compress: 'ok' as 'ok' | 'bad' | 'throw', upload: 'ok' as 'ok' | 'fail' }
  const counts = { compress: 0, upload: 0 }
  const store = new Map<string, PendingPhoto>()
  const storeLog: string[] = []
  let op = 0
  let discards = 0
  const blob = new Blob(['x'])
  const file = blob as unknown as File

  const ops = createItemOps({
    submit: async (type, payload, options) => {
      log.push(`submit:${type}`)
      calls.push({ type, payload, opId: options.opId })
      const r = results.shift()
      if (!r) throw new Error('tidak ada hasil terjadwal')
      if (r instanceof Error) throw r
      return r
    },
    newId: () => `op-${++op}`,
    isOnline: () => env.online,
    onDiscard: () => {
      discards += 1
    },
  })
  const photo: PhotoFlowDeps = {
    compress: async () => {
      counts.compress += 1
      log.push('compress')
      if (mode.compress === 'throw') throw new Error('meledak')
      return mode.compress === 'ok'
        ? { ok: true, data: { blob, mime: 'image/webp' } }
        : { ok: false, error: { code: 'PHOTO_TOO_LARGE', message: 'Foto terlalu besar.' } }
    },
    upload: async () => {
      counts.upload += 1
      log.push('upload')
      return mode.upload === 'ok'
        ? { ok: true, data: `w1/foto-${counts.upload}.webp` }
        : { ok: false, error: { code: 'UPLOAD_FAILED', message: 'Tidak ada koneksi internet.' } }
    },
  }
  const attach = createPhotoAttach({
    workspaceId: 'w1',
    ops,
    photo,
    pending: {
      set: (id, p) => {
        store.set(id, p)
        storeLog.push('set')
      },
      clear: (id) => {
        store.delete(id)
        storeLog.push('clear')
      },
    },
    isOnline: () => env.online,
  })
  return { attach, ops, calls, results, env, mode, counts, store, storeLog, log, file, discards: () => discards }
}

const FILE = (t: ReturnType<typeof setup>) => ({ kind: 'file' as const, file: t.file })

describe('urutan unggah lalu pasang (FR-013, SYNC-019)', () => {
  it('kompres, unggah ke path baru, baru kirim session_set_photo; memori dihapus setelah server mengonfirmasi', async () => {
    const t = setup()
    t.results.push(ok('op-1'))
    expect(await t.attach.attach('i1', 'Plastik', FILE(t))).toBe('ok')
    expect(t.log).toEqual(['compress', 'upload', 'submit:session_set_photo'])
    expect(t.calls[0]).toEqual({
      type: 'session_set_photo',
      payload: { item_id: 'i1', photo_path: 'w1/foto-1.webp' },
      opId: 'op-1',
    })
    expect(t.store.has('i1')).toBe(false)
    expect(t.storeLog).toEqual(['set', 'clear'])
    expect(t.ops.getLast()?.text).toBe('Foto Plastik terpasang (dikonfirmasi server).')
    expect(t.attach.getPhoto('i1').phase).toBe('idle')
  })

  it('unggah gagal: session_set_photo tidak dikirim, foto tidak ditandai terpasang, hasil kompres disimpan', async () => {
    const t = setup()
    t.mode.upload = 'fail'
    expect(await t.attach.attach('i1', 'Plastik', FILE(t))).toBe('failed')
    expect(t.log).toEqual(['compress', 'upload'])
    expect(t.calls).toHaveLength(0)
    expect(t.attach.getPhoto('i1')).toEqual({ phase: 'failed', message: 'Tidak ada koneksi internet.' })
    expect(t.store.get('i1')?.mime).toBe('image/webp')
    expect(t.ops.getLast()).toBeNull()
  })

  it('mencoba lagi dari hasil kompres tersimpan: tanpa kompres ulang, lalu terpasang dan memori dihapus', async () => {
    const t = setup()
    t.mode.upload = 'fail'
    await t.attach.attach('i1', 'Plastik', FILE(t))
    t.mode.upload = 'ok'
    t.results.push(ok('op-1'))
    const stored = t.store.get('i1')!
    expect(await t.attach.attach('i1', 'Plastik', { kind: 'stored', photo: stored })).toBe('ok')
    expect(t.counts).toEqual({ compress: 1, upload: 2 })
    expect(t.calls).toHaveLength(1)
    expect(t.store.has('i1')).toBe(false)
  })

  it('foto tidak dapat diproses: tidak diunggah, tidak dikirim, tidak disimpan', async () => {
    const t = setup()
    t.mode.compress = 'bad'
    expect(await t.attach.attach('i1', 'Plastik', FILE(t))).toBe('failed')
    expect(t.counts).toEqual({ compress: 1, upload: 0 })
    expect(t.calls).toHaveLength(0)
    expect(t.store.size).toBe(0)
    expect(t.attach.getPhoto('i1').message).toBe('Foto terlalu besar.')
  })
})

describe('kirim ulang dengan op_id yang sama (SYNC-004)', () => {
  it('gagal jaringan pada session_set_photo: percobaan menunggu, retry memakai op_id dan path yang sama tanpa unggah ulang', async () => {
    const t = setup()
    t.results.push(bad('x', 'NETWORK', true), ok('op-1'))
    expect(await t.attach.attach('i1', 'Plastik', FILE(t))).toBe('failed')
    expect(t.ops.getItem('i1')).toMatchObject({ phase: 'failed', failure: { kind: 'network', retryable: true } })
    expect(t.attach.getPhoto('i1').phase).toBe('idle')
    expect(t.store.has('i1')).toBe(true)

    // Pemasangan baru diabaikan selama percobaan menunggu: tidak ada unggahan atau op_id baru.
    expect(await t.attach.attach('i1', 'Plastik', FILE(t))).toBe('ignored')
    expect(t.counts).toEqual({ compress: 1, upload: 1 })

    expect(await t.attach.retry('i1')).toEqual({ status: 'ok' })
    expect(t.calls).toHaveLength(2)
    expect(t.calls[1]).toEqual(t.calls[0])
    expect(t.store.has('i1')).toBe(false)
    expect(t.counts).toEqual({ compress: 1, upload: 1 })
  })

  it('retry saat offline tidak memanggil pengirim dan hasil kompres tetap tersimpan', async () => {
    const t = setup()
    t.results.push(bad('x', 'NETWORK', true), ok('op-1'))
    await t.attach.attach('i1', 'Plastik', FILE(t))
    t.env.online = false
    expect(await t.attach.retry('i1')).toEqual({ status: 'ignored' })
    expect(t.calls).toHaveLength(1)
    expect(t.store.has('i1')).toBe(true)
    t.env.online = true
    expect(await t.attach.retry('i1')).toEqual({ status: 'ok' })
    expect(t.calls.map((c) => c.opId)).toEqual(['op-1', 'op-1'])
    expect(t.store.has('i1')).toBe(false)
  })

  it('menghentikan percobaan membuangnya, menyegarkan layar, dan pemasangan berikutnya memakai op_id baru', async () => {
    const t = setup()
    t.results.push(bad('x', 'NETWORK', true), ok('op-2'))
    await t.attach.attach('i1', 'Plastik', FILE(t))
    t.attach.dismiss('i1')
    expect(t.discards()).toBe(1)
    expect(t.ops.getItem('i1').phase).toBe('idle')
    expect(await t.attach.attach('i1', 'Plastik', { kind: 'stored', photo: t.store.get('i1')! })).toBe('ok')
    expect(t.calls.map((c) => c.opId)).toEqual(['op-1', 'op-2'])
  })
})

describe('penolakan tidak dicoba ulang (SYNC-020)', () => {
  it('KPS_SNAPSHOT_IMMUTABLE (foto sudah terpasang): tidak diulang dan hasil kompres dihapus', async () => {
    const t = setup()
    t.results.push(bad('x', 'KPS_SNAPSHOT_IMMUTABLE', false))
    expect(await t.attach.attach('i1', 'Plastik', FILE(t))).toBe('failed')
    expect(t.ops.getItem('i1').failure).toMatchObject({ kind: 'rejected', code: 'KPS_SNAPSHOT_IMMUTABLE', retryable: false })
    expect(await t.attach.retry('i1')).toEqual({ status: 'ignored' })
    expect(t.calls).toHaveLength(1)
    expect(t.store.has('i1')).toBe(false)
  })

  it('KPS_PHOTO_NOT_FOUND: tidak diulang otomatis, hasil kompres tetap ada, pemasangan ulang memakai path dan op_id baru', async () => {
    const t = setup()
    t.results.push(bad('x', 'KPS_PHOTO_NOT_FOUND', false), ok('op-2'))
    expect(await t.attach.attach('i1', 'Plastik', FILE(t))).toBe('failed')
    expect(t.store.has('i1')).toBe(true)
    expect(await t.attach.retry('i1')).toEqual({ status: 'ignored' })
    expect(t.calls).toHaveLength(1)

    expect(await t.attach.attach('i1', 'Plastik', { kind: 'stored', photo: t.store.get('i1')! })).toBe('ok')
    expect(t.calls.map((c) => `${c.opId}:${String(c.payload.photo_path)}`)).toEqual([
      'op-1:w1/foto-1.webp',
      'op-2:w1/foto-2.webp',
    ])
    expect(t.store.has('i1')).toBe(false)
  })
})

describe('kunci per barang dan keadaan lain', () => {
  it('pemasangan ganda saat mengunggah hanya mengunggah sekali', async () => {
    let release!: () => void
    const gate = new Promise<void>((res) => {
      release = res
    })
    const t = setup()
    const blob = new Blob(['x'])
    const slow = createPhotoAttach({
      workspaceId: 'w1',
      ops: t.ops,
      photo: {
        compress: async () => ({ ok: true, data: { blob, mime: 'image/webp' } }),
        upload: async () => {
          await gate
          t.counts.upload += 1
          return { ok: true, data: 'w1/a.webp' }
        },
      },
      pending: { set: () => undefined, clear: () => undefined },
      isOnline: () => true,
    })
    t.results.push(ok('op-1'))
    const p1 = slow.attach('i1', 'Plastik', { kind: 'file', file: blob as unknown as File })
    const p2 = slow.attach('i1', 'Plastik', { kind: 'file', file: blob as unknown as File })
    expect(slow.getPhoto('i1').phase).toBe('uploading')
    release()
    expect(await Promise.all([p1, p2])).toEqual(['ok', 'ignored'])
    expect(t.counts.upload).toBe(1)
    expect(t.calls).toHaveLength(1)
  })

  it('operasi lain pada barang yang sama yang sedang dikirim mengunci pemasangan foto', async () => {
    const t = setup()
    let release!: (r: ListOpResult) => void
    const gate = new Promise<ListOpResult>((res) => {
      release = res
    })
    const locked = createItemOps({
      submit: () => gate,
      newId: () => 'op-x',
      isOnline: () => true,
    })
    const attach = createPhotoAttach({
      workspaceId: 'w1',
      ops: locked,
      photo: { compress: async () => ({ ok: false, error: { code: 'X', message: 'x' } }), upload: async () => ({ ok: false, error: { code: 'X', message: 'x' } }) },
      pending: { set: () => undefined, clear: () => undefined },
      isOnline: () => true,
    })
    const running = locked.run('i1', 'session_set_status', { item_id: 'i1', status: 'in_cart' }, 'x')
    expect(await attach.attach('i1', 'Plastik', FILE(t))).toBe('ignored')
    release(ok('op-x'))
    await running
  })

  it('offline: gagal tanpa memproses atau mengunggah foto', async () => {
    const t = setup()
    t.env.online = false
    expect(await t.attach.attach('i1', 'Plastik', FILE(t))).toBe('failed')
    expect(t.counts).toEqual({ compress: 0, upload: 0 })
    expect(t.attach.getPhoto('i1').message).toContain('offline')
  })

  it('galat tak terduga tidak membuat slot macet di fase uploading', async () => {
    const t = setup()
    t.mode.compress = 'throw'
    expect(await t.attach.attach('i1', 'Plastik', FILE(t))).toBe('failed')
    expect(t.attach.getPhoto('i1').phase).toBe('failed')
    t.attach.dismissPhoto('i1')
    expect(t.attach.getPhoto('i1').phase).toBe('idle')
  })

  it('getPhoto stabil selama tidak berubah dan pelanggan diberi tahu saat berubah', async () => {
    const t = setup()
    expect(t.attach.getPhoto('x')).toBe(t.attach.getPhoto('x'))
    let hits = 0
    t.attach.subscribe(() => {
      hits += 1
    })
    t.mode.compress = 'bad'
    await t.attach.attach('i1', 'Plastik', FILE(t))
    expect(hits).toBe(2)
  })
})

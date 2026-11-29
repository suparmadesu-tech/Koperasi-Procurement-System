import { describe, expect, it } from 'vitest'
import { deleteDialogMessage, deleteOkText, neededOkText, neededPrefill, planNeededQuantity } from './directForms'

const item = { needed: '4', allowFraction: true }

describe('planNeededQuantity (FR-048, BR-032)', () => {
  it('harus lebih dari 0; koma desimal; maksimal 3 desimal', () => {
    expect(planNeededQuantity(item, '0')).toMatchObject({ kind: 'invalid' })
    expect(planNeededQuantity(item, '')).toMatchObject({ kind: 'invalid' })
    expect(planNeededQuantity(item, '-1')).toMatchObject({ kind: 'invalid' })
    expect(planNeededQuantity(item, '1,5')).toEqual({ kind: 'send', value: '1.5' })
    expect(planNeededQuantity(item, '0,0001')).toMatchObject({ kind: 'invalid' })
  })

  it('pecahan mengikuti allow_fraction_snapshot', () => {
    expect(planNeededQuantity({ needed: '4', allowFraction: false }, '1,5')).toMatchObject({ kind: 'invalid' })
    expect(planNeededQuantity({ needed: '4', allowFraction: false }, '3')).toEqual({ kind: 'send', value: '3' })
  })

  it('nilai yang sama tidak dikirim', () => {
    expect(planNeededQuantity(item, '4')).toEqual({ kind: 'noop' })
    expect(planNeededQuantity(item, '4,0')).toEqual({ kind: 'noop' })
  })

  it('jumlah aktual tidak ikut dipertimbangkan: kebutuhan boleh lebih kecil dari yang sudah dibeli (T-21)', () => {
    expect(planNeededQuantity({ needed: '10', allowFraction: true }, '2')).toEqual({ kind: 'send', value: '2' })
  })
})

describe('teks', () => {
  it('isi awal memakai koma desimal', () => {
    expect(neededPrefill({ needed: '1.5' })).toBe('1,5')
    expect(neededPrefill({ needed: '4' })).toBe('4')
  })

  it('konfirmasi jumlah kebutuhan menyebut bahwa jumlah aktual tidak berubah dan dikonfirmasi server', () => {
    const m = neededOkText('Plastik', '1.5', 'pak')
    expect(m).toContain('1,5 pak')
    expect(m).toContain('Jumlah aktual tidak ikut berubah')
    expect(m).toContain('dikonfirmasi server')
    expect(neededOkText('Plastik', '2', '')).toContain('menjadi 2.')
  })

  it('dialog hapus menyebut nama dan konsekuensi BR-033', () => {
    const m = deleteDialogMessage('Plastik')
    expect(m).toContain('"Plastik"')
    expect(m).toContain('tidak dikembalikan ke daftar')
    expect(m).toContain('tidak dihitung dalam total')
    expect(m).toContain('jumlah barang tanpa harga')
    expect(deleteOkText('Plastik')).toContain('dikonfirmasi server')
  })
})

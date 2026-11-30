import { describe, expect, it } from 'vitest'
import { classifyOutcome, normalizeSendError } from '../../lib/sync-errors'
import {
  CSV_BOM,
  EXPORT_TABLES,
  canExport,
  createRunLock,
  csvFiles,
  describeExportFailure,
  exportStamp,
  formatExportedClock,
  jsonFile,
  parseExportResponse,
  type ExportFormat,
  type ParsedExport,
} from './exportLogic'

const WS = '00000000-0000-4000-8000-0000000000aa'
const EXPORTED_AT = '2026-11-30T07:05:00Z' // 14.05 WIB

function answer(format: ExportFormat, tables: Record<string, unknown>, extra: Record<string, unknown> = {}) {
  return { format, workspace_id: WS, exported_at: EXPORTED_AT, tables, ...extra }
}

function jsonTables(): Record<string, unknown> {
  const t: Record<string, unknown> = {}
  for (const name of EXPORT_TABLES) t[name] = [{ id: name, n: 1.5 }]
  return t
}

function csvTables(): Record<string, unknown> {
  const t: Record<string, unknown> = {}
  for (const name of EXPORT_TABLES) t[name] = `id,name\n${name},'=1+1`
  return t
}

function parsed(format: ExportFormat, tables: Record<string, unknown>, extra = {}): ParsedExport {
  const p = parseExportResponse(answer(format, tables, extra), format, WS)
  if (!p) throw new Error('jawaban uji tidak lolos parse')
  return p
}

describe('hak akses', () => {
  it('hanya Admin yang mendapat kontrol ekspor', () => {
    expect(canExport('admin')).toBe(true)
    expect(canExport('member')).toBe(false)
    expect(canExport(null)).toBe(false)
    expect(canExport(undefined)).toBe(false)
  })
})

describe('nama berkas', () => {
  it('stempel memakai Asia/Jakarta dari exported_at', () => {
    expect(exportStamp(EXPORTED_AT)).toBe('20261130-1405')
    // 17.00 UTC = 00.00 WIB hari berikutnya
    expect(exportStamp('2026-11-30T17:00:00Z')).toBe('20261201-0000')
  })

  it('waktu tidak terbaca memakai waktu perangkat', () => {
    expect(exportStamp('bukan-waktu', new Date('2026-11-30T07:05:00Z'))).toBe('20261130-1405')
    expect(exportStamp(null, new Date('2026-11-30T07:05:00Z'))).toBe('20261130-1405')
  })

  it('nama berkas JSON dan CSV', () => {
    expect(jsonFile(parsed('json', jsonTables()), '20261130-1405').fileName).toBe('kps-ekspor-20261130-1405.json')
    const names = csvFiles(parsed('csv', csvTables()), '20261130-1405').map((f) => f.fileName)
    expect(names).toEqual([
      'kps-categories-20261130-1405.csv',
      'kps-units-20261130-1405.csv',
      'kps-products-20261130-1405.csv',
      'kps-shopping_list_items-20261130-1405.csv',
      'kps-shopping_sessions-20261130-1405.csv',
      'kps-shopping_session_items-20261130-1405.csv',
    ])
  })

  it('jam ekspor HH.mm WIB', () => {
    expect(formatExportedClock(EXPORTED_AT)).toBe('14.05')
    expect(formatExportedClock('bukan-waktu')).toBeNull()
  })
})

describe('isi berkas', () => {
  it('JSON memuat jawaban utuh, termasuk kunci tambahan, tanpa BOM', () => {
    const p = parsed('json', jsonTables(), { catatan: 'tambahan' })
    const f = jsonFile(p, 'x')
    expect(f.content.startsWith(CSV_BOM)).toBe(false)
    expect(JSON.parse(f.content)).toEqual(answer('json', jsonTables(), { catatan: 'tambahan' }))
  })

  it('satu berkas CSV per tabel, diberi BOM, isi tidak diubah klien', () => {
    const tables = csvTables()
    tables.products = "id,name\n1,'=1+1\n2,'+1\n3,'-1\n4,'@x\n5,'\tTab\n6,'\rCR\n7,Beras"
    const files = csvFiles(parsed('csv', tables), 'x')
    expect(files).toHaveLength(6)
    for (const f of files) {
      expect(f.content.startsWith(CSV_BOM)).toBe(true)
      expect(f.content.slice(CSV_BOM.length)).toBe(String(tables[f.table]))
    }
  })
})

describe('parseExportResponse', () => {
  it('menerima jawaban sesuai kontrak', () => {
    expect(parseExportResponse(answer('json', jsonTables()), 'json', WS)?.exportedAt).toBe(EXPORTED_AT)
    expect(parseExportResponse(answer('csv', csvTables()), 'csv', WS)).not.toBeNull()
  })

  it('menolak format, workspace, atau tabel yang tidak sesuai', () => {
    expect(parseExportResponse(null, 'json', WS)).toBeNull()
    expect(parseExportResponse(answer('csv', csvTables()), 'json', WS)).toBeNull()
    expect(parseExportResponse(answer('json', jsonTables()), 'json', 'lain')).toBeNull()
    const kurang = jsonTables()
    delete kurang.units
    expect(parseExportResponse(answer('json', kurang), 'json', WS)).toBeNull()
    expect(parseExportResponse(answer('json', csvTables()), 'json', WS)).toBeNull()
    expect(parseExportResponse(answer('csv', jsonTables()), 'csv', WS)).toBeNull()
  })
})

describe('kunci', () => {
  it('klik kedua ditolak selama proses berjalan, lalu terbuka lagi', () => {
    const lock = createRunLock()
    expect(lock.tryAcquire()).toBe(true)
    expect(lock.tryAcquire()).toBe(false)
    lock.release()
    expect(lock.tryAcquire()).toBe(true)
  })
})

describe('pemetaan galat (SYNC-020)', () => {
  const describeRaw = (raw: unknown, status: number | undefined, refreshed: boolean) => {
    const error = normalizeSendError(raw, status)
    const action = classifyOutcome({ kind: 'error', error }, { sessionRefreshed: refreshed })
    return { action, failure: describeExportFailure(error, action) }
  }

  it('KPS_FORBIDDEN: disegarkan sekali, lalu pesan Admin', () => {
    const raw = { message: 'KPS_FORBIDDEN: bukan Admin', code: 'P0001' }
    expect(describeRaw(raw, 400, false).action.type).toBe('refresh_and_resend')
    const final = describeRaw(raw, 400, true).failure
    expect(final.kind).toBe('forbidden')
    expect(final.message).toContain('Admin')
    expect(final.canRetry).toBe(false)
  })

  it('KPS_INVALID_INPUT', () => {
    const f = describeRaw({ message: 'KPS_INVALID_INPUT: format', code: 'P0001' }, 400, false).failure
    expect(f.kind).toBe('invalid')
    expect(f.canRetry).toBe(false)
  })

  it('jaringan terputus dapat dicoba lagi', () => {
    const f = describeRaw({ message: 'TypeError: Failed to fetch', code: '' }, 0, false).failure
    expect(f.kind).toBe('retryable')
    expect(f.canRetry).toBe(true)
  })

  it('server sibuk (503) dan KPS_INTERNAL dapat dicoba lagi', () => {
    expect(describeRaw({ message: 'x' }, 503, false).failure.kind).toBe('retryable')
    expect(describeRaw({ message: 'KPS_INTERNAL: x', code: 'P0001' }, 400, false).failure.kind).toBe('retryable')
  })

  it('401 setelah sesi disegarkan meminta login ulang', () => {
    expect(describeRaw({ message: 'JWT expired' }, 401, false).action.type).toBe('refresh_and_resend')
    expect(describeRaw({ message: 'JWT expired' }, 401, true).failure.kind).toBe('login')
  })

  it('galat tak dikenal punya pesan Indonesia dan boleh diulang', () => {
    const f = describeRaw({ message: 'aneh sekali' }, 418, false).failure
    expect(f.kind).toBe('unknown')
    expect(f.message).toMatch(/tidak dikenali/)
    expect(f.canRetry).toBe(true)
  })
})

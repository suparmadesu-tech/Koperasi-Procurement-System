import type { Role } from '../../lib/roles'
import type { OutcomeAction, SendError } from '../../lib/sync-errors'

export type ExportFormat = 'json' | 'csv'

// Tabel pada jawaban kps_export_workspace (DB Bagian 3, bagian 6).
export const EXPORT_TABLES = [
  'categories',
  'units',
  'products',
  'shopping_list_items',
  'shopping_sessions',
  'shopping_session_items',
] as const
export type ExportTable = (typeof EXPORT_TABLES)[number]

export const TABLE_LABEL: Record<ExportTable, string> = {
  categories: 'Kategori',
  units: 'Satuan',
  products: 'Barang katalog',
  shopping_list_items: 'Daftar kebutuhan',
  shopping_sessions: 'Sesi belanja',
  shopping_session_items: 'Barang sesi',
}

export const CSV_BOM = '\uFEFF'
export const JSON_MIME = 'application/json'
export const CSV_MIME = 'text/csv;charset=utf-8'

// Hanya Admin (FR-044). Server tetap menolak dengan KPS_FORBIDDEN.
export const canExport = (role: Role | null | undefined): boolean => role === 'admin'

export interface ParsedExport {
  // Jawaban server apa adanya; dipakai untuk berkas JSON.
  answer: Record<string, unknown>
  exportedAt: string
  tables: Record<ExportTable, unknown>
}

const isRecord = (v: unknown): v is Record<string, unknown> =>
  typeof v === 'object' && v !== null && !Array.isArray(v)

// Memeriksa bentuk jawaban; isi tabel tidak disentuh. null bila tidak sesuai kontrak.
export function parseExportResponse(raw: unknown, format: ExportFormat, workspaceId: string): ParsedExport | null {
  if (!isRecord(raw)) return null
  if (raw.format !== format || raw.workspace_id !== workspaceId) return null
  if (typeof raw.exported_at !== 'string') return null
  const tables = raw.tables
  if (!isRecord(tables)) return null
  for (const t of EXPORT_TABLES) {
    const v = tables[t]
    const ok = format === 'json' ? Array.isArray(v) : typeof v === 'string'
    if (!ok) return null
  }
  return { answer: raw, exportedAt: raw.exported_at, tables: tables as Record<ExportTable, unknown> }
}

// YYYYMMDD-HHmm, zona Asia/Jakarta. Waktu dari server; waktu perangkat hanya bila tidak terbaca.
export function exportStamp(iso: string | null | undefined, now: Date = new Date()): string {
  const parsed = iso ? new Date(iso) : now
  const d = Number.isNaN(parsed.getTime()) ? now : parsed
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Asia/Jakarta',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(d)
  const get = (t: string) => parts.find((p) => p.type === t)?.value ?? '00'
  return `${get('year')}${get('month')}${get('day')}-${get('hour')}${get('minute')}`
}

// HH.mm Asia/Jakarta, atau null bila waktu tidak terbaca.
export function formatExportedClock(iso: string): string | null {
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return null
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Asia/Jakarta',
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(d)
  const get = (t: string) => parts.find((p) => p.type === t)?.value ?? '00'
  return `${get('hour')}.${get('minute')}`
}

export interface ExportFile {
  fileName: string
  content: string
  mime: string
}

export const jsonFileName = (stamp: string): string => `kps-ekspor-${stamp}.json`
export const csvFileName = (table: ExportTable, stamp: string): string => `kps-${table}-${stamp}.csv`

// Satu berkas berisi jawaban utuh, tanpa BOM.
export function jsonFile(parsed: ParsedExport, stamp: string): ExportFile {
  return { fileName: jsonFileName(stamp), content: JSON.stringify(parsed.answer, null, 2), mime: JSON_MIME }
}

export interface CsvFile extends ExportFile {
  table: ExportTable
  label: string
}

// Satu berkas per tabel. Teks CSV dari server tidak diubah; hanya BOM UTF-8 di depannya.
export function csvFiles(parsed: ParsedExport, stamp: string): CsvFile[] {
  return EXPORT_TABLES.map((table) => ({
    table,
    label: TABLE_LABEL[table],
    fileName: csvFileName(table, stamp),
    content: CSV_BOM + String(parsed.tables[table]),
    mime: CSV_MIME,
  }))
}

// Kunci anti klik ganda; sinkron, jadi bekerja sebelum React sempat merender ulang.
export interface RunLock {
  tryAcquire: () => boolean
  release: () => void
}

export function createRunLock(): RunLock {
  let locked = false
  return {
    tryAcquire() {
      if (locked) return false
      locked = true
      return true
    },
    release() {
      locked = false
    },
  }
}

export type ExportFailureKind = 'offline' | 'forbidden' | 'invalid' | 'login' | 'retryable' | 'bad_response' | 'unknown'

// RPC hanya membaca, jadi mengulang selalu aman (canRetry).
export interface ExportFailure {
  kind: ExportFailureKind
  message: string
  canRetry: boolean
}

export const offlineFailure = (): ExportFailure => ({
  kind: 'offline',
  message: 'Ekspor memerlukan koneksi internet. Sambungkan perangkat, lalu coba lagi.',
  canRetry: true,
})

export const configFailure = (): ExportFailure => ({
  kind: 'unknown',
  message: 'Supabase belum dikonfigurasi, ekspor tidak dapat dijalankan.',
  canRetry: false,
})

export const badResponseFailure = (): ExportFailure => ({
  kind: 'bad_response',
  message: 'Jawaban server tidak sesuai bentuk yang diharapkan, jadi tidak ada berkas yang dibuat. Coba lagi.',
  canRetry: true,
})

const BUSY_STATUS = [502, 503, 504]

function isServerBusy(e: SendError): boolean {
  return (
    e.kpsCode === 'KPS_INTERNAL' ||
    /RETRYABLE/i.test(e.hint ?? '') ||
    e.sqlState === '40001' ||
    e.sqlState === '40P01' ||
    (e.httpStatus !== undefined && BUSY_STATUS.includes(e.httpStatus))
  )
}

// Pesan Indonesia dari hasil klasifikasi SYNC-020 (classifyOutcome).
export function describeExportFailure(error: SendError, action: OutcomeAction): ExportFailure {
  switch (action.type) {
    case 'fail_forbidden':
      return { kind: 'forbidden', message: 'Hanya Admin yang dapat mengekspor data.', canRetry: false }
    case 'fail_invalid':
      if (action.code === 'KPS_INVALID_INPUT') {
        return {
          kind: 'invalid',
          message: 'Format ekspor tidak valid. Muat ulang aplikasi, lalu coba lagi.',
          canRetry: false,
        }
      }
      return { kind: 'unknown', message: 'Ekspor ditolak server dengan galat yang tidak dikenali.', canRetry: false }
    case 'needs_login':
      return { kind: 'login', message: 'Sesi login berakhir. Masuk kembali, lalu coba lagi.', canRetry: false }
    case 'retry':
      if (error.network) {
        return {
          kind: 'retryable',
          message: 'Koneksi terputus saat mengekspor. Ekspor hanya membaca data, jadi tidak ada yang berubah. Coba lagi.',
          canRetry: true,
        }
      }
      if (isServerBusy(error)) {
        return { kind: 'retryable', message: 'Server belum dapat memproses ekspor. Coba lagi beberapa saat.', canRetry: true }
      }
      return {
        kind: 'unknown',
        message: 'Ekspor gagal karena galat yang tidak dikenali. Coba lagi; bila terulang, hubungi pemilik proyek.',
        canRetry: true,
      }
    default:
      return { kind: 'unknown', message: 'Ekspor gagal karena galat yang tidak dikenali. Coba lagi.', canRetry: true }
  }
}

#!/usr/bin/env bash
# Tahap 5B: ekspor data Admin (FR-044) dan nama pengguna di detail riwayat (FR-041).
# Jalankan dari akar repo.
set -euo pipefail

die() { echo "BERHENTI: $*" >&2; exit 1; }

# ---------- PREFLIGHT (tidak mengubah apa pun) ----------
command -v node >/dev/null 2>&1 || die "node tidak ditemukan"
command -v python3 >/dev/null 2>&1 || die "python3 tidak ditemukan"
[ -f package.json ] || die "jalankan dari akar repo (package.json tidak ada)"
[ -d src ] || die "folder src tidak ada"
grep -q '"vitest"' package.json || die "vitest tidak ada di package.json"

chk() { # berkas, regex ERE, label
  [ -f "$1" ] || die "berkas tidak ada: $1"
  grep -qE "$2" "$1" || die "tanda tangan tidak cocok di $1: $3"
}

chk src/features/riwayat/historyView.ts 'export function buildHistoryDetail\(' 'buildHistoryDetail'
chk src/features/riwayat/historyView.ts 'names: Record<string, string> = \{\}' 'parameter names buildHistoryDetail'
chk src/features/riwayat/historyStore.ts 'export async function fetchSessionDetail' 'fetchSessionDetail'
chk src/features/riwayat/useHistory.ts 'export function useHistoryDetail\(workspaceId: string, sessionId: string \| null\)' 'useHistoryDetail'
chk src/features/riwayat/RiwayatDetail.tsx 'export function RiwayatDetail' 'RiwayatDetail'
chk src/lib/sync-errors.ts 'export function normalizeSendError\(input: unknown, httpStatus\?: number\): SendError' 'normalizeSendError'
chk src/lib/sync-errors.ts 'export function classifyOutcome\(result: SendResult, ctx: ClassifyContext\): OutcomeAction' 'classifyOutcome'
chk src/lib/sync-errors.ts 'export type SendError' 'SendError'
chk src/lib/sync-errors.ts 'export type OutcomeAction' 'OutcomeAction'
chk src/features/belanja/rpcDeps.ts 'export const sbClient' 'sbClient'
chk src/features/belanja/rpcDeps.ts 'export async function refreshSupabaseSession\(\): Promise<boolean>' 'refreshSupabaseSession'
chk src/features/katalog/catalogStore.ts 'export const isOnline' 'isOnline'
chk src/lib/roles.ts "export type Role = 'admin' \| 'member'" 'Role'
chk src/auth/AuthProvider.tsx 'export function useAuth\(\): AuthApi' 'useAuth'
chk src/auth/AuthProvider.tsx "role: Role;" 'state.role'
chk src/components/ui.ts 'export const btnPrimary' 'btnPrimary'
chk src/components/ui.ts 'export const btnSecondary' 'btnSecondary'
chk src/features/katalog/AdminView.tsx "import \{ useOnline \} from './useOnline'" 'import useOnline di AdminView'
UO=$(find src/features/katalog -maxdepth 1 -name 'useOnline.*' | head -n1)
[ -n "$UO" ] || die "useOnline tidak ditemukan di src/features/katalog"
grep -qE 'export (function|const) useOnline' "$UO" || die "useOnline tidak diekspor di $UO"

NEW_FILES="
src/features/ekspor/exportLogic.ts
src/features/ekspor/exportLogic.test.ts
src/features/ekspor/exportApi.ts
src/features/ekspor/download.ts
src/features/ekspor/useExport.ts
src/features/ekspor/ExportPanel.tsx
src/features/riwayat/historyNames.test.ts
"
for f in $NEW_FILES; do
  [ ! -e "$f" ] || die "sudah ada, tidak ditimpa: $f"
done

PATCHER="$(mktemp)"
trap 'rm -f "$PATCHER"' EXIT
cat > "$PATCHER" <<'KPS_PY'
import os, sys

mode = sys.argv[1]

APPEND_VIEW = """
// Nama pengguna dari tabel profiles (FR-041). Baris tanpa nama dibuang: tampilan memakai
// teks cadangan, tidak menebak nama.
export function buildNameMap(rows: unknown): Record<string, string> {
  const out: Record<string, string> = {}
  if (!Array.isArray(rows)) return out
  for (const r of rows) {
    if (typeof r !== 'object' || r === null) continue
    const { id, full_name: fullName } = r as { id?: unknown; full_name?: unknown }
    if (typeof id !== 'string' || typeof fullName !== 'string') continue
    const name = fullName.trim()
    if (name !== '') out[id] = name
  }
  return out
}

// ID pengguna yang namanya perlu dicari untuk satu sesi.
export function nameIds(session: SessionRow): string[] {
  const ids = [session.started_by, session.ended_by].filter((v): v is string => v !== null)
  return Array.from(new Set(ids))
}
"""

APPEND_STORE = """
// Nama pengguna untuk detail riwayat (FR-041). Galat baca atau baris yang disaring RLS
// bukan galat memuat riwayat: hasilnya kosong dan tampilan memakai teks cadangan.
export async function fetchProfileNames(ids: string[]): Promise<Record<string, string>> {
  if (ids.length === 0) return {}
  try {
    const { data, error } = await sb.from('profiles').select('id, full_name').in('id', ids)
    if (error) return {}
    return buildNameMap(data)
  } catch {
    return {}
  }
}
"""

R = 'replace'
A = 'append'
PATCHES = [
  ('src/features/riwayat/historyView.ts', A, 'export function buildNameMap', APPEND_VIEW),
  ('src/features/riwayat/historyStore.ts', R,
   "import { HISTORY_PAGE_SIZE } from './historyView'",
   "import { HISTORY_PAGE_SIZE, buildNameMap } from './historyView'"),
  ('src/features/riwayat/historyStore.ts', A, 'export async function fetchProfileNames', APPEND_STORE),
  ('src/features/riwayat/useHistory.ts', R,
   "import { fetchHistoryPage, fetchSessionDetail } from './historyStore'",
   "import { fetchHistoryPage, fetchProfileNames, fetchSessionDetail } from './historyStore'"),
  ('src/features/riwayat/useHistory.ts', R,
   "import { mergePages, splitPage } from './historyView'",
   "import { mergePages, nameIds, splitPage } from './historyView'"),
  ('src/features/riwayat/useHistory.ts', R,
   """  const [sync, setSync] = useState<SyncState>(INITIAL)
  const gen = useRef(0)

  const reload = useCallback(async () => {
    const my = ++gen.current
    if (sessionId === null) return""",
   """  const [sync, setSync] = useState<SyncState>(INITIAL)
  const [names, setNames] = useState<Record<string, string>>({})
  const gen = useRef(0)

  const reload = useCallback(async () => {
    const my = ++gen.current
    if (sessionId === null) return"""),
  ('src/features/riwayat/useHistory.ts', R,
   """      setData(result)
      setSync({ status: 'ok', lastSyncedAt: new Date().toISOString(), error: null })
""",
   """      setData(result)
      setSync({ status: 'ok', lastSyncedAt: new Date().toISOString(), error: null })
      if (result.session) {
        // Nama menyusul tanpa memengaruhi status memuat riwayat.
        void fetchProfileNames(nameIds(result.session)).then((map) => {
          if (my === gen.current) setNames(map)
        })
      }
"""),
  ('src/features/riwayat/useHistory.ts', R,
   "  return { session: data.session, items: data.items, sync, reload }",
   "  return { session: data.session, items: data.items, names, sync, reload }"),
  ('src/features/riwayat/RiwayatDetail.tsx', R,
   "  const { session, items, sync, reload } = useHistoryDetail(workspaceId, valid ? sessionId : null)",
   "  const { session, items, names, sync, reload } = useHistoryDetail(workspaceId, valid ? sessionId : null)"),
  ('src/features/riwayat/RiwayatDetail.tsx', R,
   "  const view = useMemo(() => buildHistoryDetail(session, items), [session, items])",
   "  const view = useMemo(() => buildHistoryDetail(session, items, names), [session, items, names])"),
  ('src/features/katalog/AdminView.tsx', R,
   "import { useOnline } from './useOnline'",
   "import { useOnline } from './useOnline'\nimport { ExportPanel } from '../ekspor/ExportPanel'"),
  ('src/features/katalog/AdminView.tsx', R,
   """          <TaxonomyAdmin kind="unit" workspaceId={workspaceId} rows={data.units} online={online} />
        )}
      </div>
""",
   """          <TaxonomyAdmin kind="unit" workspaceId={workspaceId} rows={data.units} online={online} />
        )}
      </div>

      <ExportPanel workspaceId={workspaceId} />
"""),
]

texts = {}
for path, op, a, b in PATCHES:
    if path not in texts:
        if not os.path.isfile(path):
            sys.exit('BERHENTI: berkas tidak ada: ' + path)
        with open(path, encoding='utf-8', newline='') as f:
            t = f.read()
        if '\r' in t:
            sys.exit('BERHENTI: ' + path + ' memakai CRLF; patch dihentikan agar tidak merusak baris')
        texts[path] = t
    t = texts[path]
    if op == 'replace':
        n = t.count(a)
        if n != 1:
            sys.exit('BERHENTI: pola di %s harus cocok tepat 1x, ditemukan %d:\n%s' % (path, n, a))
        texts[path] = t.replace(a, b, 1)
    else:
        if a in t:
            sys.exit('BERHENTI: %s sudah memuat %s' % (path, a))
        if not t.endswith('\n'):
            t += '\n'
        texts[path] = t + b

if mode == 'apply':
    for path, t in texts.items():
        with open(path + '.tmp', 'w', encoding='utf-8', newline='') as f:
            f.write(t)
        os.replace(path + '.tmp', path)
        print('dipatch: ' + path)
else:
    print('Pola patch cocok semuanya (%d operasi pada %d berkas).' % (len(PATCHES), len(texts)))
KPS_PY
python3 "$PATCHER" check
echo "Preflight lolos."

# ---------- TULIS BERKAS BARU ----------
mkdir -p src/features/ekspor
put() { cat > "$1"; echo "dibuat: $1"; }

put src/features/ekspor/exportLogic.ts <<'KPS_EOF'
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
KPS_EOF

put src/features/ekspor/exportLogic.test.ts <<'KPS_EOF'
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
KPS_EOF

put src/features/ekspor/exportApi.ts <<'KPS_EOF'
import { classifyOutcome, normalizeSendError, type SendError } from '../../lib/sync-errors'
import { refreshSupabaseSession, sbClient } from '../belanja/rpcDeps'
import { isOnline } from '../katalog/catalogStore'
import {
  badResponseFailure,
  configFailure,
  describeExportFailure,
  offlineFailure,
  parseExportResponse,
  type ExportFailure,
  type ExportFormat,
  type ParsedExport,
} from './exportLogic'

export type ExportOutcome = { ok: true; answer: ParsedExport } | { ok: false; failure: ExportFailure }

// kps_export_workspace tidak memakai p_op_id dan tidak lewat kps_apply_op. Hanya membaca, jadi aman diulang.
// Klasifikasi galat memakai classifyOutcome (SYNC-020): otorisasi atau token disegarkan sekali.
export async function callExport(workspaceId: string, format: ExportFormat): Promise<ExportOutcome> {
  if (!sbClient) return { ok: false, failure: configFailure() }
  if (!isOnline()) return { ok: false, failure: offlineFailure() }

  let refreshed = false
  for (;;) {
    let err: SendError = {}
    try {
      const { data, error, status } = await sbClient.rpc('kps_export_workspace', {
        p_workspace_id: workspaceId,
        p_format: format,
      })
      if (!error) {
        const answer = parseExportResponse(data, format, workspaceId)
        return answer ? { ok: true, answer } : { ok: false, failure: badResponseFailure() }
      }
      err = normalizeSendError(error, status)
    } catch (e) {
      err = normalizeSendError(e)
    }
    const action = classifyOutcome({ kind: 'error', error: err }, { sessionRefreshed: refreshed })
    if (action.type === 'refresh_and_resend') {
      refreshed = true
      await refreshSupabaseSession()
      continue
    }
    return { ok: false, failure: describeExportFailure(err, action) }
  }
}
KPS_EOF

put src/features/ekspor/download.ts <<'KPS_EOF'
// Unduh lewat Blob dan tautan sementara. Dipanggil dari ketukan pengguna agar tidak diblokir
// peramban. URL dibebaskan setelah jeda supaya unduhan sempat dimulai (iOS Safari).
const REVOKE_AFTER_MS = 60_000

export function downloadTextFile(fileName: string, content: string, mime: string): void {
  const blob = new Blob([content], { type: mime })
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = fileName
  a.rel = 'noopener'
  a.hidden = true
  document.body.appendChild(a)
  a.click()
  a.remove()
  window.setTimeout(() => URL.revokeObjectURL(url), REVOKE_AFTER_MS)
}
KPS_EOF

put src/features/ekspor/useExport.ts <<'KPS_EOF'
import { useCallback, useEffect, useRef, useState } from 'react'
import { callExport } from './exportApi'
import { createRunLock, type ExportFailure, type ExportFormat, type ParsedExport, type RunLock } from './exportLogic'

// Data ekspor hanya di memori komponen: tidak ke Dexie dan tidak ke localStorage.
export type ExportState =
  | { phase: 'idle' }
  | { phase: 'loading'; format: ExportFormat }
  | { phase: 'done'; format: ExportFormat; answer: ParsedExport }
  | { phase: 'error'; format: ExportFormat; failure: ExportFailure }

export function useExport(workspaceId: string) {
  const [state, setState] = useState<ExportState>({ phase: 'idle' })
  const lockRef = useRef<RunLock | null>(null)
  if (lockRef.current === null) lockRef.current = createRunLock()
  const alive = useRef(true)

  useEffect(() => {
    alive.current = true
    return () => {
      alive.current = false
    }
  }, [])

  const run = useCallback(
    async (format: ExportFormat) => {
      const lock = lockRef.current
      if (!lock || !lock.tryAcquire()) return
      setState({ phase: 'loading', format })
      try {
        const outcome = await callExport(workspaceId, format)
        if (!alive.current) return
        setState(
          outcome.ok
            ? { phase: 'done', format, answer: outcome.answer }
            : { phase: 'error', format, failure: outcome.failure },
        )
      } finally {
        lock.release()
      }
    },
    [workspaceId],
  )

  return { state, run }
}
KPS_EOF

put src/features/ekspor/ExportPanel.tsx <<'KPS_EOF'
import { useState } from 'react'
import { useAuth } from '../../auth/AuthProvider'
import { btnPrimary, btnSecondary } from '../../components/ui'
import { useOnline } from '../katalog/useOnline'
import { downloadTextFile } from './download'
import { canExport, csvFiles, exportStamp, formatExportedClock, jsonFile, type ExportFile } from './exportLogic'
import { useExport } from './useExport'

// Kontrol ekspor hanya untuk Admin; Anggota tidak melihat apa pun (FR-044).
export function ExportPanel({ workspaceId }: { workspaceId: string }) {
  const { state } = useAuth()
  if (state.status !== 'ready' || !canExport(state.role)) return null
  return <ExportBody workspaceId={workspaceId} />
}

function ExportBody({ workspaceId }: { workspaceId: string }) {
  const online = useOnline()
  const { state, run } = useExport(workspaceId)
  const [saveError, setSaveError] = useState<string | null>(null)
  const loading = state.phase === 'loading'

  const save = (file: ExportFile) => {
    try {
      downloadTextFile(file.fileName, file.content, file.mime)
      setSaveError(null)
    } catch {
      setSaveError('Berkas tidak dapat diunduh di perangkat ini.')
    }
  }

  return (
    <section aria-labelledby="ekspor-judul" className="mt-8 space-y-3 rounded-md bg-white p-4 ring-1 ring-black/20">
      <h2 id="ekspor-judul" className="font-semibold">
        Ekspor data
      </h2>
      <p className="text-sm">
        Cadangan data workspace dari server: katalog, kategori, satuan, daftar kebutuhan, sesi, dan barang sesi.
        Berkas foto tidak ikut diekspor. Sesi yang dibatalkan ikut dengan statusnya, dan barang sesi yang dihapus
        pengguna ikut dengan nilai deleted_at.
      </p>
      {!online ? (
        <p role="status" className="text-sm">
          Offline. Ekspor memerlukan koneksi internet.
        </p>
      ) : null}

      <div className="flex flex-col gap-3">
        <button
          type="button"
          className={btnSecondary}
          disabled={!online || loading}
          aria-busy={loading && state.format === 'json'}
          onClick={() => void run('json')}
        >
          Ekspor JSON (satu berkas)
        </button>
        <button
          type="button"
          className={btnSecondary}
          disabled={!online || loading}
          aria-busy={loading && state.format === 'csv'}
          onClick={() => void run('csv')}
        >
          Ekspor CSV (satu berkas per tabel)
        </button>
      </div>

      <div role="status" aria-live="polite" className="min-h-5 text-sm">
        {loading ? 'Mengekspor dari server...' : null}
      </div>

      {state.phase === 'error' ? (
        <div role="alert" className="space-y-3 text-sm">
          <p>{state.failure.message}</p>
          {state.failure.canRetry ? (
            <button
              type="button"
              className={btnSecondary}
              disabled={!online || loading}
              onClick={() => void run(state.format)}
            >
              Coba lagi
            </button>
          ) : null}
        </div>
      ) : null}

      {state.phase === 'done' ? <ExportDone state={state} onSave={save} /> : null}

      {saveError ? (
        <p role="alert" className="text-sm">
          {saveError}
        </p>
      ) : null}
    </section>
  )
}

function ExportDone({
  state,
  onSave,
}: {
  state: Extract<ReturnType<typeof useExport>['state'], { phase: 'done' }>
  onSave: (file: ExportFile) => void
}) {
  const stamp = exportStamp(state.answer.exportedAt)
  const clock = formatExportedClock(state.answer.exportedAt)
  return (
    <div className="space-y-3">
      <p className="text-sm">{clock ? `Diekspor dari server pukul ${clock} WIB.` : 'Diekspor dari server.'}</p>
      {state.format === 'json' ? (
        (() => {
          const file = jsonFile(state.answer, stamp)
          return (
            <div className="space-y-1">
              <button type="button" className={btnPrimary} onClick={() => onSave(file)}>
                Unduh berkas JSON
              </button>
              <p className="break-all text-xs text-ink/75">{file.fileName}</p>
            </div>
          )
        })()
      ) : (
        <ul aria-label="Berkas CSV per tabel" className="space-y-3">
          {csvFiles(state.answer, stamp).map((f) => (
            <li key={f.table} className="space-y-1">
              <button type="button" className={`${btnSecondary} w-full`} onClick={() => onSave(f)}>
                Unduh {f.label} (CSV)
              </button>
              <p className="break-all text-xs text-ink/75">{f.fileName}</p>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}
KPS_EOF

put src/features/riwayat/historyNames.test.ts <<'KPS_EOF'
import { describe, expect, it } from 'vitest'
import type { SessionRow } from '../belanja/types'
import { buildHistoryDetail, buildNameMap, nameIds } from './historyView'

function session(p: Partial<SessionRow> = {}): SessionRow {
  return {
    id: '00000000-0000-4000-8000-00000000000a',
    workspace_id: 'w',
    status: 'completed',
    started_by: 'u1',
    started_at: '2026-11-01T01:00:00Z',
    ended_by: 'u2',
    ended_at: '2026-11-01T03:00:00Z',
    total_estimate: '1000',
    unpriced_items_at_start: 0,
    total_actual: '800',
    unpriced_items_purchased: 0,
    created_at: '2026-11-01T01:00:00Z',
    updated_at: '2026-11-01T03:00:00Z',
    ...p,
  }
}

describe('buildNameMap', () => {
  it('memangkas nama dan membuang baris tanpa nama atau bentuk salah', () => {
    const map = buildNameMap([
      { id: 'u1', full_name: '  Sari  ' },
      { id: 'u2', full_name: '   ' },
      { id: 'u3', full_name: null },
      { id: 4, full_name: 'Angka' },
      { full_name: 'Tanpa id' },
      null,
      'teks',
    ])
    expect(map).toEqual({ u1: 'Sari' })
  })

  it('bukan larik menghasilkan peta kosong', () => {
    expect(buildNameMap(null)).toEqual({})
    expect(buildNameMap(undefined)).toEqual({})
    expect(buildNameMap({ id: 'u1', full_name: 'X' })).toEqual({})
  })
})

describe('nameIds', () => {
  it('ID unik tanpa null', () => {
    expect(nameIds(session({ started_by: 'u1', ended_by: 'u1' }))).toEqual(['u1'])
    expect(nameIds(session({ started_by: null, ended_by: 'u2' }))).toEqual(['u2'])
    expect(nameIds(session({ started_by: null, ended_by: null }))).toEqual([])
  })
})

describe('fallback nama pengguna di detail', () => {
  it('baris profil tidak terbaca (peta kosong): nama kosong, tidak ditebak', () => {
    const v = buildHistoryDetail(session(), [], buildNameMap([]))!
    expect(v.startedByName).toBeNull()
    expect(v.endedByName).toBeNull()
  })

  it('nama kosong atau hanya spasi dianggap tidak tersedia', () => {
    const v = buildHistoryDetail(session(), [], buildNameMap([{ id: 'u1', full_name: ' ' }]))!
    expect(v.startedByName).toBeNull()
  })

  it('satu nama terbaca, satu tidak', () => {
    const v = buildHistoryDetail(session(), [], buildNameMap([{ id: 'u2', full_name: 'Budi' }]))!
    expect(v.startedByName).toBeNull()
    expect(v.endedByName).toBe('Budi')
  })
})
KPS_EOF

# ---------- PATCH (cocok tepat 1x; sudah diperiksa di preflight) ----------
python3 "$PATCHER" apply

# ---------- VERIFIKASI ----------
echo "--- tsc ---"
npx tsc --noEmit -p .
echo "--- vitest ---"
npx vitest run
echo "SELESAI: Tahap 5B. Tempel keluaran tsc dan vitest ke chat."

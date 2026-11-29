#!/usr/bin/env bash
# KPS Tahap 4, Bagian 3D: ubah jumlah kebutuhan, hapus barang, dan foto susulan,
# khusus barang yang ditambahkan langsung ke sesi (source_item_id kosong). Tahap 5 dst. bukan bagian ini.
set -euo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

fail() { echo "BERHENTI: $1" >&2; exit 1; }

B=src/features/belanja
D=src/features/daftar

# --- Pemeriksaan awal (tidak mengubah apa pun) ---
command -v python3 >/dev/null || fail "python3 tidak ditemukan"
command -v node >/dev/null || fail "node tidak ditemukan"
[ -f package.json ] || fail "jalankan dari root repo (package.json tidak ada)"

for f in src/components/ConfirmDialog.tsx src/components/ui.ts src/features/katalog/catalogStore.ts \
  "$D/attemptRunner.ts" "$D/submitCore.ts" "$D/types.ts" "$D/TextField.tsx" "$D/validation.ts" "$D/format.ts" \
  "$D/pendingPhotos.ts" "$D/photoFlow.ts" "$D/photoDeps.ts" \
  "$B/ActiveSession.tsx" "$B/EditableSessionItemCard.tsx" "$B/SessionItemCard.tsx" "$B/sessionView.ts" \
  "$B/itemOps.ts" "$B/useChecklist.ts" "$B/sessionPayloads.ts" "$B/sessionValidation.ts" \
  "$B/sessionErrors.ts" "$B/sessionErrors3c.test.ts" "$B/sessionRpc.ts" "$B/submitSessionOp.ts" "$B/types.ts"; do
  [ -f "$f" ] || fail "berkas tidak ada: $f"
done
for f in photoAttach.ts photoAttach.test.ts directForms.ts directForms.test.ts directItems.test.ts \
  useDirectItems.ts DirectItemControls.tsx; do
  [ ! -e "$B/$f" ] || fail "$B/$f sudah ada; tidak ditimpa"
done
! grep -qF 'manual: boolean' "$B/sessionView.ts" || fail "$B/sessionView.ts sudah memuat manual"
! grep -qF 'DirectItemControls' "$B/EditableSessionItemCard.tsx" || fail "EditableSessionItemCard.tsx sudah memuat DirectItemControls"
! grep -qF 'useDirectItems' "$B/ActiveSession.tsx" || fail "ActiveSession.tsx sudah memuat useDirectItems"
! grep -qF 'session_delete_item' "$B/itemOps.ts" || fail "itemOps.ts sudah memuat session_delete_item"

# Tanda tangan ekspor yang dipakai (bukan hanya keberadaan nama).
python3 - <<'PY'
import re, sys

def read(p):
    return open(p, encoding="utf-8").read()

CHECKS = [
  ("src/features/daftar/attemptRunner.ts", r"export function createAttemptRunner<T extends string = string>\(submit: Submit<T>, newId: \(\) => string\)"),
  ("src/features/daftar/types.ts", r"export type ListOpResult\s*=\s*\|\s*\{ ok: true; opId: string; data: Record<string, unknown>; replayed: boolean \}\s*\|\s*\{ ok: false; opId: string; code: string; message: string; retryable: boolean \}"),
  ("src/features/daftar/TextField.tsx", r"export function TextField\(\{[^}]*\}: \{\s*id: string\s*label: string\s*value: string\s*onChange: \(v: string\) => void\s*error\?: string \| undefined\s*hint\?: string \| undefined\s*inputMode\?: 'text' \| 'decimal' \| 'numeric' \| undefined\s*multiline\?: boolean \| undefined\s*readOnly\?: boolean \| undefined"),
  ("src/features/daftar/validation.ts", r"export type QuantityResult = \{ ok: true; value: string \} \| \{ ok: false; message: string \}"),
  ("src/features/daftar/validation.ts", r"export function parseQuantityInput\(text: string, opts: \{ allowFraction: boolean \}\): QuantityResult"),
  ("src/features/daftar/format.ts", r"export function formatQuantity\(q: string\): string"),
  ("src/features/daftar/pendingPhotos.ts", r"export interface PendingPhoto \{\s*blob: Blob\s*mime: string\s*\}"),
  ("src/features/daftar/pendingPhotos.ts", r"export function setPendingPhoto\(itemId: string, photo: PendingPhoto\): void"),
  ("src/features/daftar/pendingPhotos.ts", r"export function clearPendingPhoto\(itemId: string\): void"),
  ("src/features/daftar/pendingPhotos.ts", r"export function usePendingPhoto\(itemId: string\): PendingPhoto \| undefined"),
  ("src/features/daftar/photoFlow.ts", r"export interface PhotoFlowDeps \{"),
  ("src/features/daftar/photoFlow.ts", r"export type PhotoPrep\s*=\s*\|\s*\{ kind: 'none' \}\s*\|\s*\{ kind: 'ready'; path: string; blob: Blob; mime: string \}\s*\|\s*\{ kind: 'upload_failed'; blob: Blob; mime: string; message: string \}\s*\|\s*\{ kind: 'invalid'; message: string \}"),
  ("src/features/daftar/photoFlow.ts", r"export async function preparePhoto\(deps: PhotoFlowDeps, workspaceId: string, file: File \| null\): Promise<PhotoPrep>"),
  ("src/features/daftar/photoFlow.ts", r"export async function uploadPrepared\(\s*deps: PhotoFlowDeps,\s*workspaceId: string,\s*blob: Blob,\s*mime: string,\s*\): Promise<PhotoPrep>"),
  ("src/features/daftar/photoDeps.ts", r"export const photoDeps: PhotoFlowDeps"),
  ("src/features/katalog/catalogStore.ts", r"export const isOnline"),
  ("src/components/ui.ts", r"export const btnPrimary"),
  ("src/components/ui.ts", r"export const btnSecondary"),
  ("src/components/ConfirmDialog.tsx", r"export default function ConfirmDialog\(props: Props\)"),
  ("src/components/ConfirmDialog.tsx", r"open: boolean;\s*title: string;\s*message: string;\s*confirmLabel: string;\s*cancelLabel: string;\s*onConfirm: \(\) => void;\s*onCancel: \(\) => void;"),
  ("src/components/ConfirmDialog.tsx", r"const titleId = useId\(\);"),
  ("src/features/belanja/itemOps.ts", r"export type SessionSubmit = \("),
  ("src/features/belanja/itemOps.ts", r"export type ItemOpType = 'session_set_status' \| 'session_set_quantity_actual' \| 'session_set_price_actual'"),
  ("src/features/belanja/itemOps.ts", r"export type RunOutcome = \{ status: 'ignored' \} \| \{ status: 'ok' \} \| \{ status: 'failed'; failure: ItemFailure \}"),
  ("src/features/belanja/itemOps.ts", r"async function run\(\s*itemId: string,\s*type: ItemOpType,\s*payload: Record<string, unknown>,\s*okText: string,\s*\): Promise<RunOutcome>"),
  ("src/features/belanja/itemOps.ts", r"async function retry\(itemId: string\): Promise<RunOutcome>"),
  ("src/features/belanja/itemOps.ts", r"function dismiss\(itemId: string\): void"),
  ("src/features/belanja/itemOps.ts", r"getItem: \(itemId: string\): ItemOpState"),
  ("src/features/belanja/itemOps.ts", r"export type ItemOps = ReturnType<typeof createItemOps>"),
  ("src/features/belanja/itemOps.ts", r"export function createItemOps\(cfg: ItemOpsConfig\)"),
  ("src/features/belanja/useChecklist.ts", r"return \{ items: createItemOps\(common\), bulk: createBulkBatch\(common\) \}"),
  ("src/features/belanja/useChecklist.ts", r"export type Checklist = ReturnType<typeof useChecklist>"),
  ("src/features/belanja/sessionPayloads.ts", r"export const setQuantityNeededPayload = \(itemId: string, quantity: string\): Payload =>"),
  ("src/features/belanja/sessionPayloads.ts", r"export const deleteItemPayload = \(itemId: string\): Payload =>"),
  ("src/features/belanja/sessionPayloads.ts", r"export const setSessionPhotoPayload = \(itemId: string, photoPath: string\): Payload =>"),
  ("src/features/belanja/sessionValidation.ts", r"export \{ parseQuantityInput as parseNeededQuantityInput \} from '\.\./daftar/validation'"),
  ("src/features/belanja/sessionRpc.ts", r"export type ApplyOp\s*=[^;]*'session_delete_item'[^;]*'session_set_photo'|export type ApplyOp\s*=\s*\|\s*'session_add_manual'\s*\|\s*'session_set_status'\s*\|\s*'session_set_quantity_actual'\s*\|\s*'session_set_price_actual'\s*\|\s*'session_set_quantity_needed'\s*\|\s*'session_delete_item'\s*\|\s*'session_set_photo'"),
  ("src/features/belanja/submitSessionOp.ts", r"export function submitSessionOp\(\s*workspaceId: string,\s*opType: SessionOpType,\s*payload: Record<string, unknown>,\s*options: SubmitOptions = \{\},?\s*\): Promise<SessionOpResult>"),
  ("src/features/belanja/sessionView.ts", r"export interface SessionItemView \{[^}]*photoPath: string \| null[^}]*direct: boolean[^}]*allowFraction: boolean\s*\}"),
  ("src/features/belanja/types.ts", r"product_id: string \| null"),
  ("src/features/belanja/EditableSessionItemCard.tsx", r"export function EditableSessionItemCard\(\{\s*item,\s*photoUrl,\s*checklist,\s*online,\s*\}: \{\s*item: SessionItemView\s*photoUrl: string \| undefined\s*checklist: Checklist\s*online: boolean\s*\}\)"),
  ("src/features/belanja/ActiveSession.tsx", r"export function ActiveSession\(\{\s*view,\s*photoUrls,\s*workspaceId,\s*sessionId,\s*items,\s*\}: \{\s*view: ActiveView\s*photoUrls: Record<string, string>\s*workspaceId: string\s*sessionId: string\s*items: SessionItemRow\[\]\s*\}\)"),
]

bad = []
for path, rx in CHECKS:
    if not re.search(rx, read(path)):
        bad.append("%s: tanda tangan tidak cocok: %s" % (path, rx))
if bad:
    sys.exit("BERHENTI:\n  " + "\n  ".join(bad))
PY

# Semua patch dicek dulu (tanpa menulis); diterapkan setelah berkas baru siap.
PATCHPY="$(mktemp)"
cat > "$PATCHPY" <<'PY'
import sys
check = len(sys.argv) > 1 and sys.argv[1] == "--check"
B = "src/features/belanja/"

EDITS = {
  B + "sessionView.ts": [
    ("  allowFraction: boolean",
     "  allowFraction: boolean\n  // Barang manual (tanpa produk katalog): hanya barang ini yang dapat diberi foto susulan (T-F).\n  manual: boolean"),
    ("    allowFraction: i.allow_fraction_snapshot,",
     "    allowFraction: i.allow_fraction_snapshot,\n    manual: i.product_id === null,"),
  ],
  B + "itemOps.ts": [
    ("export type ItemOpType = 'session_set_status' | 'session_set_quantity_actual' | 'session_set_price_actual'",
     "export type ItemOpType =\n  | 'session_set_status'\n  | 'session_set_quantity_actual'\n  | 'session_set_price_actual'\n  | 'session_set_quantity_needed'\n  | 'session_delete_item'\n  | 'session_set_photo'"),
  ],
  B + "ActiveSession.tsx": [
    ("import { useChecklist } from './useChecklist'",
     "import { useChecklist } from './useChecklist'\nimport { useDirectItems } from './useDirectItems'"),
    ("  const checklist = useChecklist(workspaceId)",
     "  const checklist = useChecklist(workspaceId)\n  const direct = useDirectItems(workspaceId, checklist)"),
    ("                  checklist={checklist}",
     "                  checklist={checklist}\n                  direct={direct}"),
  ],
  B + "EditableSessionItemCard.tsx": [
    ("import type { Checklist } from './useChecklist'",
     "import { DirectItemControls } from './DirectItemControls'\nimport type { Checklist } from './useChecklist'\nimport type { DirectItems } from './useDirectItems'"),
    ("  checklist: Checklist",
     "  checklist: Checklist\n  direct: DirectItems"),
    ("  checklist,",
     "  checklist,\n  direct,"),
    ("  const bulkState = useSyncExternalStore(bulk.subscribe, bulk.getState, bulk.getState)",
     "  const bulkState = useSyncExternalStore(bulk.subscribe, bulk.getState, bulk.getState)\n  const photo = useSyncExternalStore(\n    direct.subscribe,\n    () => direct.getPhoto(item.id),\n    () => direct.getPhoto(item.id),\n  )"),
    ("  const blocked = busy || awaitingRetry || bulkHolds || !online",
     "  const blocked = busy || awaitingRetry || bulkHolds || !online || photo.phase === 'uploading'"),
    ("    const out = await itemOps.retry(item.id)",
     "    const out = await direct.retry(item.id)"),
    ("      <ItemFailure op={op} online={online} onRetry={() => void retry()} onDismiss={() => itemOps.dismiss(item.id)} />",
     "      {item.direct ? (\n        <DirectItemControls item={item} checklist={checklist} direct={direct} online={online} />\n      ) : null}\n\n      <ItemFailure op={op} online={online} onRetry={() => void retry()} onDismiss={() => direct.dismiss(item.id)} />"),
  ],
  # Pesan foto harus benar untuk dua konteks: menambah barang manual dan memasang foto susulan.
  B + "sessionErrors.ts": [
    ("  KPS_PHOTO_NOT_FOUND: 'Berkas foto belum ada di penyimpanan, jadi barang belum ditambahkan. Coba lagi atau tambahkan tanpa foto.',",
     "  KPS_PHOTO_NOT_FOUND: 'Berkas foto belum ada di penyimpanan, jadi foto tidak terpasang. Unggah ulang fotonya.',"),
    ("  KPS_INVALID_PHOTO_PATH: 'Lokasi foto tidak valid, jadi barang belum ditambahkan. Coba lagi atau tambahkan tanpa foto.',",
     "  KPS_INVALID_PHOTO_PATH: 'Lokasi foto tidak valid, jadi foto tidak terpasang. Unggah ulang fotonya.',"),
  ],
  B + "sessionErrors3c.test.ts": [
    ("      KPS_PHOTO_NOT_FOUND: 'belum ditambahkan',",
     "      KPS_PHOTO_NOT_FOUND: 'foto tidak terpasang',"),
    ("    expect(sessionMessageForCode('KPS_PHOTO_NOT_FOUND')).toContain('belum ditambahkan')",
     "    expect(sessionMessageForCode('KPS_PHOTO_NOT_FOUND')).toContain('foto tidak terpasang')"),
    ("    expect(sessionMessageForCode('KPS_INVALID_PHOTO_PATH')).toContain('belum ditambahkan')",
     "    expect(sessionMessageForCode('KPS_INVALID_PHOTO_PATH')).toContain('foto tidak terpasang')"),
  ],
}

for path, edits in EDITS.items():
    s = open(path, encoding="utf-8").read()
    for old, new in edits:
        n = s.count(old)
        if n != 1:
            sys.exit("BERHENTI: %s: pola cocok %d kali (harus 1): %r" % (path, n, old))
        s = s.replace(old, new)
    if not check:
        open(path, "w", encoding="utf-8").write(s)
PY
python3 "$PATCHPY" --check || { rm -f "$PATCHPY"; exit 1; }

# --- Penulisan berkas baru ---
cat > "$B/photoAttach.ts" <<'EOF'
import type { PendingPhoto } from '../daftar/pendingPhotos'
import { preparePhoto, uploadPrepared, type PhotoFlowDeps } from '../daftar/photoFlow'
import type { ItemOps, RunOutcome } from './itemOps'
import { setSessionPhotoPayload } from './sessionPayloads'

// Sumber foto: berkas yang baru dipilih, atau hasil kompres tersimpan di memori (setelah unggah gagal di 3C).
export type PhotoSource = { kind: 'file'; file: File } | { kind: 'stored'; photo: PendingPhoto }

export type PhotoAttachPhase = 'idle' | 'uploading' | 'failed'
export interface PhotoAttachState {
  phase: PhotoAttachPhase
  message: string | null
}
export type AttachOutcome = 'ok' | 'failed' | 'ignored'

export interface PhotoAttachConfig {
  workspaceId: string
  // Slot per barang yang sama dengan checklist, jadi kunci dan kirim ulang dipakai bersama.
  ops: Pick<ItemOps, 'run' | 'retry' | 'dismiss' | 'getItem'>
  photo: PhotoFlowDeps
  pending: { set: (itemId: string, photo: PendingPhoto) => void; clear: (itemId: string) => void }
  isOnline: () => boolean
}

const IDLE: PhotoAttachState = { phase: 'idle', message: null }
const UPLOADING: PhotoAttachState = { phase: 'uploading', message: null }
const OFFLINE_MESSAGE = 'Anda sedang offline. Memasang foto memerlukan koneksi internet.'
const UNEXPECTED_MESSAGE = 'Terjadi galat tak terduga saat memproses foto. Coba lagi.'

export const photoOkText = (name: string): string => `Foto ${name} terpasang (dikonfirmasi server).`

const failed = (message: string): PhotoAttachState => ({ phase: 'failed', message })

// Foto susulan barang manual langsung ke sesi (T-F, SYNC-019): unggah ke path baru lebih dulu (FR-013),
// baru kirim session_set_photo. Foto yang gagal diunggah tidak pernah dikirim atau dianggap terpasang.
// Hasil kompres di memori dihapus hanya setelah server mengonfirmasi, atau setelah foto ternyata sudah terpasang.
export function createPhotoAttach(cfg: PhotoAttachConfig) {
  const slots = new Map<string, PhotoAttachState>()
  // Barang yang sedang menahan percobaan session_set_photo; dipakai membersihkan memori saat retry berhasil.
  const settingPhoto = new Set<string>()
  const listeners = new Set<() => void>()

  const emit = () => listeners.forEach((l) => l())
  const setSlot = (id: string, next: PhotoAttachState) => {
    slots.set(id, next)
    emit()
  }

  function finishSet(id: string, out: RunOutcome): AttachOutcome {
    if (out.status === 'ok') {
      settingPhoto.delete(id)
      cfg.pending.clear(id)
      return 'ok'
    }
    if (out.status === 'failed') {
      if (!out.failure.retryable) {
        settingPhoto.delete(id)
        // Foto sudah terpasang sebelumnya: hasil kompres tidak berguna lagi.
        if (out.failure.code === 'KPS_SNAPSHOT_IMMUTABLE') cfg.pending.clear(id)
      }
      return 'failed'
    }
    settingPhoto.delete(id)
    return 'ignored'
  }

  // Fase 'uploading' dipasang sebelum await pertama, jadi pemasangan ganda berikutnya langsung diabaikan.
  async function attach(id: string, name: string, source: PhotoSource): Promise<AttachOutcome> {
    const op = cfg.ops.getItem(id)
    const holdsAttempt = op.phase === 'failed' && op.failure !== null && op.failure.retryable
    if (getPhoto(id).phase === 'uploading' || op.phase === 'sending' || holdsAttempt) return 'ignored'
    if (!cfg.isOnline()) {
      setSlot(id, failed(OFFLINE_MESSAGE))
      return 'failed'
    }
    setSlot(id, UPLOADING)
    try {
      const prep =
        source.kind === 'file'
          ? await preparePhoto(cfg.photo, cfg.workspaceId, source.file)
          : await uploadPrepared(cfg.photo, cfg.workspaceId, source.photo.blob, source.photo.mime)
      if (prep.kind === 'invalid') {
        setSlot(id, failed(prep.message))
        return 'failed'
      }
      if (prep.kind === 'upload_failed') {
        // Simpan agar dapat dicoba lagi tanpa memilih ulang; foto tetap "belum terpasang".
        cfg.pending.set(id, { blob: prep.blob, mime: prep.mime })
        setSlot(id, failed(prep.message))
        return 'failed'
      }
      if (prep.kind === 'none') {
        setSlot(id, IDLE)
        return 'ignored'
      }
      // Unggah berhasil: simpan sampai server mengonfirmasi, supaya penolakan (misalnya berkas belum ada) dapat diulang.
      cfg.pending.set(id, { blob: prep.blob, mime: prep.mime })
      settingPhoto.add(id)
      const running = cfg.ops.run(id, 'session_set_photo', setSessionPhotoPayload(id, prep.path), photoOkText(name))
      setSlot(id, IDLE)
      return finishSet(id, await running)
    } catch {
      setSlot(id, failed(UNEXPECTED_MESSAGE))
      return 'failed'
    }
  }

  // Kirim ulang percobaan yang menunggu (op_id sama, path foto yang sama, tanpa unggah ulang).
  async function retry(id: string): Promise<RunOutcome> {
    const out = await cfg.ops.retry(id)
    if (settingPhoto.has(id) && out.status !== 'ignored') finishSet(id, out)
    return out
  }

  // Menutup galat atau menghentikan percobaan yang menunggu (layar disegarkan oleh itemOps).
  function dismiss(id: string): void {
    cfg.ops.dismiss(id)
    settingPhoto.delete(id)
    if (getPhoto(id).phase !== 'uploading') setSlot(id, IDLE)
  }

  function dismissPhoto(id: string): void {
    if (getPhoto(id).phase === 'failed') setSlot(id, IDLE)
  }

  function getPhoto(id: string): PhotoAttachState {
    return slots.get(id) ?? IDLE
  }

  return {
    getPhoto,
    subscribe: (listener: () => void): (() => void) => {
      listeners.add(listener)
      return () => {
        listeners.delete(listener)
      }
    },
    attach,
    retry,
    dismiss,
    dismissPhoto,
  }
}

export type PhotoAttach = ReturnType<typeof createPhotoAttach>
EOF

cat > "$B/photoAttach.test.ts" <<'EOF'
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
EOF

cat > "$B/directForms.ts" <<'EOF'
import { formatQuantity } from '../daftar/format'
import { parseNeededQuantityInput } from './sessionValidation'
import type { SessionItemView } from './sessionView'

type NeededItem = Pick<SessionItemView, 'needed' | 'allowFraction'>

export type NeededPlan = { kind: 'invalid'; message: string } | { kind: 'noop' } | { kind: 'send'; value: string }

export const neededPrefill = (item: Pick<SessionItemView, 'needed'>): string => item.needed.replace('.', ',')

// Jumlah kebutuhan harus lebih dari 0 dan mengikuti allow_fraction_snapshot; server tetap penentu (FR-048).
// Jumlah aktual tidak diubah dan selisihnya tidak divalidasi (T-21).
export function planNeededQuantity(item: NeededItem, text: string): NeededPlan {
  const q = parseNeededQuantityInput(text, { allowFraction: item.allowFraction })
  if (!q.ok) return { kind: 'invalid', message: q.message }
  return q.value === item.needed ? { kind: 'noop' } : { kind: 'send', value: q.value }
}

// Teks dipakai hanya setelah jawaban server diterima (SYNC-006).
export const neededOkText = (name: string, value: string, unit: string): string =>
  `Jumlah kebutuhan ${name} menjadi ${formatQuantity(value)}${unit ? ` ${unit}` : ''}. Jumlah aktual tidak ikut berubah (dikonfirmasi server).`

export const deleteOkText = (name: string): string =>
  `${name} dihapus dari sesi (dikonfirmasi server). Barang tidak dikembalikan ke daftar dan tidak dihitung dalam total.`

export const deleteDialogMessage = (name: string): string =>
  `Hapus "${name}" dari sesi? Barang tidak dikembalikan ke daftar kebutuhan dan tidak dihitung dalam total maupun jumlah barang tanpa harga. Penghapusan tidak dapat diurungkan.`
EOF

cat > "$B/directForms.test.ts" <<'EOF'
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
EOF

cat > "$B/directItems.test.ts" <<'EOF'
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
EOF

cat > "$B/useDirectItems.ts" <<'EOF'
import { useMemo } from 'react'
import { clearPendingPhoto, setPendingPhoto } from '../daftar/pendingPhotos'
import { photoDeps } from '../daftar/photoDeps'
import { isOnline } from '../katalog/catalogStore'
import { createPhotoAttach } from './photoAttach'
import type { Checklist } from './useChecklist'

// Memakai slot per barang milik checklist, jadi kunci dan kirim ulang satu sumber. Alur foto Tahap 3 dipakai ulang.
export function useDirectItems(workspaceId: string, checklist: Checklist) {
  return useMemo(
    () =>
      createPhotoAttach({
        workspaceId,
        ops: checklist.items,
        photo: photoDeps,
        pending: { set: setPendingPhoto, clear: clearPendingPhoto },
        isOnline,
      }),
    [workspaceId, checklist],
  )
}

export type DirectItems = ReturnType<typeof useDirectItems>
EOF

cat > "$B/DirectItemControls.tsx" <<'EOF'
import { useRef, useState, useSyncExternalStore, type ChangeEvent } from 'react'
import ConfirmDialog from '../../components/ConfirmDialog'
import { btnPrimary, btnSecondary } from '../../components/ui'
import { usePendingPhoto } from '../daftar/pendingPhotos'
import { TextField } from '../daftar/TextField'
import { deleteDialogMessage, deleteOkText, neededOkText, neededPrefill, planNeededQuantity } from './directForms'
import { deleteItemPayload, setQuantityNeededPayload } from './sessionPayloads'
import type { SessionItemView } from './sessionView'
import type { Checklist } from './useChecklist'
import type { DirectItems } from './useDirectItems'

// Hanya dirender untuk barang yang ditambahkan langsung ke sesi (FR-048). Galat operasi tampil di kartu induk.
export function DirectItemControls({
  item,
  checklist,
  direct,
  online,
}: {
  item: SessionItemView
  checklist: Checklist
  direct: DirectItems
  online: boolean
}) {
  const { items: itemOps, bulk } = checklist
  const op = useSyncExternalStore(
    itemOps.subscribe,
    () => itemOps.getItem(item.id),
    () => itemOps.getItem(item.id),
  )
  const photo = useSyncExternalStore(
    direct.subscribe,
    () => direct.getPhoto(item.id),
    () => direct.getPhoto(item.id),
  )
  const bulkState = useSyncExternalStore(bulk.subscribe, bulk.getState, bulk.getState)
  const pending = usePendingPhoto(item.id)
  const fileRef = useRef<HTMLInputElement>(null)
  const [editing, setEditing] = useState(false)
  const [text, setText] = useState('')
  const [error, setError] = useState<string | undefined>(undefined)
  const [confirmDelete, setConfirmDelete] = useState(false)

  const uploading = photo.phase === 'uploading'
  const sending = op.phase === 'sending'
  const awaitingRetry = op.phase === 'failed' && op.failure !== null && op.failure.retryable
  const bulkHolds = bulkState.phase === 'confirm' || bulkState.phase === 'running' || bulkState.phase === 'halted'
  const blocked = sending || uploading || awaitingRetry || bulkHolds || !online
  const locked = sending || awaitingRetry
  const canAttachPhoto = item.manual && item.photoPath === null

  function openNeeded() {
    setText(neededPrefill(item))
    setError(undefined)
    setEditing(true)
  }

  async function saveNeeded() {
    const plan = planNeededQuantity(item, text)
    if (plan.kind === 'invalid') {
      setError(plan.message)
      return
    }
    setError(undefined)
    if (plan.kind === 'noop') {
      setEditing(false)
      return
    }
    const out = await itemOps.run(
      item.id,
      'session_set_quantity_needed',
      setQuantityNeededPayload(item.id, plan.value),
      neededOkText(item.name, plan.value, item.unitName),
    )
    if (out.status === 'ok') setEditing(false)
  }

  function remove() {
    setConfirmDelete(false)
    void itemOps.run(item.id, 'session_delete_item', deleteItemPayload(item.id), deleteOkText(item.name))
  }

  async function onPick(e: ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0] ?? null
    e.target.value = ''
    if (!file) return
    await direct.attach(item.id, item.name, { kind: 'file', file })
  }

  async function attachStored() {
    if (!pending) return
    await direct.attach(item.id, item.name, { kind: 'stored', photo: pending })
  }

  return (
    <div className="space-y-2 border-t border-black/10 pt-2">
      {editing ? (
        <form
          noValidate
          onSubmit={(e) => {
            e.preventDefault()
            void saveNeeded()
          }}
          className="space-y-2"
        >
          <TextField
            id={`jumlah-kebutuhan-${item.id}`}
            label="Jumlah kebutuhan"
            value={text}
            onChange={setText}
            error={error}
            inputMode={item.allowFraction ? 'decimal' : 'numeric'}
            hint={
              item.allowFraction
                ? 'Harus lebih dari 0, boleh berpecahan, maksimal 3 angka di belakang koma.'
                : 'Harus lebih dari 0. Satuan ini hanya menerima bilangan bulat.'
            }
            readOnly={locked}
          />
          <p className="text-xs text-ink/75">Jumlah aktual tidak ikut berubah dan selisihnya tidak diperiksa.</p>
          <div className="flex flex-wrap gap-2">
            <button type="submit" className={btnPrimary} disabled={blocked}>
              {sending ? 'Menyimpan...' : 'Simpan'}
            </button>
            <button type="button" className={btnSecondary} onClick={() => setEditing(false)} disabled={locked}>
              Batal
            </button>
          </div>
        </form>
      ) : (
        <div className="flex flex-wrap gap-2">
          <button type="button" className={btnSecondary} onClick={openNeeded} disabled={blocked}>
            Ubah jumlah kebutuhan
          </button>
          <button type="button" className={btnSecondary} onClick={() => setConfirmDelete(true)} disabled={blocked}>
            Hapus dari sesi
          </button>
        </div>
      )}

      {canAttachPhoto ? (
        <div className="space-y-2">
          <p className="text-xs text-ink/75">Foto belum terpasang pada barang ini. Foto hanya dapat dipasang satu kali.</p>
          {uploading ? (
            <p role="status" className="text-sm">
              Mengunggah foto...
            </p>
          ) : null}
          <div className="flex flex-wrap gap-2">
            {pending ? (
              <button type="button" className={btnSecondary} onClick={() => void attachStored()} disabled={blocked}>
                Pasang foto tersimpan
              </button>
            ) : null}
            <button type="button" className={btnSecondary} onClick={() => fileRef.current?.click()} disabled={blocked}>
              {pending ? 'Pilih foto lain' : 'Tambah foto'}
            </button>
          </div>
          {photo.phase === 'failed' && photo.message ? (
            <div role="alert" className="space-y-2 rounded-md bg-white p-3 text-sm text-red-900 ring-1 ring-red-800/60">
              <p className="break-words">{photo.message}</p>
              <p>Foto belum terpasang. Anda dapat mencoba lagi.</p>
              <button type="button" className={btnSecondary} onClick={() => direct.dismissPhoto(item.id)}>
                Tutup
              </button>
            </div>
          ) : null}
        </div>
      ) : null}

      <input ref={fileRef} type="file" accept="image/*" className="hidden" onChange={(e) => void onPick(e)} />
      <ConfirmDialog
        open={confirmDelete}
        title="Hapus dari sesi?"
        message={deleteDialogMessage(item.name)}
        confirmLabel="Hapus dari sesi"
        cancelLabel="Batal"
        onConfirm={remove}
        onCancel={() => setConfirmDelete(false)}
      />
    </div>
  )
}
EOF

# --- Terapkan patch (sudah lolos pengecekan di atas) ---
python3 "$PATCHPY"
rm -f "$PATCHPY"

echo "Selesai. Jalankan: npx vitest run && npm run build"

#!/usr/bin/env bash
# Tahap 6C: layar antrean, akun berbeda, dan pemeriksaan peringatan keluar.
# Jalankan dari akar repo. Aman untuk BusyBox: tanpa pipa ke head, tanpa grep -m, tanpa fitur GNU.
set -euo pipefail

die() { echo "BERHENTI: $*" >&2; exit 1; }

# ---------- PREFLIGHT (tidak mengubah repo) ----------
command -v node >/dev/null 2>&1 || die "node tidak ditemukan"
command -v python3 >/dev/null 2>&1 || die "python3 tidak ditemukan"
[ -f package.json ] || die "jalankan dari akar repo (package.json tidak ada)"
[ -d src ] || die "folder src tidak ada"
grep -q '"vitest"' package.json || die "vitest tidak ada di package.json"
grep -q '"fake-indexeddb"' package.json || die "fake-indexeddb tidak ada di package.json"
grep -q '"dexie"' package.json || die "dexie tidak ada di package.json"
grep -q '"react-router-dom"' package.json || die "react-router-dom tidak ada di package.json"

chk() { # berkas, regex ERE, label
  [ -f "$1" ] || die "berkas tidak ada: $1"
  grep -qE "$2" "$1" || die "tanda tangan tidak cocok di $1: $3"
}

chk src/lib/queue-types.ts 'export type QueuedOp' 'QueuedOp'
chk src/lib/queue-types.ts 'export const UNSYNCED_STATUSES: OpStatus\[\]' 'UNSYNCED_STATUSES'
chk src/lib/retry-schedule.ts 'export const MAX_SEND_ATTEMPTS' 'MAX_SEND_ATTEMPTS'
chk src/lib/pending-ops.ts 'export async function countPendingOps\(\): Promise<number>' 'countPendingOps'
chk src/lib/logout-flow.ts 'export function planLogout\(pending: number \| null\): LogoutPlan' 'planLogout'
chk src/lib/db.ts 'declare listItems: Table<ListItemRow, string>' 'tabel listItems'
chk src/lib/db.ts 'declare products: ' 'tabel products'
chk src/features/sync/syncEngine.ts 'export type ActionResult' 'ActionResult'
chk src/features/sync/syncEngine.ts 'retryOp\(opId: string\): Promise<ActionResult>' 'retryOp'
chk src/features/sync/syncEngine.ts 'discardOp\(opId: string\): Promise<ActionResult>' 'discardOp'
chk src/features/sync/syncEngine.ts 'discardForeignOps\(\): Promise<number>' 'discardForeignOps'
chk src/features/sync/syncEngine.ts 'whenIdle\(\): Promise<void>' 'whenIdle'
chk src/features/sync/syncEngine.ts 'getSnapshot\(\): QueueSnapshot' 'getSnapshot'
chk src/features/sync/syncEngine.ts 'subscribe\(listener: \(\) => void\): \(\) => void' 'subscribe'
chk src/features/sync/syncEngine.ts 'requestDrain\(\): void' 'requestDrain'
chk src/features/sync/syncEngine.ts 'dispose\(\): Promise<void>' 'dispose (6B)'
chk src/features/sync/syncRuntime.ts 'export function getSyncEngine\(\): SyncEngine' 'getSyncEngine'
chk src/features/daftar/listOverlay.ts 'export function failureReason\(' 'failureReason'
chk src/features/daftar/listOverlay.ts 'export function buildOverlayView\(' 'buildOverlayView'
chk src/features/daftar/useListOps.ts 'export function listOpsQuery\(userId: string, workspaceId: string, now: number\)' 'listOpsQuery'
chk src/features/daftar/format.ts 'export function formatQuantity\(q: string\): string' 'formatQuantity'
chk src/features/daftar/format.ts 'export function formatTimeJakarta\(iso: string\): string' 'formatTimeJakarta'
chk src/features/daftar/useOnline.ts 'export function useOnline\(\): boolean' 'useOnline'
chk src/features/katalog/catalogStore.ts 'export function describeError' 'describeError'
chk src/auth/AuthProvider.tsx 'export function useAuth\(\)' 'useAuth'
chk src/auth/AuthProvider.tsx 'user: \{ id: string; email: string \}' 'user.id'
chk src/components/ConfirmDialog.tsx 'export default function ConfirmDialog' 'ConfirmDialog'
chk src/components/ui.ts 'export const btnPrimary' 'btnPrimary'
chk src/components/ui.ts 'export const btnSecondary' 'btnSecondary'

# ---------- STAGING (isi berkas disiapkan di folder sementara, repo belum disentuh) ----------
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
put() { mkdir -p "$STAGE/$(dirname "$1")"; cat > "$STAGE/$1"; }

put src/features/antrean/QueueNotice.tsx <<'KPS_EOF'
import { useId } from 'react'
import { Link, useLocation } from 'react-router-dom'
import { useAuth } from '../../auth/AuthProvider'
import { foreignNotice, queueLinkLabel } from './queueView'
import { useQueueCounts } from './useQueue'

function useCounts() {
  const { state } = useAuth()
  return useQueueCounts(state.status === 'ready' ? state.user.id : null)
}

// Tautan ke layar antrean di header; hanya muncul bila ada perubahan yang belum tersimpan di server.
export function QueueHeaderLink() {
  const counts = useCounts()
  const label = counts ? queueLinkLabel(counts.own, counts.foreign) : null
  if (!label) return null
  return (
    <Link to="/antrean" aria-label={label.aria} className="inline-flex min-h-12 shrink-0 items-center text-sm font-semibold underline">
      {label.text}
    </Link>
  )
}

// Terlihat di semua halaman setelah masuk: perubahan akun lain tidak dikirim atas nama akun ini (BR-037).
export function ForeignQueueBanner() {
  const counts = useCounts()
  const { pathname } = useLocation()
  const id = useId()
  const notice = counts ? foreignNotice(counts.foreign) : null
  if (!notice || pathname.startsWith('/antrean')) return null
  return (
    <section aria-labelledby={id} role="status" className="mb-4 space-y-1 rounded-md bg-white p-3 text-sm ring-1 ring-black/25">
      <h2 id={id} className="font-semibold">
        {notice.title}
      </h2>
      <p>{notice.text}</p>
      <Link to="/antrean" className="inline-flex min-h-12 items-center font-semibold underline">
        Buka antrean
      </Link>
    </section>
  )
}
KPS_EOF

put src/features/antrean/QueueOpCard.tsx <<'KPS_EOF'
import { useRef, useState } from 'react'
import ConfirmDialog from '../../components/ConfirmDialog'
import { btnSecondary } from '../../components/ui'
import type { QueuedOp } from '../../lib/queue-types'
import type { ActionResult } from '../sync/syncEngine'
import { actionsFor, describeOp, planDiscard, statusText, type NameLookup } from './queueView'

export function QueueOpCard({
  op,
  names,
  onRetry,
  onDiscard,
}: {
  op: QueuedOp
  names: NameLookup
  onRetry: (opId: string) => Promise<ActionResult>
  onDiscard: (opId: string) => Promise<ActionResult>
}) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [confirming, setConfirming] = useState(false)
  const locked = useRef(false)

  const text = describeOp(op, names)
  const status = statusText(op)
  const actions = actionsFor(op)
  const plan = planDiscard(text)

  async function run(fn: (opId: string) => Promise<ActionResult>) {
    if (locked.current) return
    locked.current = true
    setBusy(true)
    setError(null)
    try {
      const r = await fn(op.op_id)
      if (!r.ok) setError(r.reason)
    } finally {
      locked.current = false
      setBusy(false)
    }
  }

  if (!status) return null
  const failed = status.kind === 'failed'

  return (
    <li className="space-y-2 rounded-md bg-white p-3 ring-1 ring-black/20">
      <div>
        <p className="font-semibold">{text.title}</p>
        {text.summary ? <p className="break-words text-sm">{text.summary}</p> : null}
      </div>
      <div role={failed ? 'alert' : 'status'} className={`space-y-0.5 text-sm ${failed ? 'text-red-900' : ''}`}>
        <p className="font-semibold">{status.label}</p>
        {status.reason ? <p className="break-words">{status.reason}</p> : null}
        {status.attemptsText ? <p>{status.attemptsText}</p> : null}
        {status.nextText ? <p>{status.nextText}</p> : null}
      </div>
      {error ? (
        <p role="alert" className="break-words text-sm text-red-900">
          {error}
        </p>
      ) : null}
      {actions.canRetry || actions.canDiscard ? (
        <div className="flex flex-wrap gap-2">
          {actions.canRetry ? (
            <button type="button" className={btnSecondary} disabled={busy} onClick={() => void run(onRetry)}>
              Coba lagi
            </button>
          ) : null}
          {actions.canDiscard ? (
            <button type="button" className={btnSecondary} disabled={busy} onClick={() => setConfirming(true)}>
              Buang
            </button>
          ) : null}
        </div>
      ) : null}
      <ConfirmDialog
        open={confirming}
        title={plan.title}
        message={plan.message}
        confirmLabel={plan.confirmLabel}
        cancelLabel={plan.cancelLabel}
        onConfirm={() => {
          setConfirming(false)
          void run(onDiscard)
        }}
        onCancel={() => setConfirming(false)}
      />
    </li>
  )
}
KPS_EOF

put src/features/antrean/QueueScreen.tsx <<'KPS_EOF'
import { useRef, useState } from 'react'
import ConfirmDialog from '../../components/ConfirmDialog'
import { btnPrimary, btnSecondary } from '../../components/ui'
import { useOnline } from '../daftar/useOnline'
import { QueueOpCard } from './QueueOpCard'
import { engineStateText, foreignNotice, planDiscardForeign, sendNowState } from './queueView'
import { useEngine, useQueue } from './useQueue'

export function QueueScreen({ userId }: { userId: string }) {
  const online = useOnline()
  const { data, readError } = useQueue(userId)
  const { engine, snapshot } = useEngine()
  const [sending, setSending] = useState(false)
  const sendLock = useRef(false)
  const [confirmForeign, setConfirmForeign] = useState(false)
  const [foreignMsg, setForeignMsg] = useState<string | null>(null)

  const state = engineStateText({
    online,
    needsLogin: snapshot.needsLogin,
    draining: snapshot.draining || sending,
    lastError: snapshot.lastError,
  })
  const send = sendNowState({ online, draining: snapshot.draining || sending })
  const notice = data ? foreignNotice(data.foreignCount) : null

  function sendNow() {
    if (sendLock.current) return
    sendLock.current = true
    setSending(true)
    engine.requestDrain()
    void engine.whenIdle().finally(() => {
      sendLock.current = false
      setSending(false)
    })
  }

  async function discardForeign() {
    setConfirmForeign(false)
    const n = await engine.discardForeignOps()
    setForeignMsg(
      n > 0 ? `${n} perubahan akun lain dibuang dari perangkat ini.` : 'Tidak ada perubahan akun lain yang dapat dibuang.',
    )
  }

  return (
    <section className="flex flex-col gap-4">
      <h1 className="text-xl font-semibold">Antrean perubahan</h1>
      <p className="text-sm">
        Perubahan di perangkat ini yang belum tersimpan di server. Yang berhasil dijawab server tidak ditampilkan.
        Layar ini tidak menunjukkan keadaan perangkat lain.
      </p>

      <div className="space-y-3 rounded-md bg-white p-3 ring-1 ring-black/20">
        <p role="status" className={`font-semibold ${state.kind === 'error' ? 'text-red-900' : ''}`}>
          {state.text}
        </p>
        <button
          type="button"
          className={btnPrimary}
          disabled={send.disabled}
          aria-busy={snapshot.draining || sending}
          onClick={sendNow}
        >
          Kirim sekarang
        </button>
        {send.reason ? <p className="text-sm">{send.reason}</p> : null}
        <p className="text-xs text-ink/75">
          Perubahan yang menunggu percobaan ulang dikirim pada waktu yang tertera di kartunya.
        </p>
      </div>

      {notice ? (
        <section aria-labelledby="antrean-akun-lain" className="space-y-2 rounded-md bg-white p-3 text-sm ring-1 ring-black/25">
          <h2 id="antrean-akun-lain" className="font-semibold">
            {notice.title}
          </h2>
          <p>{notice.text}</p>
          <button type="button" className={btnSecondary} onClick={() => setConfirmForeign(true)}>
            Buang perubahan akun lain
          </button>
        </section>
      ) : null}
      {foreignMsg ? (
        <p role="status" className="text-sm">
          {foreignMsg}
        </p>
      ) : null}

      {readError ? (
        <p role="alert" className="text-sm text-red-900">
          Antrean di perangkat tidak dapat dibaca: {readError}
        </p>
      ) : !data ? (
        <p role="status" className="text-sm">
          Memuat antrean dari perangkat...
        </p>
      ) : data.mine.length === 0 ? (
        <p className="rounded-md bg-white px-4 py-3 text-base ring-1 ring-black/10">Tidak ada perubahan yang menunggu dikirim.</p>
      ) : (
        <ul aria-label="Perubahan yang belum tersimpan di server" className="space-y-3">
          {data.mine.map((op) => (
            <QueueOpCard
              key={op.op_id}
              op={op}
              names={data.names}
              onRetry={(id) => engine.retryOp(id)}
              onDiscard={(id) => engine.discardOp(id)}
            />
          ))}
        </ul>
      )}

      {data ? (
        <ConfirmDialog
          open={confirmForeign}
          title={planDiscardForeign(data.foreignCount).title}
          message={planDiscardForeign(data.foreignCount).message}
          confirmLabel={planDiscardForeign(data.foreignCount).confirmLabel}
          cancelLabel={planDiscardForeign(data.foreignCount).cancelLabel}
          onConfirm={() => void discardForeign()}
          onCancel={() => setConfirmForeign(false)}
        />
      ) : null}
    </section>
  )
}
KPS_EOF

put src/features/antrean/queueStore.test.ts <<'KPS_EOF'
import 'fake-indexeddb/auto'
import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('../daftar/listSync', () => ({ getListRunStartedAt: () => null }))
vi.mock('../katalog/catalogStore', () => ({ describeError: (e: unknown) => String(e), isOnline: () => true }))

import { getDb } from '../../lib/db'
import type { QueuedOp } from '../../lib/queue-types'
import { createMemoryLock } from '../sync/drainLock'
import type { SendOutcome } from '../sync/outcome'
import { createSyncEngine } from '../sync/syncEngine'
import { createClock, fakeTimers } from '../sync/syncTestkit'
import { buildOverlayView } from '../daftar/listOverlay'
import { listOpsQuery } from '../daftar/useListOps'
import { queueCountsQuery, queueQuery, type QueueCounts, type QueueData } from './queueStore'

const db = getDb()
const mk = (p: Partial<QueuedOp> & { op_id: string }): QueuedOp => ({
  op_type: 'list_delete',
  payload: { item_id: 'x' },
  status: 'pending',
  attempts: 0,
  depends_on: null,
  created_at: Date.now(),
  user_id: 'u1',
  workspace_id: 'w1',
  failure_kind: null,
  error_code: null,
  error_message: null,
  next_attempt_at: null,
  updated_at: Date.now(),
  ...p,
})

function readOnce<T>(q: { subscribe: (o: { next: (v: T) => void; error: (e: unknown) => void }) => { unsubscribe: () => void } }): Promise<T> {
  return new Promise((resolve, reject) => {
    const sub = q.subscribe({
      next: (v) => {
        resolve(v)
        setTimeout(() => sub.unsubscribe(), 0)
      },
      error: reject,
    })
  })
}

beforeEach(async () => {
  await db.ops.clear()
  await db.listItems.clear()
  await db.products.clear()
})

describe('queueQuery', () => {
  it('membaca dari Dexie: hanya milik pengguna ini, akun lain hanya jumlah, tanpa kebocoran data', async () => {
    await db.ops.bulkAdd([
      mk({ op_id: 'a', created_at: 1 }),
      mk({ op_id: 'b', created_at: 2, status: 'failed', failure_kind: 'retry_exhausted' }),
      mk({ op_id: 'c', created_at: 3, status: 'done' }),
      mk({ op_id: 'lain', user_id: 'u2', op_type: 'list_add_manual', payload: { id: 'z', name: 'RAHASIA-AKUN-LAIN', unit: 'u', quantity: 1 } }),
    ])
    const data = await readOnce<QueueData>(queueQuery('u1'))
    expect(data.mine.map((o) => o.op_id)).toEqual(['a', 'b'])
    expect(data.foreignCount).toBe(1)
    expect(JSON.stringify(data)).not.toContain('RAHASIA-AKUN-LAIN')
    expect(await readOnce<QueueCounts>(queueCountsQuery('u1'))).toEqual({ own: 2, foreign: 1 })
  })

  it('nama barang dari listItems dan produk lokal', async () => {
    await db.products.add({ id: 'p1', workspace_id: 'w1', category_id: 'c', unit_id: 'u', name: 'Beras', photo_path: null, price: '1', is_archived: false, updated_at: '' })
    await db.listItems.add({ id: 'i1', workspace_id: 'w1', shopping_list_id: 'l', product_id: 'p1', manual_name: null, manual_unit: null, photo_path: null, note: null, quantity_needed: '1', created_at: '', updated_at: '' })
    await db.ops.add(mk({ op_id: 'a', op_type: 'list_set_quantity', payload: { item_id: 'i1', quantity: 5 } }))
    const data = await readOnce<QueueData>(queueQuery('u1'))
    expect(data.names.items.i1).toBe('Beras')
  })
})

describe('membuang dan Daftar (6B + 6C)', () => {
  const OK: SendOutcome = { type: 'success', replayed: false }
  const catalog = { categories: [], units: [], products: [] }

  function mkEngine() {
    const clock = createClock()
    return createSyncEngine({
      db,
      now: clock.now,
      isOnline: () => true,
      getUserId: async () => 'u1',
      send: async () => OK,
      lock: createMemoryLock(),
      timers: fakeTimers(),
    })
  }

  it('setelah dibuang, Daftar tidak lagi menampilkan barang sementara atau keterangan gagal', async () => {
    await db.ops.add(
      mk({
        op_id: 'gagal',
        op_type: 'list_add_manual',
        payload: { id: 'm1', name: 'Kunci', unit: 'pcs', quantity: 1 },
        status: 'failed',
        failure_kind: 'rejected',
        error_code: 'KPS_TEXT_TOO_LONG',
      }),
    )
    const before = buildOverlayView([], catalog, await readOnce<QueuedOp[]>(listOpsQuery('u1', 'w1', Date.now())))
    expect(before.rows).toHaveLength(1)
    expect(before.rows[0]!.status?.kind).toBe('failed')
    expect(before.pendingCount).toBe(1)

    const r = await mkEngine().discardOp('gagal')
    expect(r.ok).toBe(true)

    const after = buildOverlayView([], catalog, await readOnce<QueuedOp[]>(listOpsQuery('u1', 'w1', Date.now())))
    expect(after.rows).toHaveLength(0)
    expect(after.pendingCount).toBe(0)
    expect(after.unattached).toHaveLength(0)
    expect((await readOnce<QueueData>(queueQuery('u1'))).mine).toHaveLength(0)
  })

  it('operasi yang sedang dikirim tidak dapat dibuang dan alasannya jujur', async () => {
    await db.ops.add(mk({ op_id: 's', status: 'syncing' }))
    const r = await mkEngine().discardOp('s')
    expect(r).toEqual({ ok: false, reason: 'Operasi sedang dikirim.' })
    expect(await db.ops.get('s')).toBeDefined()
  })

  it('Coba lagi memakai op_id yang sama dan mengulang siklus 5 pengiriman', async () => {
    await db.ops.add(mk({ op_id: 'hab', status: 'failed', failure_kind: 'retry_exhausted', attempts: 5, error_code: 'NETWORK' }))
    const e = mkEngine()
    expect((await e.retryOp('hab')).ok).toBe(true)
    await e.whenIdle()
    const row = await db.ops.get('hab')
    expect(row?.op_id).toBe('hab')
    expect(row?.status).toBe('done')
    expect(row?.attempts).toBe(1) // siklus dimulai dari 0
  })

  it('Coba lagi ditolak untuk operasi yang ditolak server', async () => {
    await db.ops.add(mk({ op_id: 'tol', status: 'failed', failure_kind: 'rejected' }))
    const r = await mkEngine().retryOp('tol')
    expect(r.ok).toBe(false)
    expect((await db.ops.get('tol'))?.status).toBe('failed')
  })

  it('Buang perubahan akun lain menghapus semuanya dan hanya mengembalikan jumlah', async () => {
    await db.ops.bulkAdd([mk({ op_id: 'l1', user_id: 'u2' }), mk({ op_id: 'l2', user_id: 'u3', status: 'failed', failure_kind: 'rejected' }), mk({ op_id: 'milik', next_attempt_at: 9e15 })])
    const e = mkEngine()
    expect(await e.discardForeignOps()).toBe(2)
    expect((await db.ops.toArray()).map((o) => o.op_id)).toEqual(['milik'])
  })
})
KPS_EOF

put src/features/antrean/queueStore.ts <<'KPS_EOF'
import { liveQuery } from 'dexie'
import { getDb } from '../../lib/db'
import { UNSYNCED_STATUSES, type QueuedOp } from '../../lib/queue-types'
import { buildNameLookup, lookupIds, splitQueue, type NameLookup } from './queueView'

export interface QueueData {
  mine: QueuedOp[]
  foreignCount: number
  names: NameLookup
}

const present = <T>(v: T | undefined): v is T => v !== undefined

// Dibaca langsung dari Dexie (bukan dari snapshot mesin). Operasi akun lain dibuang di splitQueue,
// sebelum hasilnya keluar dari query ini.
export function queueQuery(userId: string) {
  return liveQuery(async (): Promise<QueueData> => {
    const db = getDb()
    const all = await db.ops.where('status').anyOf(UNSYNCED_STATUSES).toArray()
    const { mine, foreignCount } = splitQueue(all, userId)
    const { itemIds, productIds } = lookupIds(mine)
    const items = (await db.listItems.bulkGet(itemIds)).filter(present)
    const allProductIds = new Set(productIds)
    for (const i of items) if (i.product_id) allProductIds.add(i.product_id)
    const products = (await db.products.bulkGet(Array.from(allProductIds))).filter(present)
    return { mine, foreignCount, names: buildNameLookup(mine, products, items) }
  })
}

export interface QueueCounts {
  own: number
  foreign: number
}

export function queueCountsQuery(userId: string) {
  return liveQuery(async (): Promise<QueueCounts> => {
    const all = await getDb().ops.where('status').anyOf(UNSYNCED_STATUSES).toArray()
    const { mine, foreignCount } = splitQueue(all, userId)
    return { own: mine.length, foreign: foreignCount }
  })
}
KPS_EOF

put src/features/antrean/queueView.test.ts <<'KPS_EOF'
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
    expect(s.nextText).toContain('14.05 WIB')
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
KPS_EOF

put src/features/antrean/queueView.ts <<'KPS_EOF'
import { UNSYNCED_STATUSES, type QueuedOp } from '../../lib/queue-types'
import { MAX_SEND_ATTEMPTS } from '../../lib/retry-schedule'
import { formatQuantity, formatTimeJakarta } from '../daftar/format'
import { failureReason, TYPE_LABEL } from '../daftar/listOverlay'

// Logika layar antrean: murni, tanpa React. Hanya operasi milik pengguna ini yang dirinci;
// operasi akun lain hanya dihitung (BR-037).

const byCreated = (a: QueuedOp, b: QueuedOp) => a.created_at - b.created_at || a.op_id.localeCompare(b.op_id)

export interface QueueSplit {
  mine: QueuedOp[]
  // Hanya jumlah. Data operasi akun lain tidak pernah keluar dari sini.
  foreignCount: number
}

// Operasi yang belum tersimpan di server: menunggu, mengirim, gagal. Done tidak ikut.
export function splitQueue(ops: readonly QueuedOp[], userId: string): QueueSplit {
  const unsynced = ops.filter((o) => UNSYNCED_STATUSES.includes(o.status))
  const mine = unsynced.filter((o) => o.user_id === userId).sort(byCreated)
  return { mine, foreignCount: unsynced.length - mine.length }
}

const TITLES: Record<string, string> = {
  ...TYPE_LABEL,
  kps_add_catalog_to_session: 'Tambah dari katalog ke sesi',
  session_add_manual: 'Tambah barang manual ke sesi',
  session_set_status: 'Ubah status barang belanja',
  session_set_quantity_actual: 'Ubah jumlah aktual',
  session_set_price_actual: 'Ubah harga aktual',
  session_set_quantity_needed: 'Ubah jumlah kebutuhan',
  session_delete_item: 'Hapus barang dari sesi',
  session_set_photo: 'Pasang foto barang sesi',
}

export interface NameLookup {
  products: Record<string, string>
  items: Record<string, string>
}

export const EMPTY_LOOKUP: NameLookup = { products: {}, items: {} }

const str = (v: unknown): string | null => (typeof v === 'string' && v !== '' ? v : null)

export function lookupIds(mine: readonly QueuedOp[]): { itemIds: string[]; productIds: string[] } {
  const itemIds = new Set<string>()
  const productIds = new Set<string>()
  for (const o of mine) {
    const item = str(o.payload.item_id)
    if (item) itemIds.add(item)
    const product = str(o.payload.product_id)
    if (product) productIds.add(product)
  }
  return { itemIds: Array.from(itemIds), productIds: Array.from(productIds) }
}

export function buildNameLookup(
  mine: readonly QueuedOp[],
  products: ReadonlyArray<{ id: string; name: string }>,
  items: ReadonlyArray<{ id: string; product_id: string | null; manual_name: string | null }>,
): NameLookup {
  const productNames: Record<string, string> = {}
  for (const p of products) productNames[p.id] = p.name
  const itemNames: Record<string, string> = {}
  for (const i of items) {
    const name = i.manual_name ?? (i.product_id ? productNames[i.product_id] : undefined)
    if (name) itemNames[i.id] = name
  }
  // Barang manual yang penambahannya masih di antrean belum ada di tabel listItems.
  for (const o of mine) {
    if (o.op_type !== 'list_add_manual') continue
    const id = str(o.payload.id)
    const name = str(o.payload.name)
    if (id && name && !itemNames[id]) itemNames[id] = name
  }
  return { products: productNames, items: itemNames }
}

export interface OpText {
  title: string
  summary: string
}

const UNKNOWN_NAME = 'Barang (nama tidak tersedia)'

function qty(v: unknown): string | null {
  return typeof v === 'number' || typeof v === 'string' ? formatQuantity(String(v)) : null
}

// Data perubahan tetap terlihat, juga saat gagal (SYNC-016).
export function describeOp(op: Pick<QueuedOp, 'op_type' | 'payload'>, names: NameLookup = EMPTY_LOOKUP): OpText {
  const title = TITLES[op.op_type] ?? op.op_type
  const p = op.payload
  const q = qty(p.quantity)
  const productId = str(p.product_id)
  const itemId = str(p.item_id)
  const itemName = itemId ? (names.items[itemId] ?? UNKNOWN_NAME) : UNKNOWN_NAME

  switch (op.op_type) {
    case 'add_catalog_to_list':
      return { title, summary: `${productId ? (names.products[productId] ?? UNKNOWN_NAME) : UNKNOWN_NAME}${q ? ` · jumlah ${q}` : ''}` }
    case 'list_add_manual': {
      const unit = str(p.unit)
      return { title, summary: `${str(p.name) ?? UNKNOWN_NAME}${q ? ` · ${q}${unit ? ` ${unit}` : ''}` : ''}` }
    }
    case 'list_set_quantity':
      return { title, summary: `${itemName}${q ? ` · jumlah yang diminta ${q}` : ''}` }
    case 'list_delete':
      return { title, summary: `${itemName} · dihapus dari daftar` }
    case 'list_set_photo':
      return { title, summary: `${itemName} · pasang foto` }
    default:
      return { title, summary: '' }
  }
}

export interface OpStatusText {
  kind: 'pending' | 'syncing' | 'failed'
  label: string
  reason: string | null
  attemptsText: string | null
  nextText: string | null
}

export function nextAttemptText(ms: number): string {
  return `Percobaan berikutnya sekitar pukul ${formatTimeJakarta(new Date(ms).toISOString())} WIB.`
}

// Jujur: "Mengirim" hanya selama status syncing; tidak ada klaim tersimpan sebelum server menjawab.
export function statusText(op: QueuedOp): OpStatusText | null {
  const attemptsText =
    op.attempts > 0 ? `${op.attempts} dari ${MAX_SEND_ATTEMPTS} pengiriman sudah dicoba.` : null
  if (op.status === 'syncing') {
    return { kind: 'syncing', label: 'Mengirim', reason: null, attemptsText, nextText: null }
  }
  if (op.status === 'pending') {
    return {
      kind: 'pending',
      label: 'Menunggu dikirim',
      reason: op.attempts > 0 && op.error_message ? `Percobaan terakhir: ${op.error_message}` : null,
      attemptsText,
      nextText: op.next_attempt_at !== null ? nextAttemptText(op.next_attempt_at) : null,
    }
  }
  if (op.status === 'failed') {
    return { kind: 'failed', label: 'Gagal', reason: failureReason(op), attemptsText, nextText: null }
  }
  return null // done tidak ditampilkan
}

export interface OpActions {
  canRetry: boolean
  canDiscard: boolean
}

// Coba lagi hanya untuk gagal karena batas percobaan; yang ditolak server tidak dicoba ulang (SYNC-005).
export function actionsFor(op: Pick<QueuedOp, 'status' | 'failure_kind'>): OpActions {
  const failed = op.status === 'failed'
  return { canRetry: failed && op.failure_kind === 'retry_exhausted', canDiscard: failed }
}

export interface DiscardPlan {
  needsConfirm: true
  title: string
  message: string
  confirmLabel: string
  cancelLabel: string
}

// Membuang selalu lewat konfirmasi (BR-038, SYNC-005).
export function planDiscard(text: OpText): DiscardPlan {
  const what = text.summary ? `${text.title}: ${text.summary}` : text.title
  return {
    needsConfirm: true,
    title: 'Buang perubahan ini?',
    message: `Perubahan ini akan hilang dan tidak tersimpan di server. ${what}.`,
    confirmLabel: 'Buang',
    cancelLabel: 'Batal',
  }
}

export function planDiscardForeign(count: number): DiscardPlan {
  return {
    needsConfirm: true,
    title: 'Buang perubahan akun lain?',
    message: `${count} perubahan dari akun lain akan hilang dari perangkat ini dan tidak tersimpan di server. Perubahan itu tidak bisa dikirim atas nama akun yang sedang masuk.`,
    confirmLabel: 'Buang',
    cancelLabel: 'Batal',
  }
}

// Hanya jumlah; rincian data akun lain tidak ditampilkan (BR-037).
export function foreignNotice(count: number): { title: string; text: string } | null {
  if (count <= 0) return null
  return {
    title: 'Ada perubahan dari akun lain',
    text: `${count} perubahan di perangkat ini dibuat oleh akun lain. Perubahan itu tidak dikirim atas nama akun yang sedang masuk dan belum tersimpan di server.`,
  }
}

export function queueLinkLabel(own: number, foreign: number): { text: string; aria: string } | null {
  const total = own + foreign
  if (total <= 0) return null
  const parts = [`${own} perubahan belum tersimpan di server`]
  if (foreign > 0) parts.push(`${foreign} dari akun lain`)
  return { text: `Antrean (${total})`, aria: `Buka antrean: ${parts.join(', ')}` }
}

export interface EngineView {
  online: boolean
  needsLogin: boolean
  draining: boolean
  lastError: string | null
}

export type EngineStateKind = 'login' | 'offline' | 'sending' | 'error' | 'idle'

export const LOGIN_MESSAGE =
  'Perlu masuk lagi; perubahan Anda tidak dihapus dan dikirim setelah masuk dengan akun yang sama.'

export function engineStateText(v: EngineView): { kind: EngineStateKind; text: string } {
  if (v.needsLogin && v.online) return { kind: 'login', text: LOGIN_MESSAGE }
  if (!v.online) return { kind: 'offline', text: 'Menunggu koneksi' }
  if (v.draining) return { kind: 'sending', text: 'Sedang mengirim' }
  if (v.lastError) return { kind: 'error', text: `Pengiriman terhenti: ${v.lastError}` }
  return { kind: 'idle', text: 'Tidak ada pengiriman yang sedang berjalan.' }
}

export function sendNowState(v: { online: boolean; draining: boolean }): { disabled: boolean; reason: string | null } {
  if (!v.online) return { disabled: true, reason: 'Perangkat sedang offline. Pengiriman dilakukan saat koneksi tersedia.' }
  if (v.draining) return { disabled: true, reason: 'Sedang mengirim.' }
  return { disabled: false, reason: null }
}
KPS_EOF

put src/features/antrean/useQueue.ts <<'KPS_EOF'
import { useEffect, useMemo, useState, useSyncExternalStore } from 'react'
import { describeError } from '../katalog/catalogStore'
import { getSyncEngine } from '../sync/syncRuntime'
import { queueCountsQuery, queueQuery, type QueueCounts, type QueueData } from './queueStore'

// data bernilai null selama pembacaan pertama dari Dexie belum selesai.
export function useQueue(userId: string | null) {
  const [data, setData] = useState<QueueData | null>(null)
  const [readError, setReadError] = useState<string | null>(null)
  useEffect(() => {
    if (!userId) {
      setData(null)
      return undefined
    }
    const sub = queueQuery(userId).subscribe({
      next: (v) => {
        setData(v)
        setReadError(null)
      },
      error: (e) => setReadError(describeError(e)),
    })
    return () => sub.unsubscribe()
  }, [userId])
  return { data, readError }
}

export function useQueueCounts(userId: string | null): QueueCounts | null {
  const [counts, setCounts] = useState<QueueCounts | null>(null)
  useEffect(() => {
    if (!userId) {
      setCounts(null)
      return undefined
    }
    const sub = queueCountsQuery(userId).subscribe({ next: setCounts, error: () => setCounts(null) })
    return () => sub.unsubscribe()
  }, [userId])
  return counts
}

// Keadaan mesin (mengirim, butuh login, galat). Hitungan operasi tidak diambil dari sini.
export function useEngine() {
  const engine = useMemo(() => getSyncEngine(), [])
  const snapshot = useSyncExternalStore(engine.subscribe, engine.getSnapshot, engine.getSnapshot)
  return { engine, snapshot }
}
KPS_EOF

put src/lib/logout-warning.test.ts <<'KPS_EOF'
import 'fake-indexeddb/auto';
import { beforeEach, describe, expect, it } from 'vitest';
import { getDb } from './db';
import { planLogout } from './logout-flow';
import { countPendingOps } from './pending-ops';
import type { QueuedOp } from './queue-types';

const db = getDb();
const mk = (p: Partial<QueuedOp> & { op_id: string }): QueuedOp => ({
  op_type: 'list_delete',
  payload: { item_id: 'x' },
  status: 'pending',
  attempts: 0,
  depends_on: null,
  created_at: Date.now(),
  user_id: 'u1',
  workspace_id: 'w1',
  failure_kind: null,
  error_code: null,
  error_message: null,
  next_attempt_at: null,
  updated_at: Date.now(),
  ...p,
});

beforeEach(async () => {
  await db.ops.clear();
});

// FR-002, AK-04, BR-031: peringatan keluar mengikuti antrean yang sekarang nyata.
describe('peringatan keluar', () => {
  it('menghitung menunggu, mengirim, dan semua jenis gagal; done tidak', async () => {
    await db.ops.bulkAdd([
      mk({ op_id: 'p' }),
      mk({ op_id: 's', status: 'syncing' }),
      mk({ op_id: 'f1', status: 'failed', failure_kind: 'retry_exhausted' }),
      mk({ op_id: 'f2', status: 'failed', failure_kind: 'rejected' }),
      mk({ op_id: 'f3', status: 'failed', failure_kind: 'dependency' }),
      mk({ op_id: 'd', status: 'done' }),
    ]);
    expect(await countPendingOps()).toBe(5);
  });

  it('operasi akun lain di perangkat ini ikut terhitung karena ikut terhapus saat keluar', async () => {
    await db.ops.bulkAdd([mk({ op_id: 'a' }), mk({ op_id: 'lain', user_id: 'u2' })]);
    expect(await countPendingOps()).toBe(2);
  });

  it('teks menyatakan belum tersimpan di server dan akan hilang dari perangkat; pengguna dapat membatalkan', () => {
    const plan = planLogout(3);
    expect(plan.needsConfirm).toBe(true);
    expect(plan.message).toContain('3 perubahan yang belum tersimpan di server');
    expect(plan.message).toContain('hilang dari perangkat ini');
    expect(plan.message).not.toMatch(/sudah tersimpan|berhasil/i);
  });

  it('antrean kosong: keluar tanpa peringatan; gagal memeriksa: tetap diperingatkan', () => {
    expect(planLogout(0).needsConfirm).toBe(false);
    const unknown = planLogout(null);
    expect(unknown.needsConfirm).toBe(true);
    expect(unknown.message).toContain('belum tersimpan di server');
  });
});
KPS_EOF

put src/pages/Antrean.tsx <<'KPS_EOF'
import { useAuth } from '../auth/AuthProvider';
import { QueueScreen } from '../features/antrean/QueueScreen';

export default function Antrean() {
  const { state } = useAuth();
  if (state.status !== 'ready') return null;
  return <QueueScreen userId={state.user.id} />;
}
KPS_EOF

cat > "$STAGE/apply.py" <<'KPS_PY'
import hashlib, os, re, sys

mode, stage = sys.argv[1], sys.argv[2]
if mode not in ('check', 'apply'):
    sys.exit('mode harus check atau apply')

def norm(t):
    return t.replace('\r\n', '\n').rstrip()

def sha(t):
    return hashlib.sha256(norm(t).encode('utf-8')).hexdigest()

def read(p):
    with open(p, encoding='utf-8', newline='') as f:
        return f.read()

def die(msg):
    sys.exit('BERHENTI: ' + msg)

NEW = ['src/features/antrean/QueueNotice.tsx',
 'src/features/antrean/QueueOpCard.tsx',
 'src/features/antrean/QueueScreen.tsx',
 'src/features/antrean/queueStore.test.ts',
 'src/features/antrean/queueStore.ts',
 'src/features/antrean/queueView.test.ts',
 'src/features/antrean/queueView.ts',
 'src/features/antrean/useQueue.ts',
 'src/lib/logout-warning.test.ts',
 'src/pages/Antrean.tsx']
FULL = {}
REPLACE = [('src/features/daftar/listOverlay.ts', 'const TYPE_LABEL: Record<string, string> = {', 'export const TYPE_LABEL: Record<string, string> = {'),
 ('src/App.tsx', "import AdminArea from './pages/AdminArea';\n", "import AdminArea from './pages/AdminArea';\nimport Antrean from './pages/Antrean';\n"),
 ('src/App.tsx',
  '            <Route path="/riwayat" element={<Riwayat />} />\n',
  '            <Route path="/antrean" element={<Antrean />} />\n            <Route path="/riwayat" element={<Riwayat />} />\n'),
 ('src/components/Layout.tsx',
  "import { NAV_ITEMS, filterByRole } from '../lib/roles';\n",
  "import { ForeignQueueBanner, QueueHeaderLink } from '../features/antrean/QueueNotice';\nimport { NAV_ITEMS, filterByRole } from '../lib/roles';\n"),
 ('src/components/Layout.tsx', 'sticky top-0 z-10 flex items-baseline justify-between gap-3', 'sticky top-0 z-10 flex items-center justify-between gap-3'),
 ('src/components/Layout.tsx',
  '        <span className="truncate text-sm text-ink/75">{state.workspace.name}</span>\n',
  '        <div className="flex min-w-0 items-center gap-3">\n          <span className="truncate text-sm text-ink/75">{state.workspace.name}</span>\n          <QueueHeaderLink />\n        </div>\n'),
 ('src/components/Layout.tsx',
  '<main className="mx-auto w-full max-w-md flex-1 px-4 pb-28 pt-5">{children}</main>',
  '<main className="mx-auto w-full max-w-md flex-1 px-4 pb-28 pt-5">\n        <ForeignQueueBanner />\n        {children}\n      </main>'),
 ('src/features/daftar/ListSummaryCard.tsx', "import { formatRupiah } from '../../lib/money'\n", "import { Link } from 'react-router-dom'\nimport { formatRupiah } from '../../lib/money'\n"),
 ('src/features/daftar/ListSummaryCard.tsx',
  '      {pending ? (\n        <p role="status" className="text-sm font-semibold">\n          {pending}.\n        </p>\n      ) : null}\n',
  '      {pending ? (\n'
  '        <div>\n'
  '          <p role="status" className="text-sm font-semibold">\n'
  '            {pending}.\n'
  '          </p>\n'
  '          <Link to="/antrean" className="inline-flex min-h-12 items-center text-sm font-semibold underline">\n'
  '            Lihat antrean\n'
  '          </Link>\n'
  '        </div>\n'
  '      ) : null}\n')]
APPEND = []

# ---- pemeriksaan ----
for p in NEW:
    if os.path.exists(p):
        die('sudah ada, tidak ditimpa: ' + p)
    if not os.path.isfile(os.path.join(stage, p)):
        die('isi berkas baru tidak ditemukan di staging: ' + p)

for p, h in FULL.items():
    if not os.path.isfile(p):
        die('berkas tidak ada: ' + p)
    if sha(read(p)) != h:
        die(p + ' sudah berbeda dari versi lampiran konteks; tidak diganti. Kirim konteks terbaru.')
    if not os.path.isfile(os.path.join(stage, p)):
        die('isi pengganti tidak ditemukan di staging: ' + p)

texts = {}
def load(p):
    if p not in texts:
        if not os.path.isfile(p):
            die('berkas tidak ada: ' + p)
        t = read(p)
        if '\r' in t:
            die(p + ' memakai CRLF; patch dihentikan agar tidak merusak baris')
        texts[p] = t
    return texts[p]

for p, old, new in REPLACE:
    t = load(p)
    n = t.count(old)
    if n != 1:
        die('pola di %s harus cocok tepat 1x, ditemukan %d:\n%s' % (p, n, old))
    texts[p] = t.replace(old, new, 1)
for p, marker, text in APPEND:
    t = load(p)
    if marker in t:
        die('%s sudah memuat %s' % (p, marker))
    if not t.endswith('\n'):
        t += '\n'
    texts[p] = t + text

aside = []
informational = []

if mode == 'check':
    print('Pola patch cocok: %d ganti-utuh, %d ganti-sebagian, %d tambah-akhir, %d berkas baru.' % (len(FULL), len(REPLACE), len(APPEND), len(NEW)))
    sys.exit(0)

# ---- terapkan ----
def write(p, t):
    d = os.path.dirname(p)
    if d:
        os.makedirs(d, exist_ok=True)
    with open(p + '.tmp', 'w', encoding='utf-8', newline='') as f:
        f.write(t)
    os.replace(p + '.tmp', p)

for p in NEW:
    write(p, read(os.path.join(stage, p)))
    print('dibuat: ' + p)
for p in FULL:
    write(p, read(os.path.join(stage, p)))
    print('diganti: ' + p)
for p, t in texts.items():
    write(p, t)
    print('dipatch: ' + p)
KPS_PY

# ---------- PERIKSA POLA PATCH (belum menulis apa pun) ----------
python3 "$STAGE/apply.py" check "$STAGE"
echo "Preflight lolos."

# ---------- TERAPKAN ----------
python3 "$STAGE/apply.py" apply "$STAGE"

# ---------- VERIFIKASI ----------
echo "--- tsc ---"
npx tsc --noEmit -p .
echo "--- vitest ---"
npx vitest run
echo "SELESAI: Tahap 6C. Tempel keluaran skrip, tsc, dan vitest ke chat."

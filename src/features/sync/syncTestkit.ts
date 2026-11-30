import type { QueuedOp } from '../../lib/queue-types'

// Alat bantu uji: bukan bagian aplikasi.
let seq = 0

export function makeOp(p: Partial<QueuedOp> = {}): QueuedOp {
  seq += 1
  const created = p.created_at ?? 1_000_000 + seq
  return {
    op_id: `op-${seq}`,
    op_type: 'list_set_quantity',
    payload: { item_id: `item-${seq}`, quantity: '1' },
    status: 'pending',
    attempts: 0,
    depends_on: null,
    created_at: created,
    user_id: 'u1',
    workspace_id: 'w1',
    failure_kind: null,
    error_code: null,
    error_message: null,
    next_attempt_at: null,
    updated_at: created,
    ...p,
  }
}

export function createClock(start = 50_000_000) {
  let t = start
  return {
    now: () => t,
    advance(ms: number) {
      t += ms
    },
  }
}

export function deferred<T = void>() {
  let resolve!: (v: T) => void
  const promise = new Promise<T>((r) => {
    resolve = r
  })
  return { promise, resolve }
}

export async function waitFor(cond: () => boolean | Promise<boolean>, timeoutMs = 2000): Promise<void> {
  const start = Date.now()
  while (!(await cond())) {
    if (Date.now() - start > timeoutMs) throw new Error('waitFor: waktu habis')
    await new Promise((r) => setTimeout(r, 5))
  }
}

export function fakeTimers() {
  const scheduled: Array<{ fn: () => void; ms: number; handle: number; cleared: boolean }> = []
  return {
    scheduled,
    set(fn: () => void, ms: number): unknown {
      const handle = scheduled.length + 1
      scheduled.push({ fn, ms, handle, cleared: false })
      return handle
    },
    clear(handle: unknown) {
      const s = scheduled.find((x) => x.handle === handle)
      if (s) s.cleared = true
    },
    last() {
      return scheduled[scheduled.length - 1]
    },
  }
}

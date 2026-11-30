// Satu drain pada satu waktu (SYNC-002). Pemegang kunci saja yang boleh mengirim dan
// mengembalikan status syncing sisa sesi lama.
export type LockResult<T> = { acquired: true; value: T } | { acquired: false }

export interface DrainLock {
  run<T>(fn: () => Promise<T>): Promise<LockResult<T>>
}

export function createMemoryLock(): DrainLock {
  let held = false
  return {
    async run<T>(fn: () => Promise<T>): Promise<LockResult<T>> {
      if (held) return { acquired: false }
      held = true
      try {
        return { acquired: true, value: await fn() }
      } finally {
        held = false
      }
    },
  }
}

export interface LockManagerLike {
  request<T>(name: string, options: { ifAvailable: boolean }, callback: (lock: unknown | null) => Promise<T>): Promise<T>
}

export const DRAIN_LOCK_NAME = 'kps-sync-drain'

// navigator.locks bila ada (menjaga dua tab atau PWA dan peramban); jika tidak, kunci dalam memori.
export function createWebLock(
  manager: LockManagerLike | null | undefined,
  fallback: DrainLock = createMemoryLock(),
): DrainLock {
  if (!manager) return fallback
  return {
    run<T>(fn: () => Promise<T>): Promise<LockResult<T>> {
      return manager.request<LockResult<T>>(
        DRAIN_LOCK_NAME,
        { ifAvailable: true },
        async (lock): Promise<LockResult<T>> => (lock ? { acquired: true, value: await fn() } : { acquired: false }),
      )
    },
  }
}

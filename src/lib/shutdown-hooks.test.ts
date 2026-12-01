import 'fake-indexeddb/auto';
import { describe, expect, it, vi } from 'vitest';
import { getDb } from './db';
import { clearLocalData } from './local-data';
import { registerBeforeClear, runBeforeClear } from './shutdown-hooks';

describe('shutdown-hooks', () => {
  it('menjalankan pengait berurutan dan dapat dilepas', async () => {
    const order: string[] = [];
    const off = registerBeforeClear(() => {
      order.push('a');
    });
    const off2 = registerBeforeClear(async () => {
      order.push('b');
    });
    await runBeforeClear();
    expect(order).toEqual(['a', 'b']);
    off();
    off2();
    await runBeforeClear();
    expect(order).toEqual(['a', 'b']);
  });

  it('pengait yang gagal tidak menghentikan yang lain', async () => {
    const ran = vi.fn();
    const off1 = registerBeforeClear(() => {
      throw new Error('gagal');
    });
    const off2 = registerBeforeClear(ran);
    await runBeforeClear();
    expect(ran).toHaveBeenCalledTimes(1);
    off1();
    off2();
  });

  it('pengait yang menggantung dilewati setelah batas waktu', async () => {
    const off = registerBeforeClear(() => new Promise<void>(() => undefined));
    const started = Date.now();
    await runBeforeClear(30);
    expect(Date.now() - started).toBeLessThan(1000);
    off();
  });

  it('clearLocalData menjalankan pengait sebelum Dexie ditutup', async () => {
    const db = getDb();
    await db.open();
    let openAtHook: boolean | null = null;
    const off = registerBeforeClear(() => {
      openAtHook = getDb().isOpen();
    });
    await clearLocalData();
    off();
    expect(openAtHook).toBe(true);
  });
});

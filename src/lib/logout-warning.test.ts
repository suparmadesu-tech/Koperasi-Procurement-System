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

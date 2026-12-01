// Pekerjaan yang harus selesai sebelum data lokal dihapus (keluar akun). Contoh: menghentikan mesin
// antrean agar tidak memegang Dexie yang akan ditutup dan dihapus.
type Hook = () => Promise<void> | void;

const hooks = new Set<Hook>();

export function registerBeforeClear(hook: Hook): () => void {
  hooks.add(hook);
  return () => {
    hooks.delete(hook);
  };
}

// Setiap pengait diberi batas waktu dan galatnya diabaikan: penghapusan data lokal tetap berjalan.
export async function runBeforeClear(timeoutMs = 3000): Promise<void> {
  for (const hook of Array.from(hooks)) {
    let timer: ReturnType<typeof setTimeout> | undefined;
    const timeout = new Promise<void>((resolve) => {
      timer = setTimeout(resolve, timeoutMs);
    });
    try {
      await Promise.race([Promise.resolve().then(hook), timeout]);
    } catch {
      // pengait gagal: lanjut
    } finally {
      clearTimeout(timer);
    }
  }
}

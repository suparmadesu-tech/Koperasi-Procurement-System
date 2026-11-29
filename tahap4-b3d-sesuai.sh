#!/usr/bin/env bash
# KPS Tahap 4 B3D, patch kecil: pesan foto harus benar di dua konteks.
# Menambah barang manual (3C): penolakan membatalkan seluruh operasi, barang BELUM ditambahkan.
# Foto susulan (3D): barang sudah ada, foto tidak terpasang. Teks netral: "perubahan ini tidak diterapkan".
set -euo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

fail() { echo "BERHENTI: $1" >&2; exit 1; }
command -v python3 >/dev/null || fail "python3 tidak ditemukan"
B=src/features/belanja
[ -f "$B/sessionErrors.ts" ] || fail "$B/sessionErrors.ts tidak ada"
[ -f "$B/sessionErrors3c.test.ts" ] || fail "$B/sessionErrors3c.test.ts tidak ada"

python3 - <<'PY'
import sys
B = "src/features/belanja/"
EDITS = {
  B + "sessionErrors.ts": [
    ("  KPS_PHOTO_NOT_FOUND: 'Berkas foto belum ada di penyimpanan, jadi foto tidak terpasang. Unggah ulang fotonya.',",
     "  KPS_PHOTO_NOT_FOUND: 'Berkas foto belum ada di penyimpanan, jadi perubahan ini tidak diterapkan. Unggah ulang fotonya.',"),
    ("  KPS_INVALID_PHOTO_PATH: 'Lokasi foto tidak valid, jadi foto tidak terpasang. Unggah ulang fotonya.',",
     "  KPS_INVALID_PHOTO_PATH: 'Lokasi foto tidak valid, jadi perubahan ini tidak diterapkan. Unggah ulang fotonya.',"),
  ],
  B + "sessionErrors3c.test.ts": [
    ("      KPS_PHOTO_NOT_FOUND: 'foto tidak terpasang',",
     "      KPS_PHOTO_NOT_FOUND: 'tidak diterapkan',"),
    ("    expect(sessionMessageForCode('KPS_PHOTO_NOT_FOUND')).toContain('foto tidak terpasang')",
     "    expect(sessionMessageForCode('KPS_PHOTO_NOT_FOUND')).toContain('tidak diterapkan')"),
    ("    expect(sessionMessageForCode('KPS_INVALID_PHOTO_PATH')).toContain('foto tidak terpasang')",
     "    expect(sessionMessageForCode('KPS_INVALID_PHOTO_PATH')).toContain('tidak diterapkan')"),
  ],
}
data = {}
for path, edits in EDITS.items():
    s = open(path, encoding="utf-8").read()
    for old, new in edits:
        n = s.count(old)
        if n != 1:
            sys.exit("BERHENTI: %s: pola cocok %d kali (harus 1): %r" % (path, n, old))
        s = s.replace(old, new)
    data[path] = s
for path, s in data.items():
    open(path, "w", encoding="utf-8").write(s)
PY

echo "Selesai. Jalankan: npx tsc --noEmit -p . && npx vitest run"

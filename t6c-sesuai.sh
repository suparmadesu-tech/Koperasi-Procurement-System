#!/usr/bin/env bash
# KPS Tahap 6C, patch kecil: uji waktu jangan bergantung pada locale/ICU perangkat.
# Node di HP menampilkan 14:05, peramban Indonesia menampilkan 14.05. Kode benar; yang rapuh ujinya.
set -euo pipefail
cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

die() { echo "BERHENTI: $*" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || die "python3 tidak ditemukan"
F=src/features/antrean/queueView.test.ts
[ -f "$F" ] || die "$F tidak ada"

python3 - "$F" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
if "\r" in s:
    sys.exit("BERHENTI: %s memakai CRLF" % p)
old = "expect(s.nextText).toContain('14.05 WIB')"
new = "expect(s.nextText).toMatch(/14[.:]05 WIB/)"
n = s.count(old)
if n != 1:
    sys.exit("BERHENTI: pola cocok %d kali (harus 1): %r" % (n, old))
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
PY

echo "Selesai. Jalankan: npx tsc --noEmit -p . && npx vitest run"

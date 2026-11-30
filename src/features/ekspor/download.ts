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

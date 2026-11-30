import { useState } from 'react'
import { useAuth } from '../../auth/AuthProvider'
import { btnPrimary, btnSecondary } from '../../components/ui'
import { useOnline } from '../katalog/useOnline'
import { downloadTextFile } from './download'
import { canExport, csvFiles, exportStamp, formatExportedClock, jsonFile, type ExportFile } from './exportLogic'
import { useExport } from './useExport'

// Kontrol ekspor hanya untuk Admin; Anggota tidak melihat apa pun (FR-044).
export function ExportPanel({ workspaceId }: { workspaceId: string }) {
  const { state } = useAuth()
  if (state.status !== 'ready' || !canExport(state.role)) return null
  return <ExportBody workspaceId={workspaceId} />
}

function ExportBody({ workspaceId }: { workspaceId: string }) {
  const online = useOnline()
  const { state, run } = useExport(workspaceId)
  const [saveError, setSaveError] = useState<string | null>(null)
  const loading = state.phase === 'loading'

  const save = (file: ExportFile) => {
    try {
      downloadTextFile(file.fileName, file.content, file.mime)
      setSaveError(null)
    } catch {
      setSaveError('Berkas tidak dapat diunduh di perangkat ini.')
    }
  }

  return (
    <section aria-labelledby="ekspor-judul" className="mt-8 space-y-3 rounded-md bg-white p-4 ring-1 ring-black/20">
      <h2 id="ekspor-judul" className="font-semibold">
        Ekspor data
      </h2>
      <p className="text-sm">
        Cadangan data workspace dari server: katalog, kategori, satuan, daftar kebutuhan, sesi, dan barang sesi.
        Berkas foto tidak ikut diekspor. Sesi yang dibatalkan ikut dengan statusnya, dan barang sesi yang dihapus
        pengguna ikut dengan nilai deleted_at.
      </p>
      {!online ? (
        <p role="status" className="text-sm">
          Offline. Ekspor memerlukan koneksi internet.
        </p>
      ) : null}

      <div className="flex flex-col gap-3">
        <button
          type="button"
          className={btnSecondary}
          disabled={!online || loading}
          aria-busy={loading && state.format === 'json'}
          onClick={() => void run('json')}
        >
          Ekspor JSON (satu berkas)
        </button>
        <button
          type="button"
          className={btnSecondary}
          disabled={!online || loading}
          aria-busy={loading && state.format === 'csv'}
          onClick={() => void run('csv')}
        >
          Ekspor CSV (satu berkas per tabel)
        </button>
      </div>

      <div role="status" aria-live="polite" className="min-h-5 text-sm">
        {loading ? 'Mengekspor dari server...' : null}
      </div>

      {state.phase === 'error' ? (
        <div role="alert" className="space-y-3 text-sm">
          <p>{state.failure.message}</p>
          {state.failure.canRetry ? (
            <button
              type="button"
              className={btnSecondary}
              disabled={!online || loading}
              onClick={() => void run(state.format)}
            >
              Coba lagi
            </button>
          ) : null}
        </div>
      ) : null}

      {state.phase === 'done' ? <ExportDone state={state} onSave={save} /> : null}

      {saveError ? (
        <p role="alert" className="text-sm">
          {saveError}
        </p>
      ) : null}
    </section>
  )
}

function ExportDone({
  state,
  onSave,
}: {
  state: Extract<ReturnType<typeof useExport>['state'], { phase: 'done' }>
  onSave: (file: ExportFile) => void
}) {
  const stamp = exportStamp(state.answer.exportedAt)
  const clock = formatExportedClock(state.answer.exportedAt)
  return (
    <div className="space-y-3">
      <p className="text-sm">{clock ? `Diekspor dari server pukul ${clock} WIB.` : 'Diekspor dari server.'}</p>
      {state.format === 'json' ? (
        (() => {
          const file = jsonFile(state.answer, stamp)
          return (
            <div className="space-y-1">
              <button type="button" className={btnPrimary} onClick={() => onSave(file)}>
                Unduh berkas JSON
              </button>
              <p className="break-all text-xs text-ink/75">{file.fileName}</p>
            </div>
          )
        })()
      ) : (
        <ul aria-label="Berkas CSV per tabel" className="space-y-3">
          {csvFiles(state.answer, stamp).map((f) => (
            <li key={f.table} className="space-y-1">
              <button type="button" className={`${btnSecondary} w-full`} onClick={() => onSave(f)}>
                Unduh {f.label} (CSV)
              </button>
              <p className="break-all text-xs text-ink/75">{f.fileName}</p>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}

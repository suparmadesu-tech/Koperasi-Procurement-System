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

const BOTH = ['kps_start_session', 'kps_end_session', 'kps_cancel_session']

// Data lokal mana yang perlu diselaraskan setelah server menjawab (SYNC-009).
export function refreshTargets(opTypes: readonly string[]): { list: boolean; session: boolean } {
  let list = false
  let session = false
  for (const t of opTypes) {
    if (BOTH.includes(t)) {
      list = true
      session = true
    } else if (t.startsWith('list_') || t === 'add_catalog_to_list') {
      list = true
    } else if (t.startsWith('session_') || t === 'kps_add_catalog_to_session') {
      session = true
    } else {
      // tipe tidak dikenal: selaraskan keduanya, lebih aman daripada tertinggal
      list = true
      session = true
    }
  }
  return { list, session }
}

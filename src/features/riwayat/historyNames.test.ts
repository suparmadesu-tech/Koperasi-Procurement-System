import { describe, expect, it } from 'vitest'
import type { SessionRow } from '../belanja/types'
import { buildHistoryDetail, buildNameMap, nameIds } from './historyView'

function session(p: Partial<SessionRow> = {}): SessionRow {
  return {
    id: '00000000-0000-4000-8000-00000000000a',
    workspace_id: 'w',
    status: 'completed',
    started_by: 'u1',
    started_at: '2026-11-01T01:00:00Z',
    ended_by: 'u2',
    ended_at: '2026-11-01T03:00:00Z',
    total_estimate: '1000',
    unpriced_items_at_start: 0,
    total_actual: '800',
    unpriced_items_purchased: 0,
    created_at: '2026-11-01T01:00:00Z',
    updated_at: '2026-11-01T03:00:00Z',
    ...p,
  }
}

describe('buildNameMap', () => {
  it('memangkas nama dan membuang baris tanpa nama atau bentuk salah', () => {
    const map = buildNameMap([
      { id: 'u1', full_name: '  Sari  ' },
      { id: 'u2', full_name: '   ' },
      { id: 'u3', full_name: null },
      { id: 4, full_name: 'Angka' },
      { full_name: 'Tanpa id' },
      null,
      'teks',
    ])
    expect(map).toEqual({ u1: 'Sari' })
  })

  it('bukan larik menghasilkan peta kosong', () => {
    expect(buildNameMap(null)).toEqual({})
    expect(buildNameMap(undefined)).toEqual({})
    expect(buildNameMap({ id: 'u1', full_name: 'X' })).toEqual({})
  })
})

describe('nameIds', () => {
  it('ID unik tanpa null', () => {
    expect(nameIds(session({ started_by: 'u1', ended_by: 'u1' }))).toEqual(['u1'])
    expect(nameIds(session({ started_by: null, ended_by: 'u2' }))).toEqual(['u2'])
    expect(nameIds(session({ started_by: null, ended_by: null }))).toEqual([])
  })
})

describe('fallback nama pengguna di detail', () => {
  it('baris profil tidak terbaca (peta kosong): nama kosong, tidak ditebak', () => {
    const v = buildHistoryDetail(session(), [], buildNameMap([]))!
    expect(v.startedByName).toBeNull()
    expect(v.endedByName).toBeNull()
  })

  it('nama kosong atau hanya spasi dianggap tidak tersedia', () => {
    const v = buildHistoryDetail(session(), [], buildNameMap([{ id: 'u1', full_name: ' ' }]))!
    expect(v.startedByName).toBeNull()
  })

  it('satu nama terbaca, satu tidak', () => {
    const v = buildHistoryDetail(session(), [], buildNameMap([{ id: 'u2', full_name: 'Budi' }]))!
    expect(v.startedByName).toBeNull()
    expect(v.endedByName).toBe('Budi')
  })
})

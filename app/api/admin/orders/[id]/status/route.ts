import { NextRequest, NextResponse } from 'next/server'
import { supabaseAdmin } from '@/lib/supabase-admin'
import { getAdminContext, getCurrentUser } from '@/lib/tenant'

// Schimbarea statusului unei comenzi — doar pe server (înlocuiește update-ul anon din browser).
// Acces: utilizator logat cu rol (super_admin / admin / operator) în workspace-ul activ;
// comanda trebuie să aparțină acelui workspace.
const STATUSES = ['new', 'confirmed', 'in_production', 'shipped', 'delivered', 'cancelled'] as const
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

function sameOrigin(request: NextRequest): boolean {
  const site = request.headers.get('sec-fetch-site')
  if (site && site !== 'same-origin') return false
  const origin = request.headers.get('origin')
  if (!origin) return true // fără Origin: nu e o cerere cross-site dintr-un browser modern
  const host = request.headers.get('x-forwarded-host') ?? request.headers.get('host')
  try {
    return !!host && new URL(origin).host.toLowerCase() === host.split(',')[0].trim().toLowerCase()
  } catch {
    return false
  }
}

export async function POST(request: NextRequest, { params }: { params: Promise<{ id: string }> }) {
  const ctx = await getAdminContext()
  if (!ctx) {
    const user = await getCurrentUser()
    return user
      ? NextResponse.json({ error: 'Fără drepturi' }, { status: 403 })
      : NextResponse.json({ error: 'Neautorizat' }, { status: 401 })
  }
  // Doar aceeași origine (apărare în adâncime peste cookie-ul SameSite=Lax).
  if (!sameOrigin(request)) {
    return NextResponse.json({ error: 'Fără drepturi' }, { status: 403 })
  }
  // Doar JSON (tip MIME exact): un formular de pe alt site nu poate trimite application/json fără CORS.
  const mime = (request.headers.get('content-type') ?? '').split(';')[0].trim().toLowerCase()
  if (mime !== 'application/json') {
    return NextResponse.json({ error: 'Cerere invalidă' }, { status: 415 })
  }
  const { id } = await params
  if (!UUID_RE.test(id)) {
    return NextResponse.json({ error: 'Comandă inexistentă' }, { status: 404 })
  }
  let body: unknown
  try {
    body = await request.json()
  } catch {
    return NextResponse.json({ error: 'Cerere invalidă' }, { status: 400 })
  }
  const status = (body as { status?: unknown } | null)?.status
  if (typeof status !== 'string' || !(STATUSES as readonly string[]).includes(status)) {
    return NextResponse.json({ error: 'Status invalid' }, { status: 400 })
  }
  // Schimbarea trece prin funcția SQL set_order_status: verifică rolul actorului în workspace și lasă
  // istoricul să rețină cine a schimbat statusul (order_status_history.changed_by).
  const { data, error } = await supabaseAdmin.rpc('set_order_status', {
    p_order_id: id,
    p_workspace_id: ctx.workspaceId,
    p_status: status,
    p_actor_id: ctx.userId,
  })
  if (error) {
    console.error('[orders/status]', error.code, error.message)
    if (error.code === '42501') return NextResponse.json({ error: 'Fără drepturi' }, { status: 403 })
    if (error.code === 'ST409') return NextResponse.json({ error: 'Tranziție nepermisă' }, { status: 409 })
    return NextResponse.json({ error: 'Eroare la salvare' }, { status: 500 })
  }
  if (!data) return NextResponse.json({ error: 'Comandă inexistentă' }, { status: 404 })
  return NextResponse.json({ id, status: data })
}

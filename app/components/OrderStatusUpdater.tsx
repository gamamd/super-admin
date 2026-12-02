'use client'

import { useState } from 'react'
import { canTransition } from '@/lib/order-status'

const STATUSES = [
  { value: 'new', label: 'Nouă', color: '#fef3c7', text: '#92400e' },
  { value: 'confirmed', label: 'Confirmată', color: '#dbeafe', text: '#1e40af' },
  { value: 'in_production', label: 'În producție', color: '#ede9fe', text: '#5b21b6' },
  { value: 'shipped', label: 'Expediată', color: '#d1fae5', text: '#065f46' },
  { value: 'delivered', label: 'Livrată', color: '#f0fdf4', text: '#14532d' },
  { value: 'cancelled', label: 'Anulată', color: '#fee2e2', text: '#991b1b' },
]

export default function OrderStatusUpdater({ orderId, currentStatus }: { orderId: string, currentStatus: string }) {
  const [status, setStatus] = useState(currentStatus)
  const [loading, setLoading] = useState(false)
  const [saved, setSaved] = useState(false)
  const [err, setErr] = useState('')

  async function updateStatus(newStatus: string) {
    setLoading(true)
    // Doar prin server (RLS nu mai permite update din browser).
    setErr('')
    let ok = false
    let code = 0
    try {
      const res = await fetch(`/api/admin/orders/${encodeURIComponent(orderId)}/status`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ status: newStatus }),
      })
      ok = res.ok
      code = res.status
    } catch {
      ok = false
    }

    if (!ok) {
      setErr(
        code === 401 ? 'Sesiunea a expirat. Reîncarcă pagina și autentifică-te din nou.'
        : code === 404 ? 'Comanda nu e în workspace-ul activ. Reîncarcă pagina.'
        : code === 409 ? 'Schimbarea de status nu e permisă din starea curentă. Reîncarcă pagina.'
        : code === 403 ? 'Nu ai drepturi pentru această acțiune.'
        : 'Statusul nu s-a salvat. Încearcă din nou.'
      )
    }

    if (ok) {
      setStatus(newStatus)
      setSaved(true)
      setTimeout(() => setSaved(false), 2000)
    }
    setLoading(false)
  }

  const current = STATUSES.find(s => s.value === status)

  return (
    <div className="p-8 sticky top-8"
      style={{ background: "var(--surface)", border: "1px solid var(--border)" }}>
      <h2 className="text-lg font-medium mb-6" style={{ color: "var(--text-primary)" }}>
        Status comandă
      </h2>
      <div className="inline-block px-3 py-1 text-sm mb-8"
        style={{ background: current?.color, color: current?.text }}>
        {current?.label}
      </div>
      <div className="flex flex-col gap-3">
        {STATUSES.map((s) => (
          <button
            key={s.value}
            onClick={() => updateStatus(s.value)}
            disabled={loading || !canTransition(status, s.value)}
            className="w-full py-3 text-sm font-medium transition-opacity hover:opacity-80 disabled:opacity-40"
            title={s.value === status ? 'Status curent' : canTransition(status, s.value) ? undefined : 'Tranziție nepermisă din statusul curent'}
            style={{
              background: s.value === status ? s.color : "var(--background)",
              color: s.value === status ? s.text : "var(--text-secondary)",
              border: `1px solid ${s.value === status ? s.color : "var(--border)"}`
            }}>
            {s.label}
          </button>
        ))}
      </div>
      {saved && (
        <p className="text-sm mt-4 text-center" style={{ color: '#065f46' }}>
          ✓ Status actualizat
        </p>
      )}
      {err && (
        <p role="alert" className="text-sm mt-4 text-center" style={{ color: '#991b1b' }}>
          {err}
        </p>
      )}
    </div>
  )
}

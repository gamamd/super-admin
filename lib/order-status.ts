// Tranziții permise între statusurile comenzii. Sursa adevărului e funcția SQL set_order_status
// (supabase/sql/2026-12-02-pas-2-reparatie-11-tranzitii-status.sql); lista de aici doar dezactivează butoanele în UI.
// Dacă se schimbă una, se schimbă și cealaltă (testul SQL pas-2-reparatie-11-tranzitii.sql acoperă matricea completă).
export const ORDER_TRANSITIONS: Record<string, readonly string[]> = {
  new: ['confirmed', 'cancelled'],
  confirmed: ['in_production', 'new', 'cancelled'],
  in_production: ['shipped', 'confirmed', 'cancelled'],
  shipped: ['delivered', 'in_production', 'cancelled'],
  delivered: [],
  cancelled: [],
}

export function canTransition(from: string, to: string): boolean {
  return (ORDER_TRANSITIONS[from] ?? []).includes(to)
}

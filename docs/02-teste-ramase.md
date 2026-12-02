# Teste rămase

Toate testele deschise, dintr-un singur loc. Se bifează `[x]` + dată + rezultat când e confirmat; apoi se actualizează și fișierul capitolului. Cod nou sau modificat = ⚠️ NETESTAT până la confirmare.

## 25.11.2026 — Pasul 2 (schema DB gama): rulat în producție, netestat în aplicație
- [x] 73 de atacuri locale + 73 pe baza reală (72 trec; 1 e bug-ul de status de mai jos) · concurență pe ultimul stoc ✅
- [x] Header (coș), editor poze și selector workspace verificate după `fix-eslint` (preview + producție)
- [ ] 🛠 Migrare de reparație pas 2 (echipa roșie, trecerea 2: R1–R7, 2 × 🟠) + a treia trecere; înainte de pasul 5
- [x] Aliniere status comenzi (02.12.2026): codul folosește valorile din `orders_status_check`; testat pe preview Vercel — 6 statusuri OK, istoric corect, final `cancelled` (comanda de test `ORD-1796184050714`). În `main` din 02.12.2026 (`c063551`). Netestat încă pe adresa live: schimbare status pe o comandă reală.
- [ ] Trecerea 2 în practică (preview Vercel, mod test) — cere cod care folosește schema (pașii 3 și 5); până atunci pasul 2 nu poate fi 🛡
- [ ] Aprobarea lui Sergiu pentru pasul 2 (fundal verde + 🛡)
- [x] Reconfirmat în aplicație pe preview (02.12.2026, același Supabase ca producția): checkout anon → comandă salvată (de 2 ori, Landing #3); schimbare status admin → rânduri în `order_status_history`, cu `changed_by` completat (reparația 9).

## 02.12.2026 — Statusuri comenzi + „cine” în istoric (reparația 9)
- [x] PG 17 local: suita `pas-2-reparatie-9-atacuri.sql` 58/58; 4 mutații introduse intenționat, toate prinse; cursă cu 2 actori în paralel fără încrucișări; suitele vechi neschimbate (N19 actualizat: `service_role` execută și `set_order_status`).
- [x] Producție (citire): `set_order_status` DEFINER cu `search_path` fixat, EXECUTE doar `service_role`; 0 funcții executabile de anon/authenticated; triggere active; setări de rol = doar `statement_timeout`.
- [x] Preview Vercel: comandă `ORD-1796188395356` prin toate statusurile, 5 rânduri de istoric, toate cu `changed_by` = super_admin.
- [ ] Fișierele `pas-2-reparatie-9-atacuri.sql` (+ N19 actualizat), `pas-2-reparatie-8-atacuri.sql` și `…-8-escaladare.sh` de pus în `supabase/sql/tests/` pe `pas-2-reparatii-sql` (clona din sesiune le are doar local).
- [ ] Date de test rămase în Landing #3: 2 comenzi „TEST Claude” și produsul `test-claude`; de șters doar cu aprobarea lui Sergiu (comenzile confirmate sunt înghețate, ștergerea cere pas special).

## 21.11.2026 — Site gama.md (cap. 13): începem înregistrarea
- Niciun cod nou încă pentru site. Primele teste intră aici după auditul codului existent.
- La lansare (obligatoriu înainte de plăți și checkout live): teste adversariale pe plăți, checkout și comenzi — vezi [11-testare.md](proiecte/11-testare.md).

## Refăcut 05.10.2026 (`b466674`) — netestat
Lucrul local din 17.06 s-a pierdut; refăcut direct în GitHub. Se testează pe `super-admin-six-bice.vercel.app`.
- [ ] Crop per poză (`CropModal.tsx`) — raport de aspect corect după mărimea aleasă
- [ ] Crop: rotire cadru portret/peisaj; schimbarea mărimii resetează crop-ul
- [ ] Multi-photo → coș: fiecare poză = item separat, cu miniatura cropată (sau originală)
- [ ] Pagina `/ro/cos` afișează miniaturile
- [ ] Header: counter coș fără eroare de hidratare

## Funcționalități existente — de confirmat în producție
- [ ] Checkout → comandă salvată în Supabase pe workspace-ul corect
- [ ] Admin: schimbare status comandă live (adresa de producție; pe preview e confirmat 02.12.2026)
- [ ] Selector workspace: date izolate per workspace (i-PrintSmart / Gama / Landing #3)
- [ ] Login redirect `/ro/auth?redirect=…` → `/ro/admin`
- [ ] Rute `/ru` și `/en` — fără texte lipsă

## Infrastructură
- [x] `vercel.json`: un commit doar în `docs/` NU pornește build (verificat la commit-ul docs din 05.10.2026)

## Pre-lansare
Lista completă: [11-testare.md](proiecte/11-testare.md).

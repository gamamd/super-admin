# Teste rămase

Toate testele deschise, dintr-un singur loc. Se bifează `[x]` + dată + rezultat când e confirmat; apoi se actualizează și fișierul capitolului. Cod nou sau modificat = ⚠️ NETESTAT până la confirmare.

## 25.11.2026 — Pasul 2 (schema DB gama): rulat în producție, netestat în aplicație
- [x] 73 de atacuri locale + 73 pe baza reală (72 trec; 1 e bug-ul de status de mai jos) · concurență pe ultimul stoc ✅
- [x] Header (coș), editor poze și selector workspace verificate după `fix-eslint` (preview + producție)
- [x] 01.12.2026 Migrări de reparație pas 2 (R1–R7, N8–N14, N15, N16, N17, N19, N20) scrise în repo și retestate local (Postgres 16, bază nouă, ordinea din fișiere): 74 + 46 + 34 + 17 + 12 + 21 + 27 + 31 teste, concurență 5/5, re-rulare fără erori. Două treceri independente (agent separat, 01.12.2026): fără 🔴; defectele găsite sunt reparate în N20 sau notate ca reguli pentru pasul 5.
- [x] 01.12.2026 Aplicat în producție Supabase (proiect `super-admin`, PG 17) de Claude, la cererea lui Sergiu: dry-run în tranzacție anulată (ok), apoi migrarea atomică `pas_2_reparatii_R1_N20` + `pas_2_reparatie_8_N21_maintain` (R1–R7, N8–N14, N15, N16, N17, N19, N20, N21). Verificat pe loc: `service_role` execută doar `rezerva_stoc`/`elibereaza_stoc`; anon/authenticated 0 funcții; 0 granturi TRUNCATE/TRIGGER/MAINTAIN; fără CREATE pe `public`; orders pentru anon: INSERT, SELECT; checkout anon (inserare) OK; TRUNCATE, LOCK TABLE, RPC din anon refuzate; schimbare status service_role scrie istoric; email înghețat refuzat (smoke test în tranzacție anulată). Fără backup (plan gratuit); starea veche = `2026-11-25-pas-2-schema-gama.sql`.
- [ ] 🛡 pas 2: doar cu aprobarea explicită a lui Sergiu; încă netestat în aplicație (pasul 5 e primul care apelează `rezerva_stoc`)
- [x] 01.12.2026 Verificat în producție: RLS activ pe toate tabelele (inclusiv `orders`), 0 roluri externe cu CREATE pe vreo schemă, `pg_db_role_setting` fără `service_role` (D1 curat), `anon` are `statement_timeout=3s`, `authenticated` 8s
- [ ] Rămas în Supabase real: drepturi implicite ale lui `supabase_admin` (TRUNCATE/TRIGGER pe tabele noi create de el), parola scursă (Auth → „Leaked password protection”, de activat de Sergiu), funcții DEFINER ale lui `postgres` din alte scheme apelabile din afară, publicația `supabase_realtime`
- [x] 02.12.2026 `revoke execute on function public.rls_auto_enable() from public, anon, authenticated, service_role` aplicat în producție (Sergiu: „rulează tu tot atent”) și verificat în tranzacție anulată: tabel nou primește RLS automat, event trigger `ensure_rls` activ, anon/authenticated fără EXECUTE. Rollback: `grant execute on function public.rls_auto_enable() to public, anon, authenticated, service_role;`.
- [x] Aliniere status comenzi (02.12.2026): codul folosește valorile din `orders_status_check`; testat pe preview Vercel — 6 statusuri OK, istoric corect, final `cancelled` (comanda de test `ORD-1796184050714`). În `main` din 02.12.2026 (`c063551`). Netestat încă pe adresa live: schimbare status pe o comandă reală.
- [ ] Trecerea 2 în practică (preview Vercel, mod test) — cere cod care folosește schema (pașii 3 și 5); până atunci pasul 2 nu poate fi 🛡
- [ ] Aprobarea lui Sergiu pentru pasul 2 (fundal verde + 🛡)
- [x] Reconfirmat în aplicație pe preview (02.12.2026, același Supabase ca producția): checkout anon → comandă salvată (de 2 ori, Landing #3); schimbare status admin → rânduri în `order_status_history`, cu `changed_by` completat (reparația 9).

## 02.12.2026 — Statusuri comenzi + „cine” în istoric (reparația 9)
- [x] PG 17 local: suita `pas-2-reparatie-9-atacuri.sql` 58/58; 4 mutații introduse intenționat, toate prinse; cursă cu 2 actori în paralel fără încrucișări; suitele vechi neschimbate (N19 actualizat: `service_role` execută și `set_order_status`).
- [x] Producție (citire): `set_order_status` DEFINER cu `search_path` fixat, EXECUTE doar `service_role`; 0 funcții executabile de anon/authenticated; triggere active; setări de rol = doar `statement_timeout`.
- [x] Preview Vercel: comandă `ORD-1796188395356` prin toate statusurile, 5 rânduri de istoric, toate cu `changed_by` = super_admin.
- [x] Fișierele de test (`pas-2-reparatie-8-atacuri.sql` 258/0, `…-8-escaladare.sh` 37 OK, `…-9-atacuri.sql` 58/0, N19 actualizat 27/0, `run.sh`, `parity.sql`) sunt în `supabase/sql/tests/` (commit `100026e`, în `main` prin merge-ul `pas-2-reparatii-sql`).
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

- [x] 02.12.2026 — reparația 10: revocat grant-urile moarte ale rolului anon (9 tabele fără politici anon + INSERT pe categories/products/workspaces); verificat: anon încă citește products/categories/workspaces; checkout (INSERT orders) neatins. Migrare aplicată în producție: `pas_2_reparatie_10_anon_revoke`.

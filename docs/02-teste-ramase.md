# Teste rămase

Toate testele deschise, dintr-un singur loc. Se bifează `[x]` + dată + rezultat când e confirmat; apoi se actualizează și fișierul capitolului. Cod nou sau modificat = ⚠️ NETESTAT până la confirmare.

## 25.11.2026 — Pasul 2 (schema DB gama): rulat în producție, netestat în aplicație
- [x] 73 de atacuri locale + 73 pe baza reală (72 trec; 1 e bug-ul de status de mai jos) · concurență pe ultimul stoc ✅
- [x] Header (coș), editor poze și selector workspace verificate după `fix-eslint` (preview + producție)
- [x] 01.12.2026 Migrări de reparație pas 2 (R1–R7, N8–N14, N15, N16, N17, N19, N20) scrise în repo și retestate local (Postgres 16, bază nouă, ordinea din fișiere): 74 + 46 + 34 + 17 + 12 + 21 + 27 + 31 teste, concurență 5/5, re-rulare fără erori. Două treceri independente (agent separat, 01.12.2026): fără 🔴; defectele găsite sunt reparate în N20 sau notate ca reguli pentru pasul 5.
- [x] 01.12.2026 Aplicat în producție Supabase (proiect `super-admin`, PG 17) de Claude, la cererea lui Sergiu: dry-run în tranzacție anulată (ok), apoi migrarea atomică `pas_2_reparatii_R1_N20` + `pas_2_reparatie_8_N21_maintain` (R1–R7, N8–N14, N15, N16, N17, N19, N20, N21). Verificat pe loc: `service_role` execută doar `rezerva_stoc`/`elibereaza_stoc`; anon/authenticated 0 funcții; 0 granturi TRUNCATE/TRIGGER/MAINTAIN; fără CREATE pe `public`; orders pentru anon: INSERT, SELECT; checkout anon (inserare) OK; TRUNCATE, LOCK TABLE, RPC din anon refuzate; schimbare status service_role scrie istoric; email înghețat refuzat (smoke test în tranzacție anulată). Fără backup (plan gratuit); starea veche = `2026-11-25-pas-2-schema-gama.sql`.
- [x] 🛡 pas 2: aprobat explicit de Sergiu la 02.12.2026 („Aprob pasul 2”). Rămâne netestat în aplicație doar `rezerva_stoc` (primul apel în pasul 5).
- [x] 01.12.2026 Verificat în producție: RLS activ pe toate tabelele (inclusiv `orders`), 0 roluri externe cu CREATE pe vreo schemă, `pg_db_role_setting` fără `service_role` (D1 curat), `anon` are `statement_timeout=3s`, `authenticated` 8s
- [ ] Rămas în Supabase real: drepturi implicite ale lui `supabase_admin` (TRUNCATE/TRIGGER pe tabele noi create de el), parola scursă (Auth → „Leaked password protection”, de activat de Sergiu), funcții DEFINER ale lui `postgres` din alte scheme apelabile din afară, publicația `supabase_realtime`
- [x] 02.12.2026 `revoke execute on function public.rls_auto_enable() from public, anon, authenticated, service_role` aplicat în producție (Sergiu: „rulează tu tot atent”) și verificat în tranzacție anulată: tabel nou primește RLS automat, event trigger `ensure_rls` activ, anon/authenticated fără EXECUTE. Rollback: `grant execute on function public.rls_auto_enable() to public, anon, authenticated, service_role;`.
- [x] Aliniere status comenzi (02.12.2026): codul folosește valorile din `orders_status_check`; testat pe preview Vercel — 6 statusuri OK, istoric corect, final `cancelled` (comanda de test `ORD-1796184050714`). În `main` din 02.12.2026 (`c063551`). Netestat încă pe adresa live: schimbare status pe o comandă reală.
- [ ] Trecerea 2 în practică (preview Vercel, mod test) — cere cod care folosește schema (pașii 3 și 5); până atunci pasul 2 nu poate fi 🛡
- [x] Aprobarea lui Sergiu pentru pasul 2 (fundal verde + 🛡) — 02.12.2026
- [x] Reconfirmat în aplicație pe preview (02.12.2026, același Supabase ca producția): checkout anon → comandă salvată (de 2 ori, Landing #3); schimbare status admin → rânduri în `order_status_history`, cu `changed_by` completat (reparația 9).

## 02.12.2026 — Statusuri comenzi + „cine” în istoric (reparația 9)
- [x] PG 17 local: suita `pas-2-reparatie-9-atacuri.sql` 58/58; 4 mutații introduse intenționat, toate prinse; cursă cu 2 actori în paralel fără încrucișări; suitele vechi neschimbate (N19 actualizat: `service_role` execută și `set_order_status`).
- [x] Producție (citire): `set_order_status` DEFINER cu `search_path` fixat, EXECUTE doar `service_role`; 0 funcții executabile de anon/authenticated; triggere active; setări de rol = doar `statement_timeout`.
- [x] Preview Vercel: comandă `ORD-1796188395356` prin toate statusurile, 5 rânduri de istoric, toate cu `changed_by` = super_admin.
- [x] Fișierele de test (`pas-2-reparatie-8-atacuri.sql` 258/0, `…-8-escaladare.sh` 37 OK, `…-9-atacuri.sql` 58/0, N19 actualizat 27/0, `run.sh`, `parity.sql`) sunt în `supabase/sql/tests/` (commit `100026e`, în `main` prin merge-ul `pas-2-reparatii-sql`).
- [x] Date de test șterse cu aprobarea lui Sergiu (02.12.2026): Landing #3 (2 comenzi „TEST Claude” + produsul `test-claude`) și comanda live `ORD-1796192083075` (i-printsmart). Metoda: tranzacție cu `session_replication_role = replica` local (comenzile cu status ≠ new sunt înghețate), ștergere manuală a dependențelor, filtrat pe id + workspace + număr; după: 5 comenzi reale, 18 trigger-e active.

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

## 02.12.2026 — Test live + reguli de tranziție (reparația 11) + igienă anon (reparația 10)
- [x] Test pe adresa live (`super-admin-six-bice.vercel.app`, i-printsmart): comandă `ORD-1796192083075` prin toate cele 6 statusuri; 5 rânduri de istoric, toate cu `changed_by`; final `cancelled`. Comanda a fost ștearsă după.
- [x] Reparația 10 (aplicată în producție, `pas_2_reparatie_10_anon_revoke`): scoase grant-urile moarte ale lui `anon` (9 tabele fără politici + INSERT pe categories/products/workspaces). Verificat: anon citește produse/categorii/workspace-uri, checkout neatins.
- [x] Reparația 11 (reguli de tranziție, în repo; de aplicat în producție): înainte un pas (new→confirmed→in_production→shipped→delivered), corectare un pas înapoi doar între statusurile active, anulare din new/confirmed/in_production/shipped; `delivered` și `cancelled` terminale; același status/salt peste pași refuzat (SQLSTATE ST409 → API 409). Impuse în `set_order_status` (cu `FOR UPDATE`), nu în trigger. Teste PG 17: suita nouă `pas-2-reparatie-11-tranzitii.sql` 129/0 (matrice 7×6), mutații prinse; suitele 8 (258), 9 (58, actualizată), 6 (27) și escaladare (37) verzi.
- [ ] Leaked password protection: încercat 02.12.2026 — Supabase refuză („available on Pro Plans and up”); proiectul `super-admin` e pe Free. Decizia lui Sergiu (02.12.2026): se rulează pe Free deocamdată; Pro (25 $/lună) se ia cel târziu înainte de lansare (backup-uri zilnice, fără pauză automată, parole scurse). Până atunci: export manual al bazei înainte de pași mari și verificarea dimensiunii bazei după fiecare sync (limită Free 500 MB).

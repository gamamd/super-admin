# Super Admin — documentație proiect

Platformă SaaS multi-tenant (Next.js + Supabase) — fundația tehnică pentru toate afacerile: gama.md (prioritate curentă), i-PrintSmart (în pauză), Landing #3.
Detaliile fiecărui capitol stau în fișierul lui din `proiecte/`.

**Început de sesiune (Claude):** citește `00-reguli.md` + acest index + doar fișierele capitolelor lucrate.
**Final de sesiune:** Claude actualizează direct fișierele atinse (commit), cu diff aprobat.

## Fișiere generale

| Fișier | Conținut |
|---|---|
| [00-reguli.md](00-reguli.md) | Reguli permanente, mod de lucru, acces tehnic |
| [01-arhitectura.md](01-arhitectura.md) | Structura repo, stack, Supabase, workspace-uri, Vercel |
| [02-teste-ramase.md](02-teste-ramase.md) | Toate testele deschise, ca listă de bifat |
| [03-bugs-lectii.md](03-bugs-lectii.md) | Bug-uri deschise + rezolvate + lecții |
| [04-config.md](04-config.md) | Nume variabile, conturi, Ignored Build Step (fără valori secrete) |
| [harta/index.html](harta/index.html) | Harta activităților (artifact publicat, https://claude.ai/artifact/MJCs59W9HrJgBqA2FVBaGG) — se actualizează la fiecare editare în docs/; verificare: `harta/verifica.py` |
| [studii/benchmark-gama-md.md](studii/benchmark-gama-md.md) | Benchmark internațional gama.md (05.10.2026) — referință, se citește doar la cerere |

## Capitole

Legendă: ✅ funcțional · ⚠️ în testare / netestat · 🔧 în lucru · ⏸ neînceput · ❌ renunțat / înlocuit · 💡 idee / decizie deschisă
Numerotarea pornește din planul „Plan Site Super Admin” (Drive, migrat aici 05.10.2026).
Structură: **1–12 = platforma comună** (motoare configurabile per workspace) · **13+ = câte un capitol per site** (doar specificul lui).

### Prioritate curentă (05.10.2026): gama.md site nou → [cap. 13](proiecte/13-gama-md-site-nou.md)

## Platforma comună (1–12)

### 1. Infrastructură & setup — 🔧 → [01-infrastructura.md](proiecte/01-infrastructura.md)
- Supabase, GitHub, .env ✅ · Vercel ✅ (05.10.2026) · Hetzner/Nginx ❌ (înlocuite de Vercel) · monitoring + backup ⏸

### 2. Arhitectură & structură — 🔧 → [02-arhitectura.md](proiecte/02-arhitectura.md)
- Next.js, i18n, design system, Zustand ✅ · API routes parțial · tabele SaaS (billing, white-label) de verificat

### 3. Design UI/UX — motor de teme — ⏸ → [03-design.md](proiecte/03-design.md)
- Design system direct în cod (`globals.css`) ✅ · teme per workspace ⏸

### 4. Frontend — componente publice comune — 🔧 → [04-frontend.md](proiecte/04-frontend.md)
- Header, Footer ✅ (conținut i-PrintSmart fix în cod) · Catalog, Produs, Coș, Checkout parțial

### 5. Personalizator produs — motor comun — 🔧 → [05-personalizator.md](proiecte/05-personalizator.md)
- Text, culori, previzualizare, preț live ⏸ · Fabric.js vs Zakeke 💡

### 6. Backend & API — 🔧 → [06-backend-api.md](proiecte/06-backend-api.md)
- Auth email+parolă ✅ · /api/products + /api/categories ✅ · comenzi parțial · restul ⏸

### 7. Panou Admin Universal — 🔧 → [07-admin.md](proiecte/07-admin.md)
- Multi-tenant + selector workspace ✅ · produse ✅ · dashboard + comenzi parțial · roluri parțial · SaaS (billing, white-label) ⏸

### 8. Plăți & integrări financiare — ⏸ → [08-plati.md](proiecte/08-plati.md)
- Furnizori activați per workspace · MAIB ePay ⏸ · Moy Sklad API 💡 verificat fezabil

### 9. Multilingv — infrastructură — ⏸ → [09-continut.md](proiecte/09-continut.md)
### 10. SEO & performanță — ⏸ → [10-seo.md](proiecte/10-seo.md)
- 10.11 Vizibilitate în asistenți AI (ChatGPT, Gemini, Claude) ⏸ — scenarii în cap. 13
### 11. Testare & calitate — ⏸ → [11-testare.md](proiecte/11-testare.md)
### 12. Lansare & post-lansare — ⏸ → [12-lansare.md](proiecte/12-lansare.md)
## Site-uri (13+)

Ordinea (05.10.2026): gama.md → i-PrintSmart → Landing #3

### 13. gama.md — site nou de la zero — 🔧 PRIORITATE → [13-gama-md-site-nou.md](proiecte/13-gama-md-site-nou.md)
- Analiză site actual ✅ · benchmark internațional ✅ · decise: A catalog/filtre, B pagină produs, Moy Sklad ✅ · C–L, meniu, plată, design 💡
- Caiet de sarcini (lista de idei, 21.11.2026) → [13-gama-md-caiet-sarcini.md](proiecte/13-gama-md-caiet-sarcini.md) — se citește doar secțiunea discutată
- Design și vitrină (pasul 4): 18 puncte de design 📝 · designeri AI, unealta aleasă prin pilot ❓ → secțiunea „Design și vitrină: catalog și produs (pasul 4)” din [cap. 13](proiecte/13-gama-md-site-nou.md)
- 01.12.2026: pasul 2 — reparațiile R1–R7, N8–N21 reconstruite în repo (branch `pas-2-reparatii-sql`) și retestate local; două treceri independente 🔍 fără 🔴; aplicate în producție 01.12.2026 și verificate (N21 `MAINTAIN`, PG 17); fără 🛡 → [teste/pas-2-schema-gama.md](teste/pas-2-schema-gama.md), [02-teste-ramase.md](02-teste-ramase.md)
- 25.11.2026: pasul 2 (schema DB gama + RLS) scris și rulat în producție; echipa roșie trecerea 1 🛠 (8 reparate), trecerea 2 🔍 (2 🟠 + 6 🟡 deschise); fără 🛡; bug existent: statusuri de comandă nealiniate ❓ → [cap. 13](proiecte/13-gama-md-site-nou.md), [03-bugs-lectii.md](03-bugs-lectii.md)
- 23.11.2026: Site ↔ MoySklad (catalog = oglinda mapelor, stoc, „la comandă”, compoziții editabile) 📝 · comunicare cu clienții (canale numerotate, CRM, asistent AI) ❓ · vizibilitate în asistenți AI 📝 · harta are grup nou „Front-end” → secțiunile noi din [cap. 13](proiecte/13-gama-md-site-nou.md)
### 14. i-PrintSmart — ⏸ în pauză → [14-site-i-printsmart.md](proiecte/14-site-i-printsmart.md)
- Editor foto multi-photo ✅ · Crop per poză ⚠️ netestat · drumul spre prima vânzare ⏸ (Storage → coș persistent → MAIB → livrare)

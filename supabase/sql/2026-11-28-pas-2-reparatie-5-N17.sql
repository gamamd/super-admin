-- Pasul 2 — reparația 5, după trecerea 6 a echipei roșii (N17). 28.11.2026.
-- Se rulează DUPĂ cele patru migrări de reparație anterioare. Atacuri: tests/pas-2-reparatie-5-atacuri.sql.
-- Tranzacție, idempotentă. De rulat în Supabase SQL Editor, după aprobare.
--
-- N17: reparația 3 a revocat TRIGGER doar pe 6 tabele. service_role mai avea TRIGGER pe product_images, product_components
-- ș.a.; un trigger propriu pe o astfel de tabelă, declanșat de o ștergere în cascadă (care rulează ca PROPRIETAR al
-- tabelei), executa codul atacatorului cu current_user = proprietarul → trecea de allowlist și putea scrie `reserved`.
-- Remediu: nimeni din afară nu mai poate crea triggere în schema public (revoc TRIGGER pe TOATE tabelele existente și
-- din drepturile implicite pentru tabelele viitoare). Regula de proces „tabel nou → același revoke” devine automată.

begin;

-- 1) Toate tabelele, vederile și tabelele externe existente din public (inclusiv partiționate).
do $$
declare
  t record;
  rl text;
begin
  for t in
    select c.relname
      from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and c.relkind in ('r', 'p', 'v', 'f')
  loop
    foreach rl in array array['service_role', 'anon', 'authenticated']
    loop
      if exists (select 1 from pg_roles where rolname = rl) then
        execute format('revoke trigger on public.%I from %I', t.relname, rl);
      end if;
    end loop;
  end loop;
end $$;

-- 2) Tabelele viitoare create de rolul care rulează migrarea (în Supabase: postgres): fără TRIGGER implicit.
--    Se face și global, și pe schema public, ca să acopere ambele forme în care Supabase acordă drepturile implicite.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    alter default privileges revoke trigger on tables from service_role;
    alter default privileges in schema public revoke trigger on tables from service_role;
  end if;
  if exists (select 1 from pg_roles where rolname = 'anon') then
    alter default privileges revoke trigger on tables from anon;
    alter default privileges in schema public revoke trigger on tables from anon;
  end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    alter default privileges revoke trigger on tables from authenticated;
    alter default privileges in schema public revoke trigger on tables from authenticated;
  end if;
end $$;

commit;

-- Verificări după rulare:
-- 1) public: așteptat 0 rânduri
-- select grantee, table_name from information_schema.role_table_grants
--  where table_schema = 'public' and privilege_type = 'TRIGGER' and grantee in ('service_role','anon','authenticated');
-- 2) alte scheme (de revizuit manual; NU sunt modificate de această migrare), pe tabele cu rânduri scrise de funcții proprietar:
-- select table_schema, table_name, grantee from information_schema.role_table_grants
--  where privilege_type = 'TRIGGER' and grantee in ('service_role','anon','authenticated')
--    and table_schema not in ('pg_catalog','information_schema') and table_schema <> 'public';
-- 3) drepturi implicite rămase pentru tabele noi:
-- select defaclrole::regrole, defaclnamespace::regnamespace, defaclacl from pg_default_acl;

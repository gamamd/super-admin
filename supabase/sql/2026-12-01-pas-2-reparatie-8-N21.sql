-- N21 (reparația 8, 01.12.2026) — găsit la rularea în Supabase real (Postgres 17), invizibil pe Postgres 16 local.
-- Rulează DUPĂ N20. În PG 17, privilegiul MAINTAIN (litera „m”, dat implicit de Supabase lui anon/authenticated/service_role)
-- permite LOCK TABLE ... ACCESS EXCLUSIVE, VACUUM, ANALYZE, REINDEX, CLUSTER pe tabelă, chiar dacă UPDATE/DELETE/TRUNCATE au fost revocate (N20).
-- Efect fără reparație: anon blochează checkout-ul din SQL direct (nu prin PostgREST).
-- Pe PG < 17 nu face nimic (privilegiul nu există).
do $$
declare t record; rl text;
begin
  if current_setting('server_version_num')::int < 170000 then
    return;
  end if;
  for t in select c.oid::regclass as r from pg_class c join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'public' and c.relkind in ('r','p','m') loop
    foreach rl in array array['anon','authenticated','service_role'] loop
      if exists (select 1 from pg_roles where rolname = rl) then
        execute format('revoke maintain on %s from %I', t.r, rl);
      end if;
    end loop;
  end loop;
  foreach rl in array array['anon','authenticated','service_role'] loop
    if exists (select 1 from pg_roles where rolname = rl) then
      execute format('alter default privileges in schema public revoke maintain on tables from %I', rl);
    end if;
  end loop;
end $$;

-- Verificare în Supabase (rezultat așteptat: 0 rânduri):
-- select grantee, table_name from (select c.relname table_name, (aclexplode(c.relacl)).* from pg_class c
--   where c.relnamespace='public'::regnamespace and c.relkind in ('r','p','m')) a
--  where privilege_type='MAINTAIN' and grantee in ('anon'::regrole,'authenticated'::regrole,'service_role'::regrole);

-- Pasul 2 — reparația 3, după trecerea 4 a echipei roșii (N15). 28.11.2026.
-- Se rulează DUPĂ cele două migrări de reparație anterioare. Atacuri: tests/pas-2-reparatie-3-atacuri.sql.
-- Tranzacție, idempotentă. De rulat în Supabase SQL Editor, după aprobare.
--
-- N15: service_role (ALL pe tabelele din public, deci și TRIGGER) își putea crea un trigger BEFORE propriu, cu nume
-- alfabetic după protecțiile mele, care rescria valoarea protejată (orders.stock_reservation, stock_cache.reserved).
-- CREATE TRIGGER cere dreptul TRIGGER pe tabel → îl revocăm pe tabelele cu stare de stoc și de comandă.
-- Atenție: tabelele create ulterior primesc din nou TRIGGER din drepturile implicite Supabase; orice tabel nou cu
-- stare de stoc sau de comandă primește același revoke.

begin;

do $$
declare
  t text;
  rl text;
begin
  foreach t in array array['orders', 'stock_cache', 'order_items', 'order_item_components',
                           'order_stock_reservations', 'order_status_history']
  loop
    foreach rl in array array['service_role', 'anon', 'authenticated']
    loop
      if exists (select 1 from pg_roles where rolname = rl) then
        execute format('revoke trigger on public.%I from %I', t, rl);
      end if;
    end loop;
  end loop;
end $$;

commit;

-- Verificare după rulare (așteptat: 0 rânduri):
-- select grantee, table_name from information_schema.role_table_grants
--  where table_schema = 'public' and privilege_type = 'TRIGGER'
--    and grantee in ('service_role','anon','authenticated')
--    and table_name in ('orders','stock_cache','order_items','order_item_components',
--                       'order_stock_reservations','order_status_history');

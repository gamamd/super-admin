-- Pasul 2 — reparația 6, după trecerea 7 a echipei roșii (N19). 28.11.2026.
-- Se rulează DUPĂ cele cinci migrări de reparație anterioare. Atacuri: tests/pas-2-reparatie-6-atacuri.sql.
-- Tranzacție, idempotentă. De rulat în Supabase SQL Editor, după aprobare (întâi pe un branch de test).
--
-- N19: service_role avea EXECUTE pe funcțiile trigger SECURITY DEFINER. Cu o tabelă TEMPORARĂ proprie și un trigger pe ea
-- care apela orders_istoric_status(), funcția rula ca proprietar cu rândul ales de atacator → rând fals în
-- order_status_history (și comandă înghețată fără schimbare de status). TRIGGER revocat pe tabelele din public nu acoperă
-- tabelele temporare; CREATE TRIGGER cere însă EXECUTE pe funcție → îl retragem.
-- Funcțiile trigger nu au nevoie de EXECUTE la declanșare. Serverul (service_role) mai apelează doar rezerva_stoc și
-- elibereaza_stoc (pasul 5), deci doar ele își păstrează EXECUTE pentru service_role.
-- ATENȚIE: lista de mai jos conține DOAR funcțiile create de pasul 2; alte funcții din public (ex. ale i-PrintSmart sau
-- extensii) NU sunt atinse.

begin;

-- 1) EXECUTE: retras de la public/anon/authenticated/service_role pe funcțiile pasului 2; apoi înapoi doar două pentru service_role.
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.comanda_e_inghetata(uuid)',
    'public.comanda_inghetata()',
    'public.orders_inghetare()',
    'public.orders_istoric_status()',
    'public.orders_insert_valori_server()',
    'public.oic_obligatoriu_din_reteta()',
    'public.necesar_stoc_comanda(uuid)',
    'public.rezerva_stoc(uuid)',
    'public.elibereaza_stoc(uuid, text)',
    'public.orders_stoc_doar_din_functii()',
    'public.stock_cache_reserved_protejat()',
    'public.stock_cache_integritate()',
    'public.rezervari_doar_din_functii()',
    'public.refuza_truncate()',
    'public.istoric_doar_adaugare()',
    'public.istoric_insert_doar_din_functie()'
  ]
  loop
    if to_regprocedure(f) is not null then
      execute format('revoke all on function %s from public', f);
      if exists (select 1 from pg_roles where rolname = 'anon') then
        execute format('revoke all on function %s from anon', f);
      end if;
      if exists (select 1 from pg_roles where rolname = 'authenticated') then
        execute format('revoke all on function %s from authenticated', f);
      end if;
      if exists (select 1 from pg_roles where rolname = 'service_role') then
        execute format('revoke all on function %s from service_role', f);
      end if;
    end if;
  end loop;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.rezerva_stoc(uuid) to service_role;
    grant execute on function public.elibereaza_stoc(uuid, text) to service_role;
  end if;
end $$;

-- 2) Funcții viitoare create de rolul care rulează migrarea: fără EXECUTE implicit pentru roluri externe
--    (fiecare funcție nouă care trebuie apelată din aplicație primește explicit GRANT EXECUTE).
do $$
begin
  alter default privileges revoke execute on functions from public;
  alter default privileges in schema public revoke execute on functions from public;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    alter default privileges revoke execute on functions from service_role;
    alter default privileges in schema public revoke execute on functions from service_role;
  end if;
  if exists (select 1 from pg_roles where rolname = 'anon') then
    alter default privileges revoke execute on functions from anon;
    alter default privileges in schema public revoke execute on functions from anon;
  end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    alter default privileges revoke execute on functions from authenticated;
    alter default privileges in schema public revoke execute on functions from authenticated;
  end if;
end $$;

-- 3) Siguranță dublă: funcțiile trigger SECURITY DEFINER verifică la rulare tabela pe care sunt atașate.
create or replace function public.orders_istoric_status()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_relid is distinct from 'public.orders'::regclass then
    raise exception 'orders_istoric_status se folosește doar ca trigger pe public.orders.' using errcode = 'P0001';
  end if;
  if new.status is distinct from old.status then
    insert into public.order_status_history (workspace_id, order_id, old_status, new_status, changed_by)
    values (new.workspace_id, new.id, old.status, new.status, auth.uid());
  end if;
  return new;
end;
$$;

create or replace function public.orders_inghetare()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_relid is distinct from 'public.orders'::regclass then
    raise exception 'orders_inghetare se folosește doar ca trigger pe public.orders.' using errcode = 'P0001';
  end if;
  if tg_op = 'DELETE' then
    if public.comanda_e_inghetata(old.id) then
      raise exception 'O comandă confirmată nu se șterge.' using errcode = 'P0001';
    end if;
    return old;
  end if;
  if new.workspace_id is distinct from old.workspace_id then
    raise exception 'Workspace-ul comenzii nu se schimbă.' using errcode = 'P0001';
  end if;
  if new.total_amount is distinct from old.total_amount and public.comanda_e_inghetata(old.id) then
    raise exception 'Totalul comenzii e înghețat după confirmare.' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create or replace function public.comanda_inghetata()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order uuid;
  v_col   text;
  v_old   text;
begin
  if tg_relid not in ('public.order_items'::regclass, 'public.order_item_components'::regclass) then
    raise exception 'comanda_inghetata se folosește doar ca trigger pe liniile comenzii.' using errcode = 'P0001';
  end if;
  if tg_table_name = 'order_items' then
    v_order := coalesce(new.order_id, old.order_id);
  else
    select oi.order_id into v_order from public.order_items oi
     where oi.id = coalesce(new.order_item_id, old.order_item_id);
  end if;

  if tg_op = 'UPDATE' then
    v_col := case tg_table_name when 'order_items' then 'product_id' else 'component_id' end;
    v_old := to_jsonb(old) ->> v_col;
    if (to_jsonb(new) ->> v_col) is null
       and (to_jsonb(new) - v_col) = (to_jsonb(old) - v_col)
       and v_old is not null
       and not exists (select 1 from public.products p where p.id = v_old::uuid) then
      return new;
    end if;
    raise exception 'Liniile comenzii sunt înghețate (%).', tg_table_name using errcode = 'P0001';
  end if;

  if v_order is not null then
    perform 1 from public.orders o where o.id = v_order for share;   -- așteaptă o rezervare în curs
    if public.comanda_e_inghetata(v_order) then
      raise exception 'Comanda e înghețată; liniile nu se mai adaugă și nu se șterg (%).', tg_table_name
        using errcode = 'P0001';
    end if;
  end if;
  return coalesce(new, old);
end;
$$;

create or replace function public.stock_cache_integritate()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_relid is distinct from 'public.stock_cache'::regclass then
    raise exception 'stock_cache_integritate se folosește doar ca trigger pe public.stock_cache.' using errcode = 'P0001';
  end if;
  if tg_op = 'DELETE' then
    if exists (select 1 from public.order_stock_reservations r where r.product_id = old.product_id) then
      raise exception 'Produsul are rezervări active; eliberează întâi comenzile.' using errcode = 'P0001';
    end if;
    return old;
  end if;
  if new.product_id is distinct from old.product_id or new.workspace_id is distinct from old.workspace_id then
    raise exception 'Cheia rândului de stoc nu se schimbă.' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

-- recreate-ul păstrează drepturile, dar le fixăm din nou explicit (idempotent)
revoke all on function public.orders_istoric_status()  from public, anon, authenticated;
revoke all on function public.orders_inghetare()       from public, anon, authenticated;
revoke all on function public.comanda_inghetata()      from public, anon, authenticated;
revoke all on function public.stock_cache_integritate() from public, anon, authenticated;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    revoke all on function public.orders_istoric_status()   from service_role;
    revoke all on function public.orders_inghetare()        from service_role;
    revoke all on function public.comanda_inghetata()       from service_role;
    revoke all on function public.stock_cache_integritate() from service_role;
  end if;
end $$;

commit;

-- Verificări după rulare:
-- 1) funcțiile din public apelabile de rolurile externe (așteptat: doar rezerva_stoc și elibereaza_stoc pentru service_role;
--    orice altă funcție a i-PrintSmart apare aici și rămâne cum era):
-- select p.proname, r.rolname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
--   cross join (select rolname from pg_roles where rolname in ('service_role','anon','authenticated')) r
--  where n.nspname = 'public' and has_function_privilege(r.rolname, p.oid, 'EXECUTE') order by 1, 2;
-- 2) service_role are CREATE pe vreo schemă în afară de public? (așteptat: nu)
-- select nspname from pg_namespace where has_schema_privilege('service_role', oid, 'CREATE') and nspname not like 'pg\_%';
-- 3) tabele create de alt rol (ex. supabase_admin) cu TRIGGER pentru roluri externe (așteptat: 0 rânduri):
-- select table_schema, table_name, grantee from information_schema.role_table_grants
--  where privilege_type = 'TRIGGER' and grantee in ('service_role','anon','authenticated')
--    and table_schema not in ('pg_catalog','information_schema');

-- N20 (reparația 7, 01.12.2026) — constatări D3, D4, D7 ale trecerii independente (agent separat), fără 🔴.
-- Rulează DUPĂ N19. Ordinea completă a pasului 2: schema → R1-R7 → N8-N14 → N15 → N16 → N17 → N19 → N20.
--
-- D3 (condițional, înalt): un rol extern cu CREATE pe schema public poate defini public.to_jsonb(order_items); funcția
--     SECURITY DEFINER comanda_inghetata o apela ca proprietar. Reparație: nimeni nu creează în public + to_jsonb calificat.
-- D4: o comandă înghețată își lăsa liber numărul, emailul clientului, user_id, created_at, moneda; payment_status putea
--     reveni din 'paid'. Rămân libere (decizie Sergiu 01.12.2026, de confirmat): nume/telefon/adresă/livrare, ms_order_id, status.
-- D7 (+D7b, D4b): anon/authenticated nu au nevoie de UPDATE/DELETE/TRUNCATE/REFERENCES pe orders (RLS le refuză oricum, dar TRUNCATE
--     și LOCK nu trec prin RLS). TRUNCATE scos de la anon/authenticated/service_role pe toate tabelele din public.
begin;

-- D3
revoke create on schema public from public, anon, authenticated, service_role;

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
    v_old := pg_catalog.to_jsonb(old) ->> v_col;
    if (pg_catalog.to_jsonb(new) ->> v_col) is null
       and (pg_catalog.to_jsonb(new) - v_col) = (pg_catalog.to_jsonb(old) - v_col)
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

-- D4 (orders_inghetare): câmpurile de identitate nu se schimbă pe comandă înghețată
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
  if public.comanda_e_inghetata(old.id) then
    if new.total_amount is distinct from old.total_amount then
      raise exception 'Totalul comenzii e înghețat după confirmare.' using errcode = 'P0001';
    end if;
    if new.id is distinct from old.id
       or new.order_number is distinct from old.order_number
       or new.customer_email is distinct from old.customer_email
       or new.user_id is distinct from old.user_id
       or new.created_at is distinct from old.created_at
       or new.currency is distinct from old.currency then
      raise exception 'Identitatea comenzii (număr, email, utilizator, dată, monedă) e înghețată după confirmare.' using errcode = 'P0001';
    end if;
    if old.payment_status = 'paid' and new.payment_status is distinct from old.payment_status then
      raise exception 'O comandă plătită nu mai schimbă payment_status.' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.orders_inghetare() from public, anon, authenticated;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    revoke all on function public.orders_inghetare() from service_role;
  end if;
end $$;

-- D7
revoke update, delete, truncate, references on public.orders from anon, authenticated;
do $$
declare t record;
begin
  for t in select c.oid::regclass as r from pg_class c join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'public' and c.relkind in ('r','p','v','f','m') loop
    execute format('revoke truncate on %s from anon, authenticated, service_role', t.r);
  end loop;
end $$;
alter default privileges in schema public revoke truncate on tables from anon, authenticated, service_role;
-- În Supabase, tabelele se creează și ca supabase_admin: rulează aceeași comandă cu „for role supabase_admin” (verificare cerută la rulare).

-- D4b (trecerea 2 independentă, #2): o comandă plătită e înghețată chiar dacă statusul e încă „new” și nu e rezervată
create or replace function public.comanda_e_inghetata(p_order_id uuid)
returns boolean
language plpgsql
set search_path = public, pg_temp
as $$
begin
  return exists (select 1 from public.orders o
                  where o.id = p_order_id
                    and (coalesce(o.status, 'new') <> 'new'
                         or o.stock_reservation <> 'nerezervat'
                         or o.payment_status = 'paid'))
      or exists (select 1 from public.order_status_history h where h.order_id = p_order_id);
end;
$$;

-- D7b (trecerea 2 independentă, #1): LOCK TABLE ACCESS EXCLUSIVE cere UPDATE/DELETE/TRUNCATE; RLS nu-l oprește.
-- Se scot UPDATE/DELETE/REFERENCES de la anon/authenticated pe tabelele cu RLS activ la care NICIO politică nu le dă
-- acel drept (cmd UPDATE/DELETE/ALL pentru rolul respectiv sau PUBLIC). Tabelele fără RLS nu se ating (grant-urile sunt singura apărare).
do $$
declare t record; r text;
begin
  for t in select c.oid::regclass as rel, c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'public' and c.relkind in ('r','p') and c.relrowsecurity loop
    foreach r in array array['anon','authenticated'] loop
      if not exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = t.relname
                       and p.cmd in ('UPDATE','ALL') and (r = any (p.roles) or 'public' = any (p.roles))) then
        execute format('revoke update on %s from %I', t.rel, r);
      end if;
      if not exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = t.relname
                       and p.cmd in ('DELETE','ALL') and (r = any (p.roles) or 'public' = any (p.roles))) then
        execute format('revoke delete on %s from %I', t.rel, r);
      end if;
      execute format('revoke references on %s from %I', t.rel, r);
    end loop;
  end loop;
end $$;

commit;

-- Verificare în Supabase după rulare (rezultat așteptat: toate false / 0 rânduri):
-- select r, has_schema_privilege(r,'public','CREATE') from unnest(array['anon','authenticated','service_role']) r;
-- select grantee, table_name, privilege_type from information_schema.role_table_grants
--  where table_schema='public' and privilege_type in ('TRUNCATE','REFERENCES') and grantee in ('anon','authenticated','service_role');
-- select rolname, setconfig from pg_db_role_setting s join pg_roles r on r.oid=s.setrole;   -- D1: monitorizare; alter role ... reset all ca runbook

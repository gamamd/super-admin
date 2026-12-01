-- Pasul 2 — reparație după trecerea 2 a echipei roșii (R1–R7). 28.11.2026.
-- Atacuri: docs/teste/pas-2-schema-gama.md (N1–N7), SQL: supabase/sql/tests/pas-2-reparatie-atacuri.sql
-- și supabase/sql/tests/pas-2-reparatie-concurenta.sh. De rulat în Supabase SQL Editor, după aprobare. Tranzacție, idempotentă.
--
-- Rolurile „din afara” (browser + cheia serverului) = anon, authenticated, service_role.
-- Funcțiile rezerva_stoc / elibereaza_stoc sunt SECURITY DEFINER (rulează ca proprietarul), deci în ele
-- current_user NU e unul din aceste trei roluri → doar ele pot schimba rezervările de stoc.

begin;

-- R1) Cursa dintre inserarea unei linii și rezerva_stoc.
--     comanda_e_inghetata devine VOLATILE (vede ce s-a confirmat între timp), iar triggerul pe linii
--     blochează rândul comenzii cu FOR SHARE: o inserare care vine în timpul rezervării așteaptă, apoi
--     vede comanda înghețată și e refuzată; una care a apucat prima face rezerva_stoc s-o aștepte și s-o vadă.
create or replace function public.comanda_e_inghetata(p_order_id uuid)
returns boolean
language plpgsql
set search_path = public, pg_temp
as $$
begin
  return exists (select 1 from public.orders o
                  where o.id = p_order_id
                    and (coalesce(o.status, 'new') <> 'new' or o.stock_reservation <> 'nerezervat'))
      or exists (select 1 from public.order_status_history h where h.order_id = p_order_id);
end;
$$;
revoke all on function public.comanda_e_inghetata(uuid) from public, anon, authenticated;

create or replace function public.comanda_inghetata()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_order uuid;
  v_col   text;
begin
  if tg_table_name = 'order_items' then
    v_order := coalesce(new.order_id, old.order_id);
  else
    select oi.order_id into v_order from public.order_items oi
     where oi.id = coalesce(new.order_item_id, old.order_item_id);
  end if;

  if tg_op = 'UPDATE' then
    v_col := case tg_table_name when 'order_items' then 'product_id' else 'component_id' end;
    if (to_jsonb(new) ->> v_col) is null
       and (to_jsonb(new) - v_col) = (to_jsonb(old) - v_col) then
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
revoke all on function public.comanda_inghetata() from public, anon, authenticated;

-- R2 + R7) rezerva_stoc: refuză liniile care nu aduc nimic în necesar (produs șters, componente fără produs,
--          compoziție golită), în loc să „rezerve” 0. elibereaza_stoc: rânduri în ordinea product_id
--          (aceeași ordine peste tot → fără deadlock între ele; sync-ul din pasul 3 trebuie să respecte aceeași ordine).
create or replace function public.rezerva_stoc(p_order_id uuid)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  o public.orders%rowtype;
  r record;
begin
  select * into o from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Comandă inexistentă.' using errcode = 'P0002';
  end if;
  if o.stock_reservation = 'rezervat' then
    return 'deja_rezervat';
  end if;
  if o.stock_reservation <> 'nerezervat' then
    raise exception 'Rezervare imposibilă din starea %.', o.stock_reservation using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.order_items where order_id = o.id) then
    raise exception 'Comanda nu are linii.' using errcode = 'P0001';
  end if;
  -- rețeta cu componente obligatorii: ele trebuie să fie ÎNTOTDEAUNA în compoziție, cu cantitate > 0
  if exists (
    select 1 from public.order_items oi
      join public.product_components pc on pc.product_id = oi.product_id and pc.is_required
     where oi.order_id = o.id
       and not exists (select 1 from public.order_item_components c
                        where c.order_item_id = oi.id and c.component_id = pc.component_id and c.quantity > 0)
  ) then
    raise exception 'Lipsește o componentă obligatorie.' using errcode = 'P0001';
  end if;
  -- R2: fiecare linie trebuie să aducă ceva în necesar (cu componente: cel puțin una cu produs și cantitate > 0;
  --     fără componente: produsul liniei)
  if exists (
    select 1 from public.order_items oi
     where not (
       case when exists (select 1 from public.order_item_components c0 where c0.order_item_id = oi.id)
            then exists (select 1 from public.order_item_components c
                          where c.order_item_id = oi.id and c.quantity > 0 and c.component_id is not null)
            else oi.product_id is not null
       end)
       and oi.order_id = o.id
  ) or not exists (select 1 from public.necesar_stoc_comanda(o.id)) then
    raise exception 'O linie nu mai are produs sau componente de rezervat.' using errcode = 'P0001';
  end if;

  for r in select * from public.necesar_stoc_comanda(o.id) loop
    update public.stock_cache s
       set reserved = s.reserved + r.qty
     where s.product_id = r.product_id and s.workspace_id = o.workspace_id
       and s.stock - s.reserved >= r.qty;
    if found then
      insert into public.order_stock_reservations (order_id, product_id, workspace_id, qty)
      values (o.id, r.product_id, o.workspace_id, r.qty);
    else
      -- fără stoc gestionat (fără ms_id), făcut la comandă sau serviciu: nu se rezervă și nu se înregistrează
      if exists (select 1 from public.products p
                  where p.id = r.product_id and p.workspace_id = o.workspace_id
                    and (p.ms_id is null or p.made_to_order or p.ms_type = 'service')) then
        continue;
      end if;
      raise exception 'Stoc insuficient.' using errcode = 'P0001', detail = r.product_id::text;
    end if;
  end loop;

  update public.orders set stock_reservation = 'rezervat', stock_reserved_at = now() where id = o.id;
  return 'rezervat';
end;
$$;

create or replace function public.elibereaza_stoc(p_order_id uuid, p_stare text default 'eliberat')
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  o public.orders%rowtype;
  r record;
begin
  if p_stare not in ('eliberat', 'consumat') then
    raise exception 'Stare invalidă.' using errcode = 'P0001';
  end if;
  select * into o from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Comandă inexistentă.' using errcode = 'P0002';
  end if;
  if o.stock_reservation <> 'rezervat' then
    return 'nimic_de_eliberat';
  end if;
  for r in select * from public.order_stock_reservations where order_id = o.id order by product_id loop
    update public.stock_cache s
       set reserved = greatest(s.reserved - r.qty, 0)
     where s.product_id = r.product_id and s.workspace_id = o.workspace_id;
  end loop;
  delete from public.order_stock_reservations where order_id = o.id;
  update public.orders set stock_reservation = p_stare where id = o.id;
  return p_stare;
end;
$$;

revoke all on function public.rezerva_stoc(uuid)           from public, anon, authenticated;
revoke all on function public.elibereaza_stoc(uuid, text)  from public, anon, authenticated;

-- R5) Starea rezervării pe comandă se schimbă doar prin cele două funcții.
create or replace function public.orders_stoc_doar_din_functii()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if current_user in ('anon', 'authenticated', 'service_role') then
    if tg_op = 'INSERT' then
      if new.stock_reservation <> 'nerezervat' or new.stock_reserved_at is not null then
        raise exception 'Rezervarea de stoc nu se setează la inserare.' using errcode = 'P0001';
      end if;
    elsif new.stock_reservation is distinct from old.stock_reservation
       or new.stock_reserved_at is distinct from old.stock_reserved_at then
      raise exception 'Rezervarea de stoc se schimbă doar prin rezerva_stoc / elibereaza_stoc.' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.orders_stoc_doar_din_functii() from public, anon, authenticated;
drop trigger if exists orders_stoc_doar_din_functii on public.orders;
create trigger orders_stoc_doar_din_functii
  before insert or update on public.orders
  for each row execute function public.orders_stoc_doar_din_functii();

-- R6) `reserved` din stock_cache nu poate fi scris de sync (service_role): la INSERT/upsert devine 0 sau rămâne cum era.
create or replace function public.stock_cache_reserved_protejat()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if current_user in ('anon', 'authenticated', 'service_role') then
    if tg_op = 'INSERT' then
      new.reserved := 0;
    else
      new.reserved := old.reserved;
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.stock_cache_reserved_protejat() from public, anon, authenticated;
drop trigger if exists stock_cache_reserved_protejat on public.stock_cache;
create trigger stock_cache_reserved_protejat
  before insert or update on public.stock_cache
  for each row execute function public.stock_cache_reserved_protejat();

-- R3) TRUNCATE ocolește triggerele pe rând → refuzat pe tabelele cu stare de stoc și de comandă.
create or replace function public.refuza_truncate()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  raise exception 'TRUNCATE interzis pe %.', tg_table_name using errcode = 'P0001';
end;
$$;
revoke all on function public.refuza_truncate() from public, anon, authenticated;
do $$
declare t text;
begin
  foreach t in array array['stock_cache', 'order_stock_reservations', 'order_items',
                           'order_item_components', 'order_status_history', 'orders']
  loop
    execute format('drop trigger if exists refuza_truncate on public.%I', t);
    execute format('create trigger refuza_truncate before truncate on public.%I
                      for each statement execute function public.refuza_truncate()', t);
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      execute format('revoke truncate on public.%I from service_role', t);
    end if;
  end loop;
end $$;

-- R4) Istoricul statusurilor: doar adăugare.
create or replace function public.istoric_doar_adaugare()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  raise exception 'Istoricul statusurilor nu se modifică și nu se șterge.' using errcode = 'P0001';
end;
$$;
revoke all on function public.istoric_doar_adaugare() from public, anon, authenticated;
drop trigger if exists istoric_doar_adaugare on public.order_status_history;
create trigger istoric_doar_adaugare
  before update or delete on public.order_status_history
  for each row execute function public.istoric_doar_adaugare();

commit;

-- Verificare după rulare:
-- select proname, provolatile from pg_proc where proname = 'comanda_e_inghetata';   -- așteptat: v
-- select tgname, tgrelid::regclass from pg_trigger where tgname in
--   ('orders_stoc_doar_din_functii','stock_cache_reserved_protejat','refuza_truncate','istoric_doar_adaugare') order by 1,2;
-- select * from pg_policies where schemaname = 'public' and tablename in ('order_items','order_item_components',
--   'order_status_history','order_stock_reservations','stock_cache');   -- așteptat: 0 rânduri

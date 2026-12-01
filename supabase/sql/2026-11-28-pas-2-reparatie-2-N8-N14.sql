-- Pasul 2 — reparația 2, după trecerea 3 a echipei roșii (N8–N12, N14). 28.11.2026.
-- Se rulează DUPĂ 2026-11-28-pas-2-reparatie-1-R1-R7.sql. Atacuri: tests/pas-2-reparatie-2-atacuri.sql.
-- Tranzacție, idempotentă. De rulat în Supabase SQL Editor, după aprobare.
--
-- N14: protecțiile nu mai merg pe lista de roluri refuzate, ci pe „allowlist”: singurul care poate scrie
-- starea stocului e PROPRIETARUL funcțiilor rezerva_stoc/elibereaza_stoc (în funcțiile SECURITY DEFINER,
-- current_user = proprietarul). Orice alt rol (anon, authenticated, service_role, roluri create ulterior) e oprit.
-- N13 (deadlock rar) nu se repară în baza de date: pasul 3 (sync) sortează după product_id și reîncearcă la 40P01,
-- pasul 5 (comandă) reîncearcă automat tranzacția la 40P01.

begin;

-- N14) Stoc: starea rezervării pe comandă — doar proprietarul funcțiilor.
create or replace function public.orders_stoc_doar_din_functii()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if current_user is distinct from
     (select pg_get_userbyid(p.proowner) from pg_proc p where p.oid = 'public.rezerva_stoc(uuid)'::regprocedure) then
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

-- N14) `reserved` nu poate fi scris de sync sau de alt rol: la INSERT devine 0, la UPDATE rămâne cum era.
create or replace function public.stock_cache_reserved_protejat()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if current_user is distinct from
     (select pg_get_userbyid(p.proowner) from pg_proc p where p.oid = 'public.rezerva_stoc(uuid)'::regprocedure) then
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

-- N8) stock_cache: rândul nu se șterge și cheia nu se mută cât timp produsul are rezervări.
--     (Valabil pentru toți, inclusiv ștergerea în cascadă a produsului: un produs cu rezervări active nu se șterge;
--     întâi se eliberează comenzile.)
create or replace function public.stock_cache_integritate()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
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
revoke all on function public.stock_cache_integritate() from public, anon, authenticated;
drop trigger if exists stock_cache_integritate on public.stock_cache;
create trigger stock_cache_integritate
  before update or delete on public.stock_cache
  for each row execute function public.stock_cache_integritate();

-- N9) order_stock_reservations: scris doar de funcții (și de cascada din comenzi, care rulează ca proprietar).
create or replace function public.rezervari_doar_din_functii()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if current_user is distinct from
     (select pg_get_userbyid(p.proowner) from pg_proc p where p.oid = 'public.rezerva_stoc(uuid)'::regprocedure) then
    raise exception 'Rezervările de stoc se scriu doar prin rezerva_stoc / elibereaza_stoc.' using errcode = 'P0001';
  end if;
  return coalesce(new, old);
end;
$$;
revoke all on function public.rezervari_doar_din_functii() from public, anon, authenticated;
drop trigger if exists rezervari_doar_din_functii on public.order_stock_reservations;
create trigger rezervari_doar_din_functii
  before insert or update or delete on public.order_stock_reservations
  for each row execute function public.rezervari_doar_din_functii();

-- N10) Liniile înghețate: legătura la produs/componentă se golește doar dacă produsul chiar nu mai există
--      (acțiunea FK „ON DELETE SET NULL”), nu la cererea unui rol.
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
revoke all on function public.comanda_inghetata() from public, anon, authenticated;

-- N11) orders_inghetare apela o funcție la care anon/authenticated nu au EXECUTE → UPDATE/DELETE pe orders pica.
create or replace function public.orders_inghetare()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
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
revoke all on function public.orders_inghetare() from public, anon, authenticated;

-- N12) rezerva_stoc: o linie fără produs (produs șters) nu se poate verifica față de rețetă → comanda se refuză.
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
  if exists (select 1 from public.order_items where order_id = o.id and product_id is null) then
    raise exception 'O linie nu mai are produs (produs șters); comanda nu se poate rezerva.' using errcode = 'P0001';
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
  -- fiecare linie trebuie să aducă ceva în necesar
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
revoke all on function public.rezerva_stoc(uuid) from public, anon, authenticated;

commit;

-- Verificare după rulare:
-- select tgname, tgrelid::regclass from pg_trigger where tgname in ('stock_cache_integritate','rezervari_doar_din_functii',
--   'orders_stoc_doar_din_functii','stock_cache_reserved_protejat') order by 1,2;
-- select pg_get_userbyid(proowner) from pg_proc where proname = 'rezerva_stoc';   -- proprietarul = „allowlist”
-- select * from pg_policies where schemaname = 'public' and tablename in ('order_stock_reservations','stock_cache');  -- 0 rânduri

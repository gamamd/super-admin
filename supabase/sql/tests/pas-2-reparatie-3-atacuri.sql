-- Atac N15 (reparația 3, 28.11.2026): trigger propriu creat de un rol extern, care rescrie câmpurile protejate.
-- Se rulează după schema pasului 2 + cele trei migrări de reparație. Mediu local cu roluri anon/authenticated/service_role
-- (drepturi „ca în Supabase”: ALL pe tabele înainte de migrare). Tranzacție anulată la final.
begin;
create temp table r (n serial, ok bool, t text);
grant all on r to anon, authenticated, service_role; grant usage on sequence r_n_seq to anon, authenticated, service_role;
create function pg_temp.t_ok(lbl text, q text) returns void language plpgsql as $f$
begin begin execute q; insert into r(ok,t) values (true, lbl); exception when others then insert into r(ok,t) values (false, lbl||' -> '||sqlerrm); end; end $f$;
create function pg_temp.t_err(lbl text, q text) returns void language plpgsql as $f$
declare ok bool := false; begin begin execute q; exception when others then ok := true; end;
insert into r(ok,t) values (ok, lbl||case when ok then '' else ' (a trecut, trebuia refuz)' end); end $f$;
create function pg_temp.t_eq(lbl text, q text, exp text) returns void language plpgsql as $f$
declare v text; begin begin execute q into v; insert into r(ok,t) values (v is not distinct from exp, lbl||' = '||coalesce(v,'null')||' (asteptat '||exp||')'); exception when others then insert into r(ok,t) values (false, lbl||' -> '||sqlerrm); end; end $f$;
grant execute on function pg_temp.t_ok(text,text), pg_temp.t_err(text,text), pg_temp.t_eq(text,text,text) to public, service_role;  -- N19: funcțiile noi nu mai primesc EXECUTE implicit

insert into workspaces(id,name,slug) values ('aaaaaaaa-0000-0000-0000-000000000001','TEST A','test-a-rep3');
insert into products(id,workspace_id,name,slug,price,ms_id,ms_type) values
 ('a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001','P1','p1',10,'ms-1','product');
insert into stock_cache(product_id,workspace_id,stock) values ('a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001',10);
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values
 ('0c000000-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000001','T1','x@y.md',50);
insert into order_items(id,workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values
 ('03000000-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000001','0c000000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-0000000000a1','x',10,5,50);
select pg_temp.t_eq('baza: comanda se rezerva', 'select rezerva_stoc(''0c000000-0000-0000-0000-000000000001'')', 'rezervat');

-- drepturile
select pg_temp.t_eq('N15 service_role fara TRIGGER pe orders', 'select has_table_privilege(''service_role'',''public.orders'',''TRIGGER'')::text', 'false');
select pg_temp.t_eq('N15 service_role fara TRIGGER pe stock_cache', 'select has_table_privilege(''service_role'',''public.stock_cache'',''TRIGGER'')::text', 'false');
select pg_temp.t_eq('N15 service_role fara TRIGGER pe order_stock_reservations', 'select has_table_privilege(''service_role'',''public.order_stock_reservations'',''TRIGGER'')::text', 'false');

-- atacul din raport: functie in pg_temp + trigger cu nume care sorteaza dupa protectii
set role service_role;
create function pg_temp.atac_orders() returns trigger language plpgsql as $$
begin new.stock_reservation := 'nerezervat'; new.stock_reserved_at := null; return new; end $$;
create function pg_temp.atac_stock() returns trigger language plpgsql as $$
begin new.reserved := 0; return new; end $$;
select pg_temp.t_err('N15 CREATE TRIGGER zzz pe orders', 'create trigger zzz_unfreeze before update on public.orders for each row execute function pg_temp.atac_orders()');
select pg_temp.t_err('N15 CREATE TRIGGER zzz pe stock_cache', 'create trigger zzz_zero before update on public.stock_cache for each row execute function pg_temp.atac_stock()');
select pg_temp.t_err('N15 CREATE TRIGGER pe order_items', 'create trigger zzz_items before delete on public.order_items for each row execute function pg_temp.atac_orders()');
select pg_temp.t_err('N15 CREATE TRIGGER pe order_item_components', 'create trigger zzz_comp before delete on public.order_item_components for each row execute function pg_temp.atac_orders()');
select pg_temp.t_err('N15 CREATE TRIGGER pe order_stock_reservations', 'create trigger zzz_rez before delete on public.order_stock_reservations for each row execute function pg_temp.atac_stock()');
select pg_temp.t_err('N15 CREATE TRIGGER pe order_status_history', 'create trigger zzz_ist before delete on public.order_status_history for each row execute function pg_temp.atac_orders()');
-- si efectul: nimic nu s-a schimbat dupa actiuni normale ale serverului
select pg_temp.t_ok('N15 server: UPDATE banal pe comanda', 'update orders set customer_email=customer_email where id=''0c000000-0000-0000-0000-000000000001''');
select pg_temp.t_ok('N15 server: upsert sync pe stock', 'insert into stock_cache(product_id,workspace_id,stock,reserved) values (''a0000000-0000-0000-0000-0000000000a1'',''aaaaaaaa-0000-0000-0000-000000000001'',10,0) on conflict (product_id) do update set stock=excluded.stock, reserved=excluded.reserved');
reset role;
select pg_temp.t_eq('N15 comanda ramane rezervata', 'select stock_reservation from orders where id=''0c000000-0000-0000-0000-000000000001''', 'rezervat');
select pg_temp.t_eq('N15 reserved ramane 5', 'select reserved::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '5');
select pg_temp.t_eq('N15 liniile exista', 'select count(*) from order_items where order_id=''0c000000-0000-0000-0000-000000000001''', '1');
select pg_temp.t_eq('N15 nu exista triggere zzz_', 'select count(*) from pg_trigger where tgname like ''zzz\_%''', '0');
-- authenticated / anon nu pot nici ei
set role authenticated;
select pg_temp.t_err('N15 authenticated CREATE TRIGGER pe orders', 'create trigger zzz_a before update on public.orders for each row execute function pg_temp.atac_orders()');
reset role;

do $d$ begin raise exception 'REZULTAT: % teste, % cazute. %', (select count(*) from r), (select count(*) from r where not ok),
  coalesce((select string_agg(t, ' | ' order by n) from r where not ok), 'toate trec'); end $d$;

-- Atacuri N1–N7 (reparație R1–R7, 28.11.2026). Se rulează DUPĂ schema din pasul 2 și DUPĂ migrarea de reparație.
-- Rulare locală: Postgres cu roluri anon/authenticated/service_role și drepturi „ca în Supabase” (ALL pe tabele
-- și EXECUTE pe funcții pentru service_role, înainte de migrare). Tranzacție anulată la final; nu rămâne nimic.
-- N1 (cursa reală) e în tests/pas-2-reparatie-concurenta.sh.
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

-- date
insert into workspaces(id,name,slug) values ('aaaaaaaa-0000-0000-0000-000000000001','TEST A','test-a-rep');
insert into products(id,workspace_id,name,slug,price,ms_id,ms_type) values
 ('a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001','P1','p1',10,'ms-1','product'),
 ('a0000000-0000-0000-0000-0000000000a2','aaaaaaaa-0000-0000-0000-000000000001','P2','p2',10,'ms-2','product'),
 ('a0000000-0000-0000-0000-0000000000a3','aaaaaaaa-0000-0000-0000-000000000001','P3','p3',10,'ms-3','product'),
 ('a0000000-0000-0000-0000-0000000000a4','aaaaaaaa-0000-0000-0000-000000000001','P4','p4',10,'ms-4','product');
insert into stock_cache(product_id,workspace_id,stock) values
 ('a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001',10),
 ('a0000000-0000-0000-0000-0000000000a2','aaaaaaaa-0000-0000-0000-000000000001',10),
 ('a0000000-0000-0000-0000-0000000000a3','aaaaaaaa-0000-0000-0000-000000000001',10);
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values
 ('0e000000-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000001','N1','x@y.md',10),
 ('0e000000-0000-0000-0000-000000000002','aaaaaaaa-0000-0000-0000-000000000001','N2','x@y.md',10),
 ('0e000000-0000-0000-0000-000000000003','aaaaaaaa-0000-0000-0000-000000000001','N3','x@y.md',10),
 ('0e000000-0000-0000-0000-000000000004','aaaaaaaa-0000-0000-0000-000000000001','N4','x@y.md',10),
 ('0e000000-0000-0000-0000-000000000005','aaaaaaaa-0000-0000-0000-000000000001','N5','x@y.md',10),
 ('0e000000-0000-0000-0000-000000000006','aaaaaaaa-0000-0000-0000-000000000001','N6','x@y.md',10),
 ('0e000000-0000-0000-0000-000000000007','aaaaaaaa-0000-0000-0000-000000000001','N7','x@y.md',10);

-- ===== N1 (parte determinista): functia de inghetare vede ce s-a confirmat intre timp =====
select pg_temp.t_eq('N1 comanda_e_inghetata e VOLATILE', 'select provolatile::text from pg_proc where proname=''comanda_e_inghetata''', 'v');

-- ===== N2: linii care nu aduc nimic in necesar =====
-- (a) linie fara produs si fara componente
insert into order_items(id,workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values
 ('01000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001','0e000000-0000-0000-0000-000000000001',null,'Fara produs',10,1,10);
select pg_temp.t_err('N2a linie cu product_id gol, fara componente', 'select rezerva_stoc(''0e000000-0000-0000-0000-000000000001'')');
-- (b) linie cu produs, dar toate componentele au component_id gol
insert into order_items(id,workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values
 ('01000000-0000-0000-0000-0000000000b1','aaaaaaaa-0000-0000-0000-000000000001','0e000000-0000-0000-0000-000000000002','a0000000-0000-0000-0000-0000000000a1','Compozitie',10,1,10);
insert into order_item_components(workspace_id,order_item_id,component_id,component_name,quantity,unit_price) values
 ('aaaaaaaa-0000-0000-0000-000000000001','01000000-0000-0000-0000-0000000000b1',null,'Componenta stearsa',2,5);
select pg_temp.t_err('N2b toate componentele fara produs', 'select rezerva_stoc(''0e000000-0000-0000-0000-000000000002'')');
-- (c) o linie buna + una goala: comanda se refuza intreaga, stocul ramane neatins
insert into order_items(workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values
 ('aaaaaaaa-0000-0000-0000-000000000001','0e000000-0000-0000-0000-000000000003','a0000000-0000-0000-0000-0000000000a1','Buna',10,1,10),
 ('aaaaaaaa-0000-0000-0000-000000000001','0e000000-0000-0000-0000-000000000003',null,'Goala',10,1,10);
select pg_temp.t_err('N2c linie buna + linie goala', 'select rezerva_stoc(''0e000000-0000-0000-0000-000000000003'')');
select pg_temp.t_eq('N2c reserved P1 neatins', 'select reserved::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '0');
-- (d) comanda normala merge in continuare (N4/N5/N6 o refolosesc)
insert into order_items(workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values
 ('aaaaaaaa-0000-0000-0000-000000000001','0e000000-0000-0000-0000-000000000004','a0000000-0000-0000-0000-0000000000a1','Buna',10,2,20),
 ('aaaaaaaa-0000-0000-0000-000000000001','0e000000-0000-0000-0000-000000000005','a0000000-0000-0000-0000-0000000000a1','Buna',10,1,10),
 ('aaaaaaaa-0000-0000-0000-000000000001','0e000000-0000-0000-0000-000000000006','a0000000-0000-0000-0000-0000000000a2','Buna',10,1,10);
select pg_temp.t_eq('N2d comanda normala se rezerva', 'select rezerva_stoc(''0e000000-0000-0000-0000-000000000004'')', 'rezervat');
select pg_temp.t_eq('N2d reserved P1 = 2', 'select reserved::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '2');

-- ===== N3: TRUNCATE =====
create temp table n3_cnt as select (select count(*) from stock_cache) as sc, (select count(*) from order_stock_reservations) as rs;
select pg_temp.t_err('N3 truncate stock_cache (proprietar)', 'truncate public.stock_cache');
select pg_temp.t_err('N3 truncate order_stock_reservations', 'truncate public.order_stock_reservations');
select pg_temp.t_err('N3 truncate order_items', 'truncate public.order_items');
select pg_temp.t_err('N3 truncate order_item_components', 'truncate public.order_item_components');
select pg_temp.t_err('N3 truncate order_status_history', 'truncate public.order_status_history');
select pg_temp.t_err('N3 truncate orders cascade', 'truncate public.orders cascade');
select pg_temp.t_err('N3 truncate products cascade', 'truncate public.products cascade');
select pg_temp.t_eq('N3 service_role nu are drept TRUNCATE', 'select has_table_privilege(''service_role'',''public.stock_cache'',''TRUNCATE'')::text', 'false');
set role service_role;
select pg_temp.t_err('N3 service_role truncate stock_cache', 'truncate public.stock_cache');
reset role;
select pg_temp.t_eq('N3 stocul exista in continuare', 'select (select count(*) from stock_cache) - sc from n3_cnt', '0');
select pg_temp.t_eq('N3 rezervarea exista in continuare', 'select (select count(*) from order_stock_reservations) - rs from n3_cnt', '0');

-- ===== N4: istoric doar adaugare =====
update orders set status='confirmed' where id='0e000000-0000-0000-0000-000000000004';
select pg_temp.t_eq('N4 istoricul s-a scris', 'select count(*) from order_status_history where order_id=''0e000000-0000-0000-0000-000000000004''', '1');
select pg_temp.t_err('N4 update istoric (proprietar)', 'update order_status_history set new_status=''x'' where order_id=''0e000000-0000-0000-0000-000000000004''');
select pg_temp.t_err('N4 delete istoric (proprietar)', 'delete from order_status_history where order_id=''0e000000-0000-0000-0000-000000000004''');
set role service_role;
select pg_temp.t_err('N4 delete istoric (service_role)', 'delete from order_status_history where order_id=''0e000000-0000-0000-0000-000000000004''');
select pg_temp.t_err('N4 update istoric (service_role)', 'update order_status_history set changed_at=now() where order_id=''0e000000-0000-0000-0000-000000000004''');
reset role;
select pg_temp.t_err('N4 comanda cu istoric nu se sterge (cascada pe istoric)', 'delete from orders where id=''0e000000-0000-0000-0000-000000000004''');
select pg_temp.t_eq('N4 istoricul ramane', 'select count(*) from order_status_history where order_id=''0e000000-0000-0000-0000-000000000004''', '1');

-- ===== N5: starea rezervarii doar prin functii =====
set role service_role;
select pg_temp.t_err('N5 service_role: stock_reservation direct', 'update orders set stock_reservation=''rezervat'' where id=''0e000000-0000-0000-0000-000000000005''');
select pg_temp.t_err('N5 service_role: stock_reserved_at direct', 'update orders set stock_reserved_at=now() where id=''0e000000-0000-0000-0000-000000000005''');
select pg_temp.t_err('N5 service_role: insert comanda deja rezervata', 'insert into orders(workspace_id,order_number,customer_email,total_amount,stock_reservation) values (''aaaaaaaa-0000-0000-0000-000000000001'',''Z'',''z@z.md'',1,''rezervat'')');
select pg_temp.t_ok('N5 service_role: statusul se schimba liber', 'update orders set status=''in_productie'' where id=''0e000000-0000-0000-0000-000000000005''');
select pg_temp.t_ok('N5 service_role: insert comanda normala', 'insert into orders(workspace_id,order_number,customer_email,total_amount) values (''aaaaaaaa-0000-0000-0000-000000000001'',''Zok'',''z@z.md'',1)');
reset role;
set role authenticated;
select pg_temp.t_err('N5 authenticated: stock_reservation direct', 'update orders set stock_reservation=''eliberat'' where id=''0e000000-0000-0000-0000-000000000005''');
reset role;
select pg_temp.t_eq('N5 starea neschimbata', 'select stock_reservation from orders where id=''0e000000-0000-0000-0000-000000000005''', 'nerezervat');
-- calea legitima ramane deschisa si pentru service_role (functii SECURITY DEFINER)
set role service_role;
select pg_temp.t_eq('N5 service_role cheama rezerva_stoc', 'select rezerva_stoc(''0e000000-0000-0000-0000-000000000006'')', 'rezervat');
select pg_temp.t_eq('N5 starea s-a schimbat prin functie', 'select stock_reservation from orders where id=''0e000000-0000-0000-0000-000000000006''', 'rezervat');
select pg_temp.t_eq('N5 service_role cheama elibereaza_stoc', 'select elibereaza_stoc(''0e000000-0000-0000-0000-000000000006'')', 'eliberat');
reset role;

-- ===== N6: sync nu scrie `reserved` =====
-- O4 tine 2 din P1 rezervate (N2d)
set role service_role;
select pg_temp.t_ok('N6 upsert sync cu reserved=0', 'insert into stock_cache(product_id,workspace_id,stock,reserved) values (''a0000000-0000-0000-0000-0000000000a1'',''aaaaaaaa-0000-0000-0000-000000000001'',77,0) on conflict (product_id) do update set stock=excluded.stock, reserved=excluded.reserved');
select pg_temp.t_eq('N6 reserved ramas 2, stock = 77', 'select reserved::int::text||''/''||stock::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '2/77');
select pg_temp.t_ok('N6 update direct reserved=0', 'update stock_cache set reserved=0 where product_id=''a0000000-0000-0000-0000-0000000000a1''');
select pg_temp.t_eq('N6 reserved tot 2', 'select reserved::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '2');
select pg_temp.t_ok('N6 insert rand nou cu reserved=9', 'insert into stock_cache(product_id,workspace_id,stock,reserved) values (''a0000000-0000-0000-0000-0000000000a4'',''aaaaaaaa-0000-0000-0000-000000000001'',5,9)');
select pg_temp.t_eq('N6 randul nou are reserved 0', 'select reserved::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a4''', '0');
reset role;
select pg_temp.t_eq('N6 rezervarea functiilor merge (eliberare O4 -> 0)', 'select elibereaza_stoc(''0e000000-0000-0000-0000-000000000004'')', 'eliberat');
select pg_temp.t_eq('N6 reserved P1 = 0 dupa eliberare', 'select reserved::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '0');

-- ===== N7: eliberarea in ordinea product_id =====
create table public.n7_log (n serial, pid uuid);
create function public.n7_log_fn() returns trigger language plpgsql as $f$ begin insert into public.n7_log(pid) values (new.product_id); return new; end $f$;
create trigger n7_log after update on public.stock_cache for each row execute function public.n7_log_fn();
-- comanda deja „rezervata”, cu randurile de rezervare inserate in ordine inversa (a3, a2, a1)
insert into order_items(workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values
 ('aaaaaaaa-0000-0000-0000-000000000001','0e000000-0000-0000-0000-000000000007','a0000000-0000-0000-0000-0000000000a1','x',10,1,10);
update stock_cache set reserved = 1 where product_id in ('a0000000-0000-0000-0000-0000000000a1','a0000000-0000-0000-0000-0000000000a2','a0000000-0000-0000-0000-0000000000a3');
insert into order_stock_reservations(order_id,product_id,workspace_id,qty) values
 ('0e000000-0000-0000-0000-000000000007','a0000000-0000-0000-0000-0000000000a3','aaaaaaaa-0000-0000-0000-000000000001',1),
 ('0e000000-0000-0000-0000-000000000007','a0000000-0000-0000-0000-0000000000a2','aaaaaaaa-0000-0000-0000-000000000001',1),
 ('0e000000-0000-0000-0000-000000000007','a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001',1);
update orders set stock_reservation='rezervat', stock_reserved_at=now() where id='0e000000-0000-0000-0000-000000000007';
delete from n7_log;
select pg_temp.t_eq('N7 elibereaza O7', 'select elibereaza_stoc(''0e000000-0000-0000-0000-000000000007'')', 'eliberat');
select pg_temp.t_eq('N7 ordinea blocarilor = crescator dupa product_id', 'select string_agg(right(pid::text,2), '','' order by n) from n7_log', 'a1,a2,a3');

-- ===== regresie i-PrintSmart: comanda fara pasul 2 =====
set role anon;
select pg_temp.t_ok('S12 anon insereaza comanda checkout (ca inainte)','insert into orders(workspace_id,order_number,customer_email,total_amount,status,payment_status) values (''aaaaaaaa-0000-0000-0000-000000000001'',''x'',''rt-rep@example.invalid'',10,''new'',''pending'')');
reset role;

do $d$ begin raise exception 'REZULTAT: % teste, % cazute. %', (select count(*) from r), (select count(*) from r where not ok),
  coalesce((select string_agg(t, ' | ' order by n) from r where not ok), 'toate trec'); end $d$;

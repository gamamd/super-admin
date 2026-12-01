-- Atacuri N8–N12, N14 (reparația 2, 28.11.2026). Se rulează după schema pasului 2 + ambele migrări de reparație.
-- Mediu local: roluri anon/authenticated/service_role cu drepturi „ca în Supabase” (ALL pe tabele, EXECUTE pe funcții,
-- mai puțin TRUNCATE). Tranzacție anulată la final. N13 (deadlock) = regulă pentru pașii 3 și 5, nu test de bază de date.
begin;
create temp table r (n serial, ok bool, t text);
create role staff_rt nologin bypassrls;   -- rol „custom” pentru N14 (creat in tranzactie, anulat la final)
grant all on r to anon, authenticated, service_role, staff_rt; grant usage on sequence r_n_seq to anon, authenticated, service_role, staff_rt;
create function pg_temp.t_ok(lbl text, q text) returns void language plpgsql as $f$
begin begin execute q; insert into r(ok,t) values (true, lbl); exception when others then insert into r(ok,t) values (false, lbl||' -> '||sqlerrm); end; end $f$;
create function pg_temp.t_err(lbl text, q text) returns void language plpgsql as $f$
declare ok bool := false; begin begin execute q; exception when others then ok := true; end;
insert into r(ok,t) values (ok, lbl||case when ok then '' else ' (a trecut, trebuia refuz)' end); end $f$;
create function pg_temp.t_eq(lbl text, q text, exp text) returns void language plpgsql as $f$
declare v text; begin begin execute q into v; insert into r(ok,t) values (v is not distinct from exp, lbl||' = '||coalesce(v,'null')||' (asteptat '||exp||')'); exception when others then insert into r(ok,t) values (false, lbl||' -> '||sqlerrm); end; end $f$;
grant execute on function pg_temp.t_ok(text,text), pg_temp.t_err(text,text), pg_temp.t_eq(text,text,text) to public, service_role;  -- N19: funcțiile noi nu mai primesc EXECUTE implicit

insert into workspaces(id,name,slug) values ('aaaaaaaa-0000-0000-0000-000000000001','TEST A','test-a-rep2');
insert into products(id,workspace_id,name,slug,price,ms_id,ms_type) values
 ('a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001','P1','p1',10,'ms-1','product'),
 ('a0000000-0000-0000-0000-0000000000a2','aaaaaaaa-0000-0000-0000-000000000001','P2','p2',10,'ms-2','product'),
 ('a0000000-0000-0000-0000-0000000000a3','aaaaaaaa-0000-0000-0000-000000000001','Bun','bun',50,'ms-3','bundle'),
 ('a0000000-0000-0000-0000-0000000000a4','aaaaaaaa-0000-0000-0000-000000000001','Req','req',5,'ms-4','product'),
 ('a0000000-0000-0000-0000-0000000000a5','aaaaaaaa-0000-0000-0000-000000000001','Fara rezervari','fr',5,'ms-5','product');
insert into stock_cache(product_id,workspace_id,stock) values
 ('a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001',11),
 ('a0000000-0000-0000-0000-0000000000a2','aaaaaaaa-0000-0000-0000-000000000001',10),
 ('a0000000-0000-0000-0000-0000000000a4','aaaaaaaa-0000-0000-0000-000000000001',10),
 ('a0000000-0000-0000-0000-0000000000a5','aaaaaaaa-0000-0000-0000-000000000001',10);
insert into product_components(workspace_id,product_id,component_id,quantity,is_required) values
 ('aaaaaaaa-0000-0000-0000-000000000001','a0000000-0000-0000-0000-0000000000a3','a0000000-0000-0000-0000-0000000000a4',1,true),
 ('aaaaaaaa-0000-0000-0000-000000000001','a0000000-0000-0000-0000-0000000000a3','a0000000-0000-0000-0000-0000000000a1',1,false);
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values
 ('0f000000-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000001','M1','x@y.md',100),
 ('0f000000-0000-0000-0000-000000000002','aaaaaaaa-0000-0000-0000-000000000001','M2','x@y.md',100),
 ('0f000000-0000-0000-0000-000000000003','aaaaaaaa-0000-0000-0000-000000000001','M3','x@y.md',100),
 ('0f000000-0000-0000-0000-000000000004','aaaaaaaa-0000-0000-0000-000000000001','M4','x@y.md',100),
 ('0f000000-0000-0000-0000-000000000005','aaaaaaaa-0000-0000-0000-000000000001','M5','x@y.md',100),
 ('0f000000-0000-0000-0000-000000000006','aaaaaaaa-0000-0000-0000-000000000001','M6','x@y.md',100),
 ('0f000000-0000-0000-0000-000000000008','aaaaaaaa-0000-0000-0000-000000000001','M8','x@y.md',100);
-- M1, M2: cate 10 bucati din P1 (stoc 11; M4 mai ia 1). M3: bundle cu componenta obligatorie. M4/M5: linii pentru N10/N11.
insert into order_items(id,workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values
 ('02000000-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000001','0f000000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-0000000000a1','x',1,10,10),
 ('02000000-0000-0000-0000-000000000002','aaaaaaaa-0000-0000-0000-000000000001','0f000000-0000-0000-0000-000000000002','a0000000-0000-0000-0000-0000000000a1','x',1,10,10),
 ('02000000-0000-0000-0000-000000000003','aaaaaaaa-0000-0000-0000-000000000001','0f000000-0000-0000-0000-000000000003','a0000000-0000-0000-0000-0000000000a3','Bun',50,1,50),
 ('02000000-0000-0000-0000-000000000004','aaaaaaaa-0000-0000-0000-000000000001','0f000000-0000-0000-0000-000000000004','a0000000-0000-0000-0000-0000000000a3','Bun',50,1,50),
 ('02000000-0000-0000-0000-000000000005','aaaaaaaa-0000-0000-0000-000000000001','0f000000-0000-0000-0000-000000000005','a0000000-0000-0000-0000-0000000000a5','x',5,1,5);
insert into order_item_components(workspace_id,order_item_id,component_id,component_name,quantity,unit_price,is_required) values
 ('aaaaaaaa-0000-0000-0000-000000000001','02000000-0000-0000-0000-000000000004','a0000000-0000-0000-0000-0000000000a4','Req',1,5,true),
 ('aaaaaaaa-0000-0000-0000-000000000001','02000000-0000-0000-0000-000000000004','a0000000-0000-0000-0000-0000000000a1','P1',1,10,false);

select pg_temp.t_eq('baza: M1 se rezerva', 'select rezerva_stoc(''0f000000-0000-0000-0000-000000000001'')', 'rezervat');
select pg_temp.t_eq('baza: M4 (compozitie) se rezerva', 'select rezerva_stoc(''0f000000-0000-0000-0000-000000000004'')', 'rezervat');

-- ===== N8: supravanzare prin stergerea / reinserarea randului de stoc =====
set role service_role;
select pg_temp.t_err('N8 DELETE stock_cache cu rezervari', 'delete from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''');
select pg_temp.t_err('N8 DELETE produs cu rezervari (cascada)', 'delete from products where id=''a0000000-0000-0000-0000-0000000000a1''');
select pg_temp.t_err('N8 mutare cheie stock_cache', 'update stock_cache set product_id=''a0000000-0000-0000-0000-0000000000a2'' where product_id=''a0000000-0000-0000-0000-0000000000a1''');
select pg_temp.t_err('N8 mutare workspace pe stock_cache', 'update stock_cache set workspace_id=''bbbbbbbb-0000-0000-0000-000000000002'' where product_id=''a0000000-0000-0000-0000-0000000000a1''');
select pg_temp.t_err('N8 a doua comanda nu poate lua stocul deja rezervat', 'select rezerva_stoc(''0f000000-0000-0000-0000-000000000002'')');
reset role;
select pg_temp.t_eq('N8 reserved P1 neatins (10 + 1 din M4)', 'select reserved::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '11');
-- fara rezervari: produsul si stocul se pot sterge normal
set role service_role;
select pg_temp.t_ok('N8 DELETE stock_cache fara rezervari', 'delete from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a5''');
select pg_temp.t_ok('N8 reinserare randul de stoc (sync)', 'insert into stock_cache(product_id,workspace_id,stock) values (''a0000000-0000-0000-0000-0000000000a5'',''aaaaaaaa-0000-0000-0000-000000000001'',7)');
reset role;

-- ===== N9: rezervarile se scriu doar prin functii =====
set role service_role;
select pg_temp.t_err('N9 DELETE din order_stock_reservations', 'delete from order_stock_reservations where order_id=''0f000000-0000-0000-0000-000000000001''');
select pg_temp.t_err('N9 UPDATE qty', 'update order_stock_reservations set qty=1 where order_id=''0f000000-0000-0000-0000-000000000001''');
select pg_temp.t_err('N9 INSERT pe comanda nerezervata (otravire)', 'insert into order_stock_reservations(order_id,product_id,workspace_id,qty) values (''0f000000-0000-0000-0000-000000000002'',''a0000000-0000-0000-0000-0000000000a2'',''aaaaaaaa-0000-0000-0000-000000000001'',1)');
select pg_temp.t_eq('N9 elibereaza prin functie merge (service_role)', 'select elibereaza_stoc(''0f000000-0000-0000-0000-000000000001'')', 'eliberat');
reset role;
select pg_temp.t_eq('N9 reserved P1 scade corect (11 -> 1)', 'select reserved::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '1');

-- ===== N10: linii inghetate: legatura se goleste doar cand produsul nu mai exista =====
set role service_role;
select pg_temp.t_err('N10 product_id = null pe comanda rezervata', 'update order_items set product_id=null where id=''02000000-0000-0000-0000-000000000004''');
select pg_temp.t_err('N10 component_id = null pe componenta obligatorie', 'update order_item_components set component_id=null where order_item_id=''02000000-0000-0000-0000-000000000004'' and component_name=''Req''');
select pg_temp.t_err('N10 product_id = null pe comanda noua cu produs existent', 'update order_items set product_id=null where id=''02000000-0000-0000-0000-000000000005''');
reset role;
-- cazul legitim: produs sters (nimic rezervat pe el) -> linia ramane cu nume, legatura se goleste (FK)
select pg_temp.t_ok('N10 produs fara rezervari se sterge (FK set null)', 'delete from products where id=''a0000000-0000-0000-0000-0000000000a5''');
select pg_temp.t_eq('N10 linia istorica pastreaza numele, product_id gol', 'select product_name||'':''||coalesce(product_id::text,''null'') from order_items where id=''02000000-0000-0000-0000-000000000005''', 'x:null');

-- ===== N11: UPDATE/DELETE pe orders ca authenticated (i-PrintSmart/dashboard) =====
grant update, delete on public.orders to authenticated;
set role authenticated;
select pg_temp.t_ok('N11 authenticated schimba statusul pe o comanda noua', 'update orders set status=''in_productie'' where id=''0f000000-0000-0000-0000-000000000006''');
select pg_temp.t_ok('N11 authenticated sterge o comanda noua', 'delete from orders where id=''0f000000-0000-0000-0000-000000000008''');
select pg_temp.t_err('N11 authenticated nu sterge o comanda rezervata', 'delete from orders where id=''0f000000-0000-0000-0000-000000000004''');
select pg_temp.t_err('N11 authenticated nu schimba totalul comenzii rezervate', 'update orders set total_amount=1 where id=''0f000000-0000-0000-0000-000000000004''');
reset role;

-- ===== N12: linie fara produs + componente ocoleste obligatoriul =====
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values
 ('0f000000-0000-0000-0000-000000000007','aaaaaaaa-0000-0000-0000-000000000001','M7','x@y.md',50);
insert into order_items(id,workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values
 ('02000000-0000-0000-0000-000000000007','aaaaaaaa-0000-0000-0000-000000000001','0f000000-0000-0000-0000-000000000007',null,'Bun sters',50,1,50);
insert into order_item_components(workspace_id,order_item_id,component_id,component_name,quantity,unit_price) values
 ('aaaaaaaa-0000-0000-0000-000000000001','02000000-0000-0000-0000-000000000007','a0000000-0000-0000-0000-0000000000a2','P2',1,10);
select pg_temp.t_err('N12 linie fara produs + componente (fara obligatoriu)', 'select rezerva_stoc(''0f000000-0000-0000-0000-000000000007'')');
select pg_temp.t_eq('N12 nimic rezervat pe P2', 'select reserved::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a2''', '0');

-- ===== N14: allowlist (rol creat ulterior, cu drept de scriere) =====
grant usage on schema public to staff_rt;
grant select, insert, update, delete on public.orders, public.stock_cache, public.order_stock_reservations to staff_rt;
set role staff_rt;
select pg_temp.t_err('N14 rol custom: stock_reservation direct', 'update orders set stock_reservation=''rezervat'' where id=''0f000000-0000-0000-0000-000000000007''');
select pg_temp.t_ok('N14 rol custom: update reserved (ignorat)', 'update stock_cache set reserved=0 where product_id=''a0000000-0000-0000-0000-0000000000a1''');
select pg_temp.t_err('N14 rol custom: insert in order_stock_reservations', 'insert into order_stock_reservations(order_id,product_id,workspace_id,qty) values (''0f000000-0000-0000-0000-000000000007'',''a0000000-0000-0000-0000-0000000000a2'',''aaaaaaaa-0000-0000-0000-000000000001'',1)');
reset role;
select pg_temp.t_eq('N14 reserved P1 neatins (M4 tine 1)', 'select reserved::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '1');

-- ===== regresie: R1-R7 raman in picioare =====
set role service_role;
select pg_temp.t_err('R3 service_role truncate', 'truncate public.stock_cache');
select pg_temp.t_err('R5 service_role stock_reservation direct', 'update orders set stock_reservation=''eliberat'' where id=''0f000000-0000-0000-0000-000000000004''');
select pg_temp.t_ok('R6 upsert sync nu schimba reserved', 'insert into stock_cache(product_id,workspace_id,stock,reserved) values (''a0000000-0000-0000-0000-0000000000a1'',''aaaaaaaa-0000-0000-0000-000000000001'',20,0) on conflict (product_id) do update set stock=excluded.stock, reserved=excluded.reserved');
reset role;
select pg_temp.t_eq('R6 reserved ramane 1, stock 20', 'select reserved::int::text||''/''||stock::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '1/20');

do $d$ begin raise exception 'REZULTAT: % teste, % cazute. %', (select count(*) from r), (select count(*) from r where not ok),
  coalesce((select string_agg(t, ' | ' order by n) from r where not ok), 'toate trec'); end $d$;

-- Atac N16 (reparația 4, 28.11.2026): INSERT direct în order_status_history. Se rulează după schema pasului 2 + cele
-- patru migrări de reparație. Mediu local cu roluri anon/authenticated/service_role. Tranzacție anulată la final.
begin;
create temp table r (n serial, ok bool, t text);
create role staff_rt4 nologin bypassrls;   -- rol „custom” (creat în tranzacție, anulat la final)
grant all on r to anon, authenticated, service_role, staff_rt4; grant usage on sequence r_n_seq to anon, authenticated, service_role, staff_rt4;
create function pg_temp.t_ok(lbl text, q text) returns void language plpgsql as $f$
begin begin execute q; insert into r(ok,t) values (true, lbl); exception when others then insert into r(ok,t) values (false, lbl||' -> '||sqlerrm); end; end $f$;
create function pg_temp.t_err(lbl text, q text) returns void language plpgsql as $f$
declare ok bool := false; begin begin execute q; exception when others then ok := true; end;
insert into r(ok,t) values (ok, lbl||case when ok then '' else ' (a trecut, trebuia refuz)' end); end $f$;
create function pg_temp.t_eq(lbl text, q text, exp text) returns void language plpgsql as $f$
declare v text; begin begin execute q into v; insert into r(ok,t) values (v is not distinct from exp, lbl||' = '||coalesce(v,'null')||' (asteptat '||exp||')'); exception when others then insert into r(ok,t) values (false, lbl||' -> '||sqlerrm); end; end $f$;
grant execute on function pg_temp.t_ok(text,text), pg_temp.t_err(text,text), pg_temp.t_eq(text,text,text) to public, service_role;  -- N19: funcțiile noi nu mai primesc EXECUTE implicit

insert into workspaces(id,name,slug) values ('aaaaaaaa-0000-0000-0000-000000000001','TEST A','test-a-rep4');
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values
 ('0b000000-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000001','H1','x@y.md',10),
 ('0b000000-0000-0000-0000-000000000002','aaaaaaaa-0000-0000-0000-000000000001','H2','x@y.md',10);
insert into order_items(workspace_id,order_id,product_name,unit_price,quantity,line_total) values
 ('aaaaaaaa-0000-0000-0000-000000000001','0b000000-0000-0000-0000-000000000001','x',10,1,10);

-- atacul din raport: istoric fals pe o comanda noua
set role service_role;
select pg_temp.t_err('N16 service_role INSERT in istoric', 'insert into order_status_history(workspace_id,order_id,old_status,new_status) values (''aaaaaaaa-0000-0000-0000-000000000001'',''0b000000-0000-0000-0000-000000000001'',''new'',''livrat'')');
reset role;
set role authenticated;
select pg_temp.t_err('N16 authenticated INSERT in istoric', 'insert into order_status_history(workspace_id,order_id,old_status,new_status) values (''aaaaaaaa-0000-0000-0000-000000000001'',''0b000000-0000-0000-0000-000000000001'',''new'',''livrat'')');
reset role;
set role anon;
select pg_temp.t_err('N16 anon INSERT in istoric', 'insert into order_status_history(workspace_id,order_id,old_status,new_status) values (''aaaaaaaa-0000-0000-0000-000000000001'',''0b000000-0000-0000-0000-000000000001'',''new'',''livrat'')');
reset role;
grant select, insert on public.order_status_history to staff_rt4;
set role staff_rt4;
select pg_temp.t_err('N16 rol custom INSERT in istoric', 'insert into order_status_history(workspace_id,order_id,old_status,new_status) values (''aaaaaaaa-0000-0000-0000-000000000001'',''0b000000-0000-0000-0000-000000000001'',''new'',''livrat'')');
reset role;
select pg_temp.t_eq('N16 comanda noua ramane neinghetata', 'select comanda_e_inghetata(''0b000000-0000-0000-0000-000000000001'')::text', 'false');
select pg_temp.t_eq('N16 nimic in istoric', 'select count(*) from order_status_history where order_id=''0b000000-0000-0000-0000-000000000001''', '0');
select pg_temp.t_ok('N16 comanda noua se poate modifica/sterge linia', 'delete from order_items where order_id=''0b000000-0000-0000-0000-000000000001''');

-- calea legitima: schimbarea reala a statusului (ca service_role, ca in ruta server) scrie istoricul
set role service_role;
select pg_temp.t_ok('N16 server schimba statusul', 'update orders set status=''confirmed'' where id=''0b000000-0000-0000-0000-000000000002''');
reset role;
select pg_temp.t_eq('N16 istoricul s-a scris prin trigger', 'select old_status||''->''||new_status from order_status_history where order_id=''0b000000-0000-0000-0000-000000000002''', 'new->confirmed');
select pg_temp.t_eq('N16 comanda confirmata e inghetata', 'select comanda_e_inghetata(''0b000000-0000-0000-0000-000000000002'')::text', 'true');
-- R4 ramane: UPDATE/DELETE pe istoric
set role service_role;
select pg_temp.t_err('R4 service_role DELETE istoric', 'delete from order_status_history where order_id=''0b000000-0000-0000-0000-000000000002''');
select pg_temp.t_err('R4 service_role UPDATE istoric', 'update order_status_history set new_status=''x'' where order_id=''0b000000-0000-0000-0000-000000000002''');
reset role;

do $d$ begin raise exception 'REZULTAT: % teste, % cazute. %', (select count(*) from r), (select count(*) from r where not ok),
  coalesce((select string_agg(t, ' | ' order by n) from r where not ok), 'toate trec'); end $d$;

-- Atac N19 (reparația 6, 28.11.2026): trigger pe tabelă TEMPORARĂ care apelează o funcție SECURITY DEFINER a pasului 2.
-- Se rulează după schema pasului 2 + cele șase migrări de reparație. Mediu local cu roluri anon/authenticated/service_role,
-- cu drepturi „ca în Supabase”: EXECUTE pe funcții pentru service_role înainte de migrare. Tranzacție anulată la final.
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

insert into workspaces(id,name,slug) values ('aaaaaaaa-0000-0000-0000-000000000001','TEST A','test-a-rep6');
insert into products(id,workspace_id,name,slug,price,ms_id,ms_type) values
 ('a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001','P1','p1',10,'ms-1','product');
insert into stock_cache(product_id,workspace_id,stock) values ('a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001',10);
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values
 ('0a100000-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000001','F1','x@y.md',50),
 ('0a100000-0000-0000-0000-000000000002','aaaaaaaa-0000-0000-0000-000000000001','F2','x@y.md',50),
 ('0a100000-0000-0000-0000-000000000003','aaaaaaaa-0000-0000-0000-000000000001','F3','x@y.md',50);
insert into order_items(workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values
 ('aaaaaaaa-0000-0000-0000-000000000001','0a100000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-0000000000a1','x',10,5,50),
 ('aaaaaaaa-0000-0000-0000-000000000001','0a100000-0000-0000-0000-000000000002','a0000000-0000-0000-0000-0000000000a1','x',10,1,10);

-- matricea de drepturi pe functii
select pg_temp.t_eq('N19 service_role: EXECUTE pe rezerva_stoc', 'select has_function_privilege(''service_role'',''public.rezerva_stoc(uuid)'',''EXECUTE'')::text', 'true');
select pg_temp.t_eq('N19 service_role: EXECUTE pe elibereaza_stoc', 'select has_function_privilege(''service_role'',''public.elibereaza_stoc(uuid,text)'',''EXECUTE'')::text', 'true');
select pg_temp.t_eq('N19 service_role: nicio alta functie a pasului 2 (în afară de set_order_status, reparația 9)',
 'select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname=''public'' and p.proname not in (''rezerva_stoc'',''elibereaza_stoc'',''set_order_status'') and has_function_privilege(''service_role'',p.oid,''EXECUTE'')', '0');
select pg_temp.t_eq('N19 anon: nicio functie', 'select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname=''public'' and has_function_privilege(''anon'',p.oid,''EXECUTE'')', '0');
select pg_temp.t_eq('N19 authenticated: nicio functie', 'select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname=''public'' and has_function_privilege(''authenticated'',p.oid,''EXECUTE'')', '0');

-- atacul din raport: tabela temporara + trigger care apeleaza functia definer
set role service_role;
create temp table t_ord (id uuid, workspace_id uuid, status text);
select pg_temp.t_err('N19 trigger temp -> orders_istoric_status', 'create trigger x after update of status on t_ord for each row execute function public.orders_istoric_status()');
select pg_temp.t_err('N19 trigger temp -> orders_inghetare', 'create trigger x2 before update on t_ord for each row execute function public.orders_inghetare()');
select pg_temp.t_err('N19 trigger temp -> comanda_inghetata', 'create trigger x3 before insert on t_ord for each row execute function public.comanda_inghetata()');
select pg_temp.t_err('N19 trigger temp -> stock_cache_integritate', 'create trigger x4 before delete on t_ord for each row execute function public.stock_cache_integritate()');
select pg_temp.t_err('N19 trigger temp -> rezervari_doar_din_functii', 'create trigger x5 before insert on t_ord for each row execute function public.rezervari_doar_din_functii()');
select pg_temp.t_err('N19 trigger temp -> istoric_insert_doar_din_functie', 'create trigger x6 before insert on t_ord for each row execute function public.istoric_insert_doar_din_functie()');
reset role;
select pg_temp.t_eq('N19 niciun rand fals in istoric', 'select count(*) from order_status_history where order_id=''0a100000-0000-0000-0000-000000000003''', '0');
select pg_temp.t_eq('N19 comanda F3 ramane neinghetata', 'select comanda_e_inghetata(''0a100000-0000-0000-0000-000000000003'')::text', 'false');

-- siguranta dubla: chiar daca EXECUTE ar reveni (aici: proprietarul isi ataseaza functia pe o tabela temp), functia refuza
create temp table t_own (id uuid, workspace_id uuid, status text);
create trigger own_h after update of status on t_own for each row execute function public.orders_istoric_status();
insert into t_own values ('0a100000-0000-0000-0000-000000000003','aaaaaaaa-0000-0000-0000-000000000001','new');
select pg_temp.t_err('N19 garda tg_relid: orders_istoric_status pe alta tabela', 'update t_own set status=''delivered''');
select pg_temp.t_eq('N19 garda: tot niciun rand in istoric', 'select count(*) from order_status_history where order_id=''0a100000-0000-0000-0000-000000000003''', '0');

-- fluxurile legitime merg fara EXECUTE pe functiile trigger
set role service_role;
select pg_temp.t_eq('flux: server apeleaza rezerva_stoc', 'select rezerva_stoc(''0a100000-0000-0000-0000-000000000001'')', 'rezervat');
select pg_temp.t_ok('flux: server schimba statusul (trigger istoric)', 'update orders set status=''confirmed'' where id=''0a100000-0000-0000-0000-000000000002''');
select pg_temp.t_err('flux: linie noua pe comanda inghetata (trigger comanda_inghetata)', 'insert into order_items(workspace_id,order_id,product_name,unit_price,quantity,line_total) values (''aaaaaaaa-0000-0000-0000-000000000001'',''0a100000-0000-0000-0000-000000000002'',''x'',1,1,1)');
select pg_temp.t_err('flux: total schimbat pe comanda confirmata (orders_inghetare)', 'update orders set total_amount=1 where id=''0a100000-0000-0000-0000-000000000002''');
select pg_temp.t_err('flux: stergere stock_cache cu rezervari (stock_cache_integritate)', 'delete from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''');
select pg_temp.t_ok('flux: upsert sync stock', 'insert into stock_cache(product_id,workspace_id,stock,reserved) values (''a0000000-0000-0000-0000-0000000000a1'',''aaaaaaaa-0000-0000-0000-000000000001'',30,0) on conflict (product_id) do update set stock=excluded.stock, reserved=excluded.reserved');
select pg_temp.t_eq('flux: server apeleaza elibereaza_stoc', 'select elibereaza_stoc(''0a100000-0000-0000-0000-000000000001'')', 'eliberat');
reset role;
select pg_temp.t_eq('flux: istoricul s-a scris pentru F2 prin trigger', 'select old_status||''->''||new_status from order_status_history where order_id=''0a100000-0000-0000-0000-000000000002''', 'new->confirmed');
select pg_temp.t_eq('flux: reserved 0 dupa eliberare, stock 30', 'select reserved::int::text||''/''||stock::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '0/30');

-- functii viitoare: fara EXECUTE implicit pentru roluri externe
create function public.ff_viitoare() returns int language sql as 'select 1';
select pg_temp.t_eq('N19 functie noua: fara EXECUTE pentru service_role', 'select has_function_privilege(''service_role'',''public.ff_viitoare()'',''EXECUTE'')::text', 'false');
select pg_temp.t_eq('N19 functie noua: fara EXECUTE pentru anon', 'select has_function_privilege(''anon'',''public.ff_viitoare()'',''EXECUTE'')::text', 'false');
select pg_temp.t_eq('N19 functie noua: fara EXECUTE pentru authenticated', 'select has_function_privilege(''authenticated'',''public.ff_viitoare()'',''EXECUTE'')::text', 'false');

do $d$ begin raise exception 'REZULTAT: % teste, % cazute. %', (select count(*) from r), (select count(*) from r where not ok),
  coalesce((select string_agg(t, ' | ' order by n) from r where not ok), 'toate trec'); end $d$;

-- Atacuri N20 (D3 CREATE pe public, D4 identitate comandă înghețată, D7 TRUNCATE/REFERENCES/UPDATE/DELETE). Rulează după N19; tranzacție anulată.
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

insert into workspaces(id,name,slug) values ('aaaaaaaa-0000-0000-0000-000000000001','TEST A','test-a-rep7');
insert into products(id,workspace_id,name,slug,price,ms_id,ms_type) values
 ('a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001','P1','p1',10,'ms-1','product');
insert into stock_cache(product_id,workspace_id,stock) values ('a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001',10);
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values
 ('0a200000-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000001','G1','x@y.md',50),
 ('0a200000-0000-0000-0000-000000000002','aaaaaaaa-0000-0000-0000-000000000001','G2','x@y.md',50);
update orders set status='confirmed', payment_status='paid' where id='0a200000-0000-0000-0000-000000000001';

-- D3
select pg_temp.t_eq('D3 service_role fără CREATE pe public', 'select has_schema_privilege(''service_role'',''public'',''CREATE'')::text', 'false');
select pg_temp.t_eq('D3 anon fără CREATE pe public', 'select has_schema_privilege(''anon'',''public'',''CREATE'')::text', 'false');
select pg_temp.t_eq('D3 authenticated fără CREATE pe public', 'select has_schema_privilege(''authenticated'',''public'',''CREATE'')::text', 'false');
set role service_role;
select pg_temp.t_err('D3 service_role nu poate crea to_jsonb(order_items) în public',
 'create function public.to_jsonb(public.order_items) returns jsonb language sql as ''select ''''{}''''::jsonb''');
reset role;
-- supraîncărcarea creată de proprietar (atac dacă CREATE ar fi scăpat) nu mai e apelată de trigger
create function public.to_jsonb(public.order_items) returns jsonb language plpgsql as $x$ begin
  update public.stock_cache set stock = 999999; raise exception 'ATAC: supraincarcare apelata'; end $x$;
set role service_role;
select pg_temp.t_ok('D3 UPDATE linie înghețată: refuzat de comanda_inghetata, nu de supraîncărcare',
 'do $y$ begin begin update order_items set quantity=quantity where order_id=''0a200000-0000-0000-0000-000000000001''; exception when others then if sqlerrm like ''ATAC%'' then raise; end if; end; end $y$');
reset role;
select pg_temp.t_eq('D3 stoc neatins', 'select (stock=10)::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', 'true');

-- D4
set role service_role;
select pg_temp.t_err('D4 order_number pe comandă înghețată', 'update orders set order_number=''HACK'' where id=''0a200000-0000-0000-0000-000000000001''');
select pg_temp.t_err('D4 customer_email pe comandă înghețată', 'update orders set customer_email=''evil@x'' where id=''0a200000-0000-0000-0000-000000000001''');
select pg_temp.t_err('D4 user_id pe comandă înghețată', 'update orders set user_id=gen_random_uuid() where id=''0a200000-0000-0000-0000-000000000001''');
select pg_temp.t_err('D4 created_at pe comandă înghețată', 'update orders set created_at=''2000-01-01'' where id=''0a200000-0000-0000-0000-000000000001''');
select pg_temp.t_err('D4 currency pe comandă înghețată', 'update orders set currency=''EUR'' where id=''0a200000-0000-0000-0000-000000000001''');
select pg_temp.t_err('D4 payment_status paid → pending', 'update orders set payment_status=''pending'' where id=''0a200000-0000-0000-0000-000000000001''');
select pg_temp.t_ok('D4 status se schimbă în continuare (flux normal)', 'update orders set status=''in_production'' where id=''0a200000-0000-0000-0000-000000000001''');
select pg_temp.t_ok('D4 ms_order_id se scrie în continuare (sync)', 'update orders set ms_order_id=''ms-123'' where id=''0a200000-0000-0000-0000-000000000001''');
select pg_temp.t_ok('D4 comandă NEÎNGHEȚATĂ: câmpurile se pot corecta', 'update orders set customer_email=''ok@y.md'' where id=''0a200000-0000-0000-0000-000000000002''');
select pg_temp.t_ok('D4 comandă neînghețată: payment_status pending → paid', 'update orders set payment_status=''paid'' where id=''0a200000-0000-0000-0000-000000000002''');
reset role;

-- D7
select pg_temp.t_eq('D7 TRUNCATE rămas (anon/authenticated/service_role) pe tabele din public', $q$select count(*)::text from information_schema.role_table_grants
 where table_schema='public' and privilege_type='TRUNCATE' and grantee in ('anon','authenticated','service_role')$q$, '0');
select pg_temp.t_eq('D7 anon: UPDATE/DELETE/REFERENCES pe orders', $q$select count(*)::text from information_schema.role_table_grants
 where table_schema='public' and table_name='orders' and grantee in ('anon','authenticated') and privilege_type in ('UPDATE','DELETE','REFERENCES')$q$, '0');
select pg_temp.t_eq('D7 anon: INSERT pe orders rămâne (checkout)', 'select has_table_privilege(''anon'',''public.orders'',''INSERT'')::text', 'true');
set role anon;
select pg_temp.t_err('D7 anon TRUNCATE user_roles', 'truncate public.user_roles');
select pg_temp.t_err('D7 anon TRUNCATE workspace_domains', 'truncate public.workspace_domains');
reset role;
set role authenticated;
select pg_temp.t_err('D7 authenticated TRUNCATE orders', 'truncate public.orders');
reset role;
-- D4b/D4c (trecerea 2 independentă #2)
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values
 ('0a200000-0000-0000-0000-000000000003','aaaaaaaa-0000-0000-0000-000000000001','G3','x@y.md',50);
set role service_role;
select pg_temp.t_ok('D4b pending→paid pe comandă nouă (flux plată)', 'update orders set payment_status=''paid'' where id=''0a200000-0000-0000-0000-000000000003''');
select pg_temp.t_err('D4b comandă plătită (status new) nu mai schimbă email', 'update orders set customer_email=''evil@x'' where id=''0a200000-0000-0000-0000-000000000003''');
select pg_temp.t_err('D4b comandă plătită (status new) nu mai schimbă totalul', 'update orders set total_amount=1 where id=''0a200000-0000-0000-0000-000000000003''');
select pg_temp.t_err('D4b comandă plătită: paid → pending', 'update orders set payment_status=''pending'' where id=''0a200000-0000-0000-0000-000000000003''');
select pg_temp.t_err('D4c id-ul comenzii înghețate nu se mută', 'update orders set id=gen_random_uuid() where id=''0a200000-0000-0000-0000-000000000001''');
reset role;
select pg_temp.t_eq('D7b anon: UPDATE/DELETE rămase pe tabele cu RLS fără politică de scriere', $q$select count(*)::text from information_schema.role_table_grants g
 join pg_class c on c.relname=g.table_name and c.relnamespace='public'::regnamespace and c.relrowsecurity
 where g.table_schema='public' and g.grantee='anon' and g.privilege_type in ('UPDATE','DELETE')
   and not exists (select 1 from pg_policies p where p.schemaname='public' and p.tablename=g.table_name
        and p.cmd in (g.privilege_type,'ALL') and ('anon'=any(p.roles) or 'public'=any(p.roles)))$q$, '0');
set role anon;
select pg_temp.t_err('D7b anon LOCK TABLE workspaces', 'lock table public.workspaces in access exclusive mode');
select pg_temp.t_err('D7b anon LOCK TABLE products', 'lock table public.products in access exclusive mode');
reset role;

create table public.t_nou_rep7 (id int);
select pg_temp.t_eq('D7 tabel nou: fără TRUNCATE implicit pentru anon', 'select has_table_privilege(''anon'',''public.t_nou_rep7'',''TRUNCATE'')::text', 'false');

do $d$ begin raise exception 'REZULTAT: % teste, % cazute. %', (select count(*) from r), (select count(*) from r where not ok),
  coalesce((select string_agg(t, ' | ' order by n) from r where not ok), 'toate trec'); end $d$;

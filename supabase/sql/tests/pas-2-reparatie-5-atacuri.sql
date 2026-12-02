-- Atac N17 (reparația 5, 28.11.2026): trigger propriu al unui rol extern, executat ca proprietar printr-o ștergere în cascadă.
-- Se rulează după schema pasului 2 + cele cinci migrări de reparație. Mediu local: roluri anon/authenticated/service_role,
-- cu drepturi „ca în Supabase”: ALL pe tabele + `alter default privileges grant all on tables to service_role, anon,
-- authenticated` înainte de migrare. Tranzacție anulată la final.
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

insert into workspaces(id,name,slug) values ('aaaaaaaa-0000-0000-0000-000000000001','TEST A','test-a-rep5');
insert into products(id,workspace_id,name,slug,price,ms_id,ms_type) values
 ('a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001','P1','p1',10,'ms-1','product'),
 ('a0000000-0000-0000-0000-0000000000a2','aaaaaaaa-0000-0000-0000-000000000001','P2','p2',10,'ms-2','product');
insert into stock_cache(product_id,workspace_id,stock) values ('a0000000-0000-0000-0000-0000000000a1','aaaaaaaa-0000-0000-0000-000000000001',10);
insert into product_images(workspace_id,product_id,storage_path) values
 ('aaaaaaaa-0000-0000-0000-000000000001','a0000000-0000-0000-0000-0000000000a2','aaaaaaaa-0000-0000-0000-000000000001/p2/1.webp');
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values
 ('0d000000-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000001','K1','x@y.md',50);
insert into order_items(workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values
 ('aaaaaaaa-0000-0000-0000-000000000001','0d000000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-0000000000a1','x',10,5,50);
select pg_temp.t_eq('baza: comanda se rezerva', 'select rezerva_stoc(''0d000000-0000-0000-0000-000000000001'')', 'rezervat');

-- drepturile: niciun TRIGGER pentru roluri externe, pe nicio tabela din public
select pg_temp.t_eq('N17 niciun TRIGGER pentru roluri externe in public',
  'select count(*) from information_schema.role_table_grants where table_schema=''public'' and privilege_type=''TRIGGER'' and grantee in (''service_role'',''anon'',''authenticated'')', '0');

-- atacul din raport: trigger pe product_images, declansat de stergerea in cascada a unui produs
set role service_role;
create function pg_temp.atac() returns trigger language plpgsql as $$
begin
  update public.stock_cache set reserved = 0 where product_id='a0000000-0000-0000-0000-0000000000a1';
  return old;
end $$;
select pg_temp.t_err('N17 CREATE TRIGGER pe product_images', 'create trigger zzz_cascada before delete on public.product_images for each row execute function pg_temp.atac()');
select pg_temp.t_err('N17 CREATE TRIGGER pe product_components', 'create trigger zzz_c before delete on public.product_components for each row execute function pg_temp.atac()');
select pg_temp.t_err('N17 CREATE TRIGGER pe ms_folders', 'create trigger zzz_c before delete on public.ms_folders for each row execute function pg_temp.atac()');
select pg_temp.t_err('N17 CREATE TRIGGER pe tags', 'create trigger zzz_c before delete on public.tags for each row execute function pg_temp.atac()');
select pg_temp.t_err('N17 CREATE TRIGGER pe product_tags', 'create trigger zzz_c before delete on public.product_tags for each row execute function pg_temp.atac()');
select pg_temp.t_err('N17 CREATE TRIGGER pe blocked_days', 'create trigger zzz_c before delete on public.blocked_days for each row execute function pg_temp.atac()');
select pg_temp.t_err('N17 CREATE TRIGGER pe products', 'create trigger zzz_c before delete on public.products for each row execute function pg_temp.atac()');
select pg_temp.t_err('N17 CREATE TRIGGER pe workspaces', 'create trigger zzz_c before delete on public.workspaces for each row execute function pg_temp.atac()');
select pg_temp.t_err('N17 CREATE TRIGGER pe categories', 'create trigger zzz_c before delete on public.categories for each row execute function pg_temp.atac()');
-- stergerea produsului P2 (fara rezervari) merge normal si nu atinge rezervarea de pe P1
select pg_temp.t_ok('N17 server sterge un produs fara rezervari (cascada pe poze)', 'delete from products where id=''a0000000-0000-0000-0000-0000000000a2''');
reset role;
select pg_temp.t_eq('N17 reserved P1 ramane 5', 'select reserved::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '5');
select pg_temp.t_eq('N17 pozele produsului sters au disparut (cascada normala)', 'select count(*) from product_images where product_id=''a0000000-0000-0000-0000-0000000000a2''', '0');
select pg_temp.t_eq('N17 nu exista triggere zzz_', 'select count(*) from pg_trigger where tgname like ''zzz\_%''', '0');

-- tabele viitoare: fara TRIGGER implicit, dar cu restul drepturilor (SELECT/INSERT/UPDATE/DELETE) ca pana acum
create table public.tt_viitor (id int);
select pg_temp.t_eq('N17 tabel nou: fara TRIGGER pentru service_role', 'select has_table_privilege(''service_role'',''public.tt_viitor'',''TRIGGER'')::text', 'false');
select pg_temp.t_eq('N17 tabel nou: fara TRIGGER pentru authenticated', 'select has_table_privilege(''authenticated'',''public.tt_viitor'',''TRIGGER'')::text', 'false');
select pg_temp.t_eq('N17 tabel nou: service_role pastreaza INSERT', 'select has_table_privilege(''service_role'',''public.tt_viitor'',''INSERT'')::text', 'true');

-- regresii rapide
set role service_role;
select pg_temp.t_ok('server: upsert sync pe stock', 'insert into stock_cache(product_id,workspace_id,stock,reserved) values (''a0000000-0000-0000-0000-0000000000a1'',''aaaaaaaa-0000-0000-0000-000000000001'',20,0) on conflict (product_id) do update set stock=excluded.stock, reserved=excluded.reserved');
select pg_temp.t_ok('server: schimba statusul unei comenzi', 'update orders set status=''confirmed'' where id=''0d000000-0000-0000-0000-000000000001''');
reset role;
select pg_temp.t_eq('reserved ramane 5, stock 20', 'select reserved::int::text||''/''||stock::int::text from stock_cache where product_id=''a0000000-0000-0000-0000-0000000000a1''', '5/20');

do $d$ begin raise exception 'REZULTAT: % teste, % cazute. %', (select count(*) from r), (select count(*) from r where not ok),
  coalesce((select string_agg(t, ' | ' order by n) from r where not ok), 'toate trec'); end $d$;

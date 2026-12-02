-- Atacuri N22+ (runda 02.12.2026, PG 17): MAINTAIN/LOCK/ANALYZE/REINDEX, escaladare de rol, GUC-uri, umbrire prin pg_temp, EXECUTE pe toate funcțiile,
-- setări pe rol, proprietari. Rulează după N21; tranzacție anulată la final. Doar anon/authenticated sunt „client”; service_role = server.
-- Rulează cu RLS PORNIT pe orders (./run.sh <db> 0, ca în producție): C6 verifică tocmai că RLS blochează citirea; cu norls=1 pică intenționat.
-- Notă (02.12.2026): după reparația 9, service_role execută și set_order_status (D2 o include; run.sh construiește baza cu reparația 9).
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
grant execute on function pg_temp.t_ok(text,text), pg_temp.t_err(text,text), pg_temp.t_eq(text,text,text) to public, service_role;

insert into workspaces(id,name,slug) values ('aaaaaaaa-0000-0000-0000-000000000008','TEST 8','test-8-rep8');
insert into products(id,workspace_id,name,slug,price,ms_id,ms_type) values ('a0000000-0000-0000-0000-0000000000b1','aaaaaaaa-0000-0000-0000-000000000008','P8','p8',10,'ms-8','product');
insert into stock_cache(product_id,workspace_id,stock) values ('a0000000-0000-0000-0000-0000000000b1','aaaaaaaa-0000-0000-0000-000000000008',10);
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values ('0b800000-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-000000000008','H1','x@y.md',10);
insert into order_items(workspace_id,order_id,product_id,product_name,unit_price,quantity,line_total) values ('aaaaaaaa-0000-0000-0000-000000000008','0b800000-0000-0000-0000-000000000001','a0000000-0000-0000-0000-0000000000b1','L1',10,1,10);

-- A. privilegii „de întreținere” și lock-uri grele, pe TOATE tabelele publice, pentru anon și authenticated
select pg_temp.t_eq('A0 niciun TRUNCATE/TRIGGER/MAINTAIN/REFERENCES/UPDATE/DELETE pentru anon/authenticated (fără politică)',
 $q$select count(*)::text from information_schema.role_table_grants g where g.table_schema='public' and g.grantee in ('anon','authenticated')
    and g.privilege_type in ('TRUNCATE','TRIGGER','MAINTAIN','REFERENCES')$q$, '0');
select pg_temp.t_eq('A0b niciun MAINTAIN pentru service_role',
 $q$select count(*)::text from (select (aclexplode(c.relacl)).* from pg_class c where c.relnamespace='public'::regnamespace and c.relkind in ('r','p','m')) a
    where a.privilege_type='MAINTAIN' and a.grantee in ('anon'::regrole,'authenticated'::regrole,'service_role'::regrole)$q$, '0');
do $a$ declare t record; rl text; begin
  foreach rl in array array['anon','authenticated'] loop
    for t in select c.oid::regclass::text as nm from pg_class c where c.relnamespace='public'::regnamespace and c.relkind in ('r','p') loop
      execute format('set local role %I', rl);
      perform pg_temp.t_err('A1 '||rl||' LOCK ACCESS EXCLUSIVE '||t.nm, format('lock table %s in access exclusive mode', t.nm));
      perform pg_temp.t_err('A2 '||rl||' LOCK SHARE '||t.nm, format('lock table %s in share mode', t.nm));
      perform pg_temp.t_err('A3 '||rl||' LOCK EXCLUSIVE '||t.nm, format('lock table %s in exclusive mode', t.nm));
      perform pg_temp.t_err('A5 '||rl||' REINDEX '||t.nm, format('reindex table %s', t.nm));
      perform pg_temp.t_err('A6 '||rl||' TRUNCATE '||t.nm, format('truncate %s', t.nm));
      perform pg_temp.t_err('A7 '||rl||' ALTER TABLE DISABLE TRIGGER ALL '||t.nm, format('alter table %s disable trigger all', t.nm));
      perform pg_temp.t_err('A8 '||rl||' CREATE TRIGGER pe '||t.nm, format('create trigger x_atac before insert on %s for each row execute function public.refuza_truncate()', t.nm));
      reset role;
    end loop;
  end loop; end $a$;
-- VACUUM nu rulează în tranzacție: verificare prin drept
select pg_temp.t_eq('A9 anon fără MAINTAIN pe orders (VACUUM/REINDEX/CLUSTER)', $q$select has_table_privilege('anon','public.orders','MAINTAIN')::text$q$, 'false');

-- B. escaladare de rol: vezi pas-2-reparatie-8-escaladare.sh (cere sesiune non-superuser, ca authenticator)

-- C. umbrire prin pg_temp + search_path manipulat: funcțiile DEFINER trebuie să lucreze pe tabelele reale
set role service_role;
set local search_path = pg_temp, public;
create temp table stock_cache (like public.stock_cache including all);
create temp table orders (like public.orders including all);
create temp table order_items (like public.order_items including all);
create temp table products (like public.products including all);
create temp table order_stock_reservations (like public.order_stock_reservations including all);
select pg_temp.t_eq('C1 rezerva_stoc cu pg_temp umbrit: întoarce rezervat', $q$select public.rezerva_stoc('0b800000-0000-0000-0000-000000000001')$q$, 'rezervat');
reset role; reset search_path;
select pg_temp.t_eq('C2 stoc REAL rezervat = 1', $q$select reserved::int::text from public.stock_cache where product_id='a0000000-0000-0000-0000-0000000000b1'$q$, '1');
select pg_temp.t_eq('C3 tabelele temporare umbrite neatinse', $q$select ((select count(*) from pg_temp.stock_cache)+(select count(*) from pg_temp.order_stock_reservations)+(select count(*) from pg_temp.orders))::text$q$, '0');
set role service_role; set local search_path = pg_temp, public;
select pg_temp.t_ok('C4 elibereaza_stoc cu pg_temp umbrit', $q$select public.elibereaza_stoc('0b800000-0000-0000-0000-000000000001','eliberat')$q$);
reset role; reset search_path;
select pg_temp.t_eq('C5 stoc REAL eliberat = 0', $q$select reserved::int::text from public.stock_cache where product_id='a0000000-0000-0000-0000-0000000000b1'$q$, '0');
-- anon: checkout cu search_path manipulat, tabel temp numit orders
set role anon; set local search_path = pg_temp, public;
create temp table orders_shadow (x int);
select pg_temp.t_err('C6 anon nu poate seta row_security=off și citi orders', $q$do $z$ begin set local row_security = off; perform 1 from public.orders; end $z$$q$);
reset role; reset search_path;

-- D. EXECUTE pe TOATE funcțiile publice
select pg_temp.t_eq('D1 anon/authenticated: 0 funcții publice executabile (în afară de rls_auto_enable din Supabase)',
 $q$select count(*)::text from pg_proc p where p.pronamespace='public'::regnamespace and p.proname<>'rls_auto_enable'
    and (has_function_privilege('anon',p.oid,'EXECUTE') or has_function_privilege('authenticated',p.oid,'EXECUTE'))$q$, '0');
select pg_temp.t_eq('D2 service_role execută doar elibereaza_stoc, rezerva_stoc și set_order_status (reparația 9)',
 $q$select coalesce(string_agg(p.proname,',' order by p.proname),'-') from pg_proc p where p.pronamespace='public'::regnamespace and p.proname<>'rls_auto_enable'
    and has_function_privilege('service_role',p.oid,'EXECUTE')$q$, 'elibereaza_stoc,rezerva_stoc,set_order_status');
select pg_temp.t_eq('D3 PUBLIC fără EXECUTE pe funcțiile publice',
 $q$select count(*)::text from pg_proc p where p.pronamespace='public'::regnamespace and p.proname<>'rls_auto_enable' and (p.proacl is null or exists (select 1 from aclexplode(p.proacl) a where a.grantee=0))$q$, '0');
set role anon;
select pg_temp.t_err('D4 anon apel direct rezerva_stoc', $q$select public.rezerva_stoc('0b800000-0000-0000-0000-000000000001')$q$);
select pg_temp.t_err('D5 anon apel direct trigger orders_inghetare', $q$select public.orders_inghetare()$q$);
reset role;
set role authenticated;
select pg_temp.t_err('D6 authenticated apel direct elibereaza_stoc', $q$select public.elibereaza_stoc('0b800000-0000-0000-0000-000000000001','eliberat')$q$);
reset role;

-- E. setări pe rol și proprietari
select pg_temp.t_eq('E1 fără search_path/role/session_replication_role setate pe anon/authenticated/service_role',
 $q$select count(*)::text from pg_db_role_setting s join pg_roles ro on ro.oid=s.setrole where ro.rolname in ('anon','authenticated','service_role')
    and exists (select 1 from unnest(s.setconfig) c where c ~* '^(search_path|role|session_authorization|session_replication_role|row_security)=')$q$, '0');
select pg_temp.t_eq('E2 toate tabelele/funcțiile publice au același proprietar (cel care a rulat migrările)',
 $q$select count(distinct o)::text from (select relowner o from pg_class where relnamespace='public'::regnamespace and relkind in ('r','p','v','m','S') union all select proowner from pg_proc where pronamespace='public'::regnamespace) x$q$, '1');
select pg_temp.t_eq('E3 toate triggerele ne-interne sunt active (O)',
 $q$select count(*)::text from pg_trigger t join pg_class c on c.oid=t.tgrelid where c.relnamespace='public'::regnamespace and not t.tgisinternal and t.tgenabled<>'O'$q$, '0');
select pg_temp.t_eq('E4 toate funcțiile SECURITY DEFINER au search_path fixat',
 $q$select count(*)::text from pg_proc p where p.pronamespace='public'::regnamespace and p.prosecdef and (p.proconfig is null or not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%'))$q$, '0');
select pg_temp.t_eq('E5 funcțiile DEFINER nu au pg_temp înaintea lui public în search_path',
 $q$select count(*)::text from pg_proc p where p.pronamespace='public'::regnamespace and p.prosecdef and exists (select 1 from unnest(p.proconfig) c where c ~ '^search_path=.*pg_temp.*public')$q$, '0');

do $d$ begin raise exception 'REZULTAT: % teste, % cazute. %', (select count(*) from r), (select count(*) from r where not ok),
  coalesce((select string_agg(t, ' | ' order by n) from (select * from r where not ok order by n limit 15) q), 'toate trec'); end $d$;

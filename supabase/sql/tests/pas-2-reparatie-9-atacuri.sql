-- Teste reparația 9 (02.12.2026): set_order_status + changed_by în order_status_history. Rulează după N21 + reparația 9.
-- Tranzacție anulată la final (raise exception cu rezumatul). Doar anon/authenticated sunt „client”; service_role = server.
begin;
create temp table r (n serial, ok bool, t text);
grant all on r to anon, authenticated, service_role; grant usage on sequence r_n_seq to anon, authenticated, service_role;
create function pg_temp.t_ok(lbl text, q text) returns void language plpgsql as $f$
begin begin execute q; insert into r(ok,t) values (true, lbl); exception when others then insert into r(ok,t) values (false, lbl||' -> '||sqlerrm); end; end $f$;
create function pg_temp.t_err(lbl text, q text) returns void language plpgsql as $f$
declare ok bool := false; begin begin execute q; exception when others then ok := true; end;
insert into r(ok,t) values (ok, lbl||case when ok then '' else ' (a trecut, trebuia refuz)' end); end $f$;
create function pg_temp.t_eq(lbl text, q text, exp text) returns void language plpgsql as $f$
declare v text; begin begin execute q into v; insert into r(ok,t) values (v is not distinct from exp, lbl||' = '||coalesce(v,'null')||' (asteptat '||coalesce(exp,'null')||')'); exception when others then insert into r(ok,t) values (false, lbl||' -> '||sqlerrm); end; end $f$;
grant execute on function pg_temp.t_ok(text,text), pg_temp.t_err(text,text), pg_temp.t_eq(text,text,text) to public, service_role;

-- Date: 2 workspace-uri, comenzi în fiecare, utilizatori cu roluri diferite
insert into workspaces(id,name,slug) values ('aaaaaaaa-0000-0000-0000-000000000091','TEST 9A','test-9a'),('aaaaaaaa-0000-0000-0000-000000000092','TEST 9B','test-9b');
insert into orders(id,workspace_id,order_number,customer_email,total_amount) values
 ('0b900000-0000-0000-0000-00000000000a','aaaaaaaa-0000-0000-0000-000000000091','A1','a@x.md',10),
 ('0b900000-0000-0000-0000-00000000000b','aaaaaaaa-0000-0000-0000-000000000092','B1','b@x.md',10),
 ('0b900000-0000-0000-0000-00000000000c','aaaaaaaa-0000-0000-0000-000000000091','A2','c@x.md',10),
 ('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','A3','d@x.md',10);
insert into user_roles(user_id,role,workspace_id) values
 ('bbbbbbbb-0000-0000-0000-000000000001','admin','aaaaaaaa-0000-0000-0000-000000000091'),        -- U1: admin în A
 ('bbbbbbbb-0000-0000-0000-000000000002','operator','aaaaaaaa-0000-0000-0000-000000000092'),     -- U2: operator doar în B
 ('bbbbbbbb-0000-0000-0000-000000000003','viewer','aaaaaaaa-0000-0000-0000-000000000091'),       -- U3: rol necunoscut în A
 ('bbbbbbbb-0000-0000-0000-000000000004','super_admin','aaaaaaaa-0000-0000-0000-000000000092');  -- U4: super_admin în B

-- A. cele 6 statusuri, pe rând, ca service_role (calea reală a aplicației)
set local role service_role;
select pg_temp.t_eq('A1 new→confirmed', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000a','aaaaaaaa-0000-0000-0000-000000000091','confirmed','bbbbbbbb-0000-0000-0000-000000000001')$q$, 'confirmed');
select pg_temp.t_eq('A2 →in_production', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000a','aaaaaaaa-0000-0000-0000-000000000091','in_production','bbbbbbbb-0000-0000-0000-000000000001')$q$, 'in_production');
select pg_temp.t_eq('A3 →shipped', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000a','aaaaaaaa-0000-0000-0000-000000000091','shipped','bbbbbbbb-0000-0000-0000-000000000001')$q$, 'shipped');
select pg_temp.t_eq('A4 →delivered', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000a','aaaaaaaa-0000-0000-0000-000000000091','delivered','bbbbbbbb-0000-0000-0000-000000000001')$q$, 'delivered');
select pg_temp.t_err('A5 delivered e terminal: →cancelled refuzat (reparația 11)', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000a','aaaaaaaa-0000-0000-0000-000000000091','cancelled','bbbbbbbb-0000-0000-0000-000000000001')$q$);
select pg_temp.t_err('A6 același status refuzat (reparația 11)', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000a','aaaaaaaa-0000-0000-0000-000000000091','delivered','bbbbbbbb-0000-0000-0000-000000000001')$q$);
select pg_temp.t_eq('A7 „new” se poate seta înapoi', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000c','aaaaaaaa-0000-0000-0000-000000000091','confirmed','bbbbbbbb-0000-0000-0000-000000000001')$q$, 'confirmed');
select pg_temp.t_eq('A8 …→new', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000c','aaaaaaaa-0000-0000-0000-000000000091','new','bbbbbbbb-0000-0000-0000-000000000001')$q$, 'new');
reset role;
select pg_temp.t_eq('A9 istoric comanda A1: exact 4 rânduri (fără duplicate, fără rând la același status)',
 $q$select count(*)::text from order_status_history where order_id='0b900000-0000-0000-0000-00000000000a'$q$, '4');
select pg_temp.t_eq('A10 toate cele 4 au changed_by = U1',
 $q$select count(*)::text from order_status_history where order_id='0b900000-0000-0000-0000-00000000000a' and changed_by='bbbbbbbb-0000-0000-0000-000000000001'$q$, '4');
select pg_temp.t_eq('A11 lanțul de tranziții e complet (comparat sortat; changed_at e identic în aceeași tranzacție)',
 $q$select string_agg(old_status||'>'||new_status, ',' order by old_status||'>'||new_status) from order_status_history where order_id='0b900000-0000-0000-0000-00000000000a'$q$,
 'confirmed>in_production,in_production>shipped,new>confirmed,shipped>delivered');
select pg_temp.t_eq('A12 statusul final în orders = delivered', $q$select status from orders where id='0b900000-0000-0000-0000-00000000000a'$q$, 'delivered');
select pg_temp.t_eq('A13 comanda A2: confirmed apoi new = 2 rânduri', $q$select count(*)::text from order_status_history where order_id='0b900000-0000-0000-0000-00000000000c'$q$, '2');

-- B. actor nepermis: nimic nu se schimbă, nimic nu intră în istoric
set local role service_role;
select pg_temp.t_err('B1 actor fără rol în workspace-ul comenzii (operator din B pe A)', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','confirmed','bbbbbbbb-0000-0000-0000-000000000002')$q$);
select pg_temp.t_err('B2 rol necunoscut (viewer)', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','confirmed','bbbbbbbb-0000-0000-0000-000000000003')$q$);
select pg_temp.t_err('B3 super_admin din alt workspace (B) nu are drepturi în A', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','confirmed','bbbbbbbb-0000-0000-0000-000000000004')$q$);
select pg_temp.t_err('B4 actor inexistent', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','confirmed','bbbbbbbb-0000-0000-0000-0000000000ff')$q$);
select pg_temp.t_eq('B5 comandă din alt workspace (B1 cerută ca A, de admin din A) → null, neatinsă',
 $q$select coalesce(public.set_order_status('0b900000-0000-0000-0000-00000000000b','aaaaaaaa-0000-0000-0000-000000000091','confirmed','bbbbbbbb-0000-0000-0000-000000000001'),'null')$q$, 'null');
reset role;
select pg_temp.t_eq('B6 comanda A3 neschimbată', $q$select status from orders where id='0b900000-0000-0000-0000-00000000000d'$q$, 'new');
select pg_temp.t_eq('B7 comanda B1 neschimbată', $q$select status from orders where id='0b900000-0000-0000-0000-00000000000b'$q$, 'new');
select pg_temp.t_eq('B8 zero rânduri de istoric pentru A3 și B1', $q$select count(*)::text from order_status_history where order_id in ('0b900000-0000-0000-0000-00000000000d','0b900000-0000-0000-0000-00000000000b')$q$, '0');

-- C. intrări invalide
set local role service_role;
select pg_temp.t_err('C1 status vechi românesc „in_productie”', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','in_productie','bbbbbbbb-0000-0000-0000-000000000001')$q$);
select pg_temp.t_err('C2 „returned” (în CHECK, dar neexpus de aplicație)', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','returned','bbbbbbbb-0000-0000-0000-000000000001')$q$);
select pg_temp.t_err('C3 status null', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091',null,'bbbbbbbb-0000-0000-0000-000000000001')$q$);
select pg_temp.t_err('C4 status gol', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','','bbbbbbbb-0000-0000-0000-000000000001')$q$);
select pg_temp.t_err('C5 actor null', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','confirmed',null)$q$);
select pg_temp.t_err('C6 workspace null', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d',null,'confirmed','bbbbbbbb-0000-0000-0000-000000000001')$q$);
select pg_temp.t_err('C7 comandă null', $q$select public.set_order_status(null,'aaaaaaaa-0000-0000-0000-000000000091','confirmed','bbbbbbbb-0000-0000-0000-000000000001')$q$);
select pg_temp.t_err('C8 injecție în status', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','new''; drop table orders; --','bbbbbbbb-0000-0000-0000-000000000001')$q$);
reset role;
select pg_temp.t_eq('C9 A3 tot „new”, tabelul orders există', $q$select status from orders where id='0b900000-0000-0000-0000-00000000000d'$q$, 'new');

-- D. privilegii: doar service_role execută; anon/authenticated/PUBLIC nu
select pg_temp.t_eq('D1 service_role are EXECUTE', $q$select has_function_privilege('service_role','public.set_order_status(uuid,uuid,text,uuid)','EXECUTE')::text$q$, 'true');
select pg_temp.t_eq('D2 anon fără EXECUTE', $q$select has_function_privilege('anon','public.set_order_status(uuid,uuid,text,uuid)','EXECUTE')::text$q$, 'false');
select pg_temp.t_eq('D3 authenticated fără EXECUTE', $q$select has_function_privilege('authenticated','public.set_order_status(uuid,uuid,text,uuid)','EXECUTE')::text$q$, 'false');
select pg_temp.t_eq('D4 PUBLIC fără EXECUTE', $q$select count(*)::text from pg_proc p where p.oid='public.set_order_status(uuid,uuid,text,uuid)'::regprocedure and (p.proacl is null or exists (select 1 from aclexplode(p.proacl) a where a.grantee=0))$q$, '0');
set local role anon;
select pg_temp.t_err('D5 anon apel direct', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','confirmed','bbbbbbbb-0000-0000-0000-000000000001')$q$);
select pg_temp.t_err('D6 anon update direct pe orders.status', $q$update public.orders set status='confirmed' where id='0b900000-0000-0000-0000-00000000000d'$q$);
reset role;
set local role authenticated;
select pg_temp.t_err('D7 authenticated apel direct', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','confirmed','bbbbbbbb-0000-0000-0000-000000000001')$q$);
select pg_temp.t_err('D8 authenticated update direct pe orders.status', $q$update public.orders set status='confirmed' where id='0b900000-0000-0000-0000-00000000000d'$q$);
select pg_temp.t_err('D9 authenticated nu poate insera direct în istoric', $q$insert into public.order_status_history(workspace_id,order_id,old_status,new_status,changed_by) values ('aaaaaaaa-0000-0000-0000-000000000091','0b900000-0000-0000-0000-00000000000d','new','confirmed','bbbbbbbb-0000-0000-0000-000000000001')$q$);
reset role;
set local role service_role;
select pg_temp.t_err('D11 service_role nu poate insera direct în istoric (falsificare „cine”)', $q$insert into public.order_status_history(workspace_id,order_id,old_status,new_status,changed_by) values ('aaaaaaaa-0000-0000-0000-000000000091','0b900000-0000-0000-0000-00000000000d','new','confirmed','bbbbbbbb-0000-0000-0000-000000000001')$q$);
select pg_temp.t_err('D12 service_role nu poate modifica istoricul', $q$update public.order_status_history set changed_by=null$q$);
select pg_temp.t_err('D13 service_role nu poate șterge din istoric', $q$delete from public.order_status_history$q$);
reset role;
select pg_temp.t_eq('D14 set_order_status e DEFINER cu search_path fixat fără pg_temp înaintea lui public',
 $q$select (p.prosecdef and exists (select 1 from unnest(p.proconfig) c where c='search_path=public, pg_temp'))::text from pg_proc p where p.oid='public.set_order_status(uuid,uuid,text,uuid)'::regprocedure$q$, 'true');
select pg_temp.t_eq('D15 funcții publice executabile de anon/authenticated (în afară de rls_auto_enable): 0',
 $q$select count(*)::text from pg_proc p where p.pronamespace='public'::regnamespace and p.proname<>'rls_auto_enable' and (has_function_privilege('anon',p.oid,'EXECUTE') or has_function_privilege('authenticated',p.oid,'EXECUTE'))$q$, '0');
select pg_temp.t_eq('D16 service_role execută doar elibereaza_stoc, rezerva_stoc, set_order_status',
 $q$select coalesce(string_agg(p.proname,',' order by p.proname),'-') from pg_proc p where p.pronamespace='public'::regnamespace and p.proname<>'rls_auto_enable' and has_function_privilege('service_role',p.oid,'EXECUTE')$q$, 'elibereaza_stoc,rezerva_stoc,set_order_status');

-- E. setarea locală a actorului: nu scapă, nu se falsifică prin auth.uid(), valori invalide nu sparg triggerul
select pg_temp.t_eq('E1 după apel, app.status_actor e gol', $q$select coalesce(current_setting('app.status_actor', true),'')$q$, '');
set local role service_role;
update public.orders set status='confirmed' where id='0b900000-0000-0000-0000-00000000000d';
reset role;
select pg_temp.t_eq('E2 update direct (fără funcție) → changed_by null, nu actorul vechi', $q$select coalesce(changed_by::text,'null') from order_status_history where order_id='0b900000-0000-0000-0000-00000000000d' and new_status='confirmed'$q$, 'null');
select set_config('request.jwt.claim.sub','bbbbbbbb-0000-0000-0000-000000000001', true), set_config('app.status_actor','bbbbbbbb-0000-0000-0000-000000000002', true);
set local role service_role;
update public.orders set status='shipped' where id='0b900000-0000-0000-0000-00000000000d';
reset role;
select pg_temp.t_eq('E3 auth.uid() (U1) are prioritate față de setarea locală (U2)', $q$select changed_by::text from order_status_history where order_id='0b900000-0000-0000-0000-00000000000d' and new_status='shipped'$q$, 'bbbbbbbb-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','', true), set_config('app.status_actor','not-a-uuid', true);
set local role service_role;
select pg_temp.t_ok('E4 setare invalidă nu sparge schimbarea de status', $q$update public.orders set status='delivered' where id='0b900000-0000-0000-0000-00000000000d'$q$);
reset role;
select pg_temp.t_eq('E5 …iar changed_by rămâne null', $q$select coalesce(changed_by::text,'null') from order_status_history where order_id='0b900000-0000-0000-0000-00000000000d' and new_status='delivered'$q$, 'null');
select set_config('app.status_actor','', true);

-- F. umbrire prin pg_temp + search_path manipulat: autorizarea se face pe tabelele reale
update public.orders set status='shipped' where id='0b900000-0000-0000-0000-00000000000d';  -- A3 era delivered (E4); aduce-o la un status din care anularea e permisă (reparația 11)
set local role service_role;
set local search_path = pg_temp, public;
create temp table user_roles (like public.user_roles including all);
insert into pg_temp.user_roles(user_id,role,workspace_id) values ('bbbbbbbb-0000-0000-0000-000000000002','admin','aaaaaaaa-0000-0000-0000-000000000091');
create temp table orders (like public.orders including all);
create temp table order_status_history (like public.order_status_history including all);
select pg_temp.t_err('F1 rol fals în user_roles temp nu autorizează un actor fără rol real', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','cancelled','bbbbbbbb-0000-0000-0000-000000000002')$q$);
select pg_temp.t_eq('F2 cu tabele temp umbrite, actor valid scrie pe tabelele REALE', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000d','aaaaaaaa-0000-0000-0000-000000000091','cancelled','bbbbbbbb-0000-0000-0000-000000000001')$q$, 'cancelled');
reset role; reset search_path;
select pg_temp.t_eq('F3 tabelele temp umbrite neatinse', $q$select ((select count(*) from pg_temp.orders)+(select count(*) from pg_temp.order_status_history))::text$q$, '0');
select pg_temp.t_eq('F4 istoric real: ultimul rând al lui A3 = changed_by U1', $q$select changed_by::text from public.order_status_history where order_id='0b900000-0000-0000-0000-00000000000d' and new_status='cancelled'$q$, 'bbbbbbbb-0000-0000-0000-000000000001');

-- G. comandă plătită/înghețată: statusul se poate schimba, totalul rămâne înghețat
drop table if exists pg_temp.orders, pg_temp.user_roles, pg_temp.order_status_history;
insert into public.orders(id,workspace_id,order_number,customer_email,total_amount) values ('0b900000-0000-0000-0000-00000000000e','aaaaaaaa-0000-0000-0000-000000000091','A4','e@x.md',10);
update public.orders set payment_status='paid' where id='0b900000-0000-0000-0000-00000000000e';
set local role service_role;
select pg_temp.t_eq('G1 comandă plătită: confirmed trece', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000e','aaaaaaaa-0000-0000-0000-000000000091','confirmed','bbbbbbbb-0000-0000-0000-000000000001')$q$, 'confirmed');
select pg_temp.t_eq('G2 comandă plătită: cancelled trece', $q$select public.set_order_status('0b900000-0000-0000-0000-00000000000e','aaaaaaaa-0000-0000-0000-000000000091','cancelled','bbbbbbbb-0000-0000-0000-000000000001')$q$, 'cancelled');
select pg_temp.t_err('G3 totalul rămâne înghețat', $q$update public.orders set total_amount=1 where id='0b900000-0000-0000-0000-00000000000e'$q$);
reset role;
select pg_temp.t_eq('G4 istoric comandă plătită: 2 rânduri cu U1', $q$select count(*)::text from order_status_history where order_id='0b900000-0000-0000-0000-00000000000e' and changed_by='bbbbbbbb-0000-0000-0000-000000000001'$q$, '2');

do $d$ begin raise exception 'REZULTAT: % teste, % cazute. %', (select count(*) from r), (select count(*) from r where not ok),
  coalesce((select string_agg(t, ' | ' order by n) from (select * from r where not ok order by n limit 20) q), 'toate trec'); end $d$;

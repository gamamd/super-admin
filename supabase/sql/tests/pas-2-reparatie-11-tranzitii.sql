-- Teste reparația 11 (02.12.2026): reguli de tranziție în set_order_status. Rulează după reparația 9 + 11; tranzacție anulată la final.
-- Matricea completă 7 (inclusiv „returned”) × 6 = 42 perechi, cu rezultatul așteptat din regulile documentate în migrare.
begin;
create temp table r (n serial, ok bool, t text);
grant all on r to service_role; grant usage on sequence r_n_seq to service_role;
create function pg_temp.try(p_order uuid, p_to text) returns text language plpgsql as $f$
begin
  return coalesce(public.set_order_status(p_order,'aaaaaaaa-0000-0000-0000-0000000000b1',p_to,'bbbbbbbb-0000-0000-0000-0000000000b1'),'null');
exception when sqlstate 'ST409' then return 'REFUZ';
          when others then return 'ALTA:'||sqlstate;
end $f$;
grant execute on function pg_temp.try(uuid,text) to service_role;

insert into workspaces(id,name,slug) values ('aaaaaaaa-0000-0000-0000-0000000000b1','TEST 11','test-11-rep11');
insert into user_roles(user_id,role,workspace_id) values ('bbbbbbbb-0000-0000-0000-0000000000b1','operator','aaaaaaaa-0000-0000-0000-0000000000b1');

do $m$
declare
  froms text[] := array['new','confirmed','in_production','shipped','delivered','cancelled','returned'];
  tos   text[] := array['new','confirmed','in_production','shipped','delivered','cancelled'];
  allowed jsonb := '{
    "new":["confirmed","cancelled"],
    "confirmed":["in_production","new","cancelled"],
    "in_production":["shipped","confirmed","cancelled"],
    "shipped":["delivered","in_production","cancelled"],
    "delivered":[], "cancelled":[], "returned":[]}';
  f text; t text; oid uuid; res text; exp text; hist_before int; hist_after int;
begin
  foreach f in array froms loop
    foreach t in array tos loop
      oid := gen_random_uuid();
      insert into public.orders(id,workspace_id,order_number,customer_email,total_amount,status)
        values (oid,'aaaaaaaa-0000-0000-0000-0000000000b1','M-'||f||'-'||t,'m@x.md',10,'new');
      if f <> 'new' then update public.orders set status=f where id=oid; end if;
      select count(*) into hist_before from public.order_status_history where order_id=oid;
      set local role service_role;
      res := pg_temp.try(oid, t);
      reset role;
      exp := case when allowed->f ? t then t else 'REFUZ' end;
      select count(*) into hist_after from public.order_status_history where order_id=oid;
      insert into r(ok,t) values (res = exp, 'M '||f||'→'||t||' = '||res||' (așteptat '||exp||')');
      insert into r(ok,t) values (hist_after - hist_before = case when exp='REFUZ' then 0 else 1 end,
        'M-istoric '||f||'→'||t||': '||(hist_after-hist_before)||' rânduri noi');
      insert into r(ok,t) values ((select status from public.orders where id=oid) = case when exp='REFUZ' then f else t end,
        'M-stare '||f||'→'||t||': statusul din orders corect');
    end loop;
  end loop;
end $m$;

-- comandă inexistentă în workspace: null (nu eroare de tranziție); status NULL în coloană = „new”
insert into public.orders(id,workspace_id,order_number,customer_email,total_amount) values ('0b110000-0000-0000-0000-000000000001','aaaaaaaa-0000-0000-0000-0000000000b1','X2','x@x.md',10);
do $x$ declare a text; b text; begin
  set local role service_role;
  a := pg_temp.try(gen_random_uuid(),'confirmed');
  b := pg_temp.try('0b110000-0000-0000-0000-000000000001','confirmed');
  reset role;
  insert into r(ok,t) values (a='null', 'X1 comandă inexistentă → null (a întors '||a||')');
  insert into r(ok,t) values (b='confirmed', 'X2 comandă nouă → confirmed trece (a întors '||b||')');
end $x$;
insert into r(ok,t) values (has_function_privilege('anon','public.set_order_status(uuid,uuid,text,uuid)','EXECUTE') = false and has_function_privilege('authenticated','public.set_order_status(uuid,uuid,text,uuid)','EXECUTE') = false and has_function_privilege('service_role','public.set_order_status(uuid,uuid,text,uuid)','EXECUTE'),
 'X3 EXECUTE: doar service_role');

do $d$ begin raise exception 'REZULTAT: % teste, % cazute. %', (select count(*) from r), (select count(*) from r where not ok),
  coalesce((select string_agg(t, ' | ' order by n) from (select * from r where not ok order by n limit 15) q), 'toate trec'); end $d$;

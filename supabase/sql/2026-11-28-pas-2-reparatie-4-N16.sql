-- Pasul 2 — reparația 4, după trecerea 5 a echipei roșii (N16). 28.11.2026.
-- Se rulează DUPĂ cele trei migrări de reparație anterioare. Atacuri: tests/pas-2-reparatie-4-atacuri.sql.
-- Tranzacție, idempotentă. De rulat în Supabase SQL Editor, după aprobare.
--
-- N16: order_status_history era doar fără UPDATE/DELETE (R4); un INSERT direct (service_role) falsifica jurnalul și
-- „îngheța” o comandă niciodată confirmată (comanda_e_inghetata se uită și la existența istoricului).
-- Acum rândurile se pot adăuga doar de proprietarul funcțiilor (adică din orders_istoric_status, SECURITY DEFINER).

begin;

create or replace function public.istoric_insert_doar_din_functie()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if current_user is distinct from
     (select pg_get_userbyid(p.proowner) from pg_proc p where p.oid = 'public.rezerva_stoc(uuid)'::regprocedure) then
    raise exception 'Istoricul statusurilor se scrie doar la schimbarea reală a statusului comenzii.' using errcode = 'P0001';
  end if;
  return new;
end;
$$;
revoke all on function public.istoric_insert_doar_din_functie() from public, anon, authenticated;
drop trigger if exists istoric_insert_doar_din_functie on public.order_status_history;
create trigger istoric_insert_doar_din_functie
  before insert on public.order_status_history
  for each row execute function public.istoric_insert_doar_din_functie();

commit;

-- Verificare după rulare:
-- select tgname, tgrelid::regclass from pg_trigger where tgname in ('istoric_insert_doar_din_functie','istoric_doar_adaugare') order by 1;

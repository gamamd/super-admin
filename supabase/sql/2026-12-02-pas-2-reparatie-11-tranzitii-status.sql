-- Reparația 11 (02.12.2026): reguli de tranziție între statusurile comenzii, impuse în set_order_status.
-- Aplicația schimbă statusul doar prin această funcție (service_role); regulile sunt deci aplicate în DB, nu doar în UI.
--
-- Reguli (6 statusuri din aplicație):
--   înainte, un pas:        new → confirmed → in_production → shipped → delivered
--   corectare (înapoi, un pas, doar dintre statusurile active): confirmed → new, in_production → confirmed, shipped → in_production
--   anulare:                new / confirmed / in_production / shipped → cancelled
--   terminale (fără ieșire): delivered, cancelled (și „returned”, neexpus în aplicație)
--   același status / salt peste pași / orice altceva → refuzat (SQLSTATE ST409).
-- Notă: cine are service_role poate încă face UPDATE direct pe orders.status (în afara aplicației); regulile NU sunt un trigger.
-- Rollback: reaplică varianta funcției din 2026-12-02-pas-2-reparatie-9-changed-by.sql.

create or replace function public.set_order_status(
  p_order_id     uuid,
  p_workspace_id uuid,
  p_status       text,
  p_actor_id     uuid
)
returns text
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_old text;
  v_new text;
begin
  if p_order_id is null or p_workspace_id is null or p_actor_id is null then
    raise exception 'Parametri lipsă.' using errcode = 'P0001';
  end if;
  if p_status is null or p_status not in ('new','confirmed','in_production','shipped','delivered','cancelled') then
    raise exception 'Status invalid.' using errcode = 'P0001';
  end if;
  -- aceeași regulă ca getAdminContext(): rol (super_admin/admin/operator) în workspace-ul comenzii
  if not exists (
    select 1 from public.user_roles r
     where r.user_id = p_actor_id
       and r.workspace_id = p_workspace_id
       and r.role in ('super_admin','admin','operator')
  ) then
    raise exception 'Fără drepturi pentru acest workspace.' using errcode = '42501';
  end if;

  -- blocare rând: două schimbări simultane se aplică una după alta, fiecare față de statusul real
  select o.status into v_old
    from public.orders o
   where o.id = p_order_id and o.workspace_id = p_workspace_id
   for update;
  if not found then
    return null;   -- comandă inexistentă în workspace
  end if;
  v_old := coalesce(v_old, 'new');

  if not (
       (v_old = 'new'           and p_status in ('confirmed','cancelled'))
    or (v_old = 'confirmed'     and p_status in ('in_production','new','cancelled'))
    or (v_old = 'in_production' and p_status in ('shipped','confirmed','cancelled'))
    or (v_old = 'shipped'       and p_status in ('delivered','in_production','cancelled'))
  ) then
    raise exception 'Tranziție nepermisă: % → %.', v_old, p_status using errcode = 'ST409';
  end if;

  perform set_config('app.status_actor', p_actor_id::text, true);   -- local tranzacției
  update public.orders
     set status = p_status, updated_at = now()
   where id = p_order_id and workspace_id = p_workspace_id
  returning status into v_new;
  perform set_config('app.status_actor', '', true);                 -- nu rămâne actorul în tranzacție

  return v_new;
end;
$$;
revoke all on function public.set_order_status(uuid, uuid, text, uuid) from public, anon, authenticated;
grant execute on function public.set_order_status(uuid, uuid, text, uuid) to service_role;

-- Reparația 9 (02.12.2026): „cine” în istoricul statusurilor (order_status_history.changed_by).
-- Problemă: ruta de admin schimbă statusul cu service_role → auth.uid() = null → changed_by = null.
-- Soluție: set_order_status(...) — funcție DEFINER, apelabilă doar de service_role, care verifică rolul actorului
-- în workspace-ul comenzii, pune actorul într-o setare locală tranzacției și face update-ul; triggerul de istoric
-- folosește auth.uid(), iar dacă lipsește, actorul din setarea locală. Istoricul rămâne scris o singură dată, de trigger.
-- Rulează după reparația 8 (N21). Idempotentă (create or replace). Rollback: la sfârșit.

-- 1) Triggerul de istoric: changed_by = auth.uid() sau, dacă lipsește, actorul transmis de set_order_status.
create or replace function public.orders_istoric_status()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_actor uuid;
begin
  if tg_relid is distinct from 'public.orders'::regclass then
    raise exception 'orders_istoric_status se folosește doar ca trigger pe public.orders.' using errcode = 'P0001';
  end if;
  if new.status is distinct from old.status then
    v_actor := auth.uid();
    if v_actor is null then
      begin
        v_actor := nullif(current_setting('app.status_actor', true), '')::uuid;
      exception when invalid_text_representation then
        v_actor := null;
      end;
    end if;
    insert into public.order_status_history (workspace_id, order_id, old_status, new_status, changed_by)
    values (new.workspace_id, new.id, old.status, new.status, v_actor);
  end if;
  return new;
end;
$$;
revoke all on function public.orders_istoric_status() from public, anon, authenticated;

-- 2) Schimbarea statusului, cu actor verificat. Întoarce statusul nou sau null dacă comanda nu există în workspace.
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

-- Rollback (starea de dinainte):
--   drop function public.set_order_status(uuid, uuid, text, uuid);
--   și orders_istoric_status() înapoi la varianta din N21 (changed_by = auth.uid(), fără app.status_actor).

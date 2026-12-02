-- Reparația 10 (02.12.2026): igienă drepturi pentru rolul anon.
-- Tabelele de mai jos au RLS fără nicio politică pentru anon (deci anon nu putea oricum citi/scrie),
-- iar aplicația le accesează doar cu service_role. Se scot și grant-urile, ca defense in depth.
-- Rămân neatinse: SELECT pe categories/products/workspaces (politici „public read"), INSERT pe orders (checkout).
-- Rollback (în comentariu):
--   grant select, insert on public.<tabel> to anon;   -- pentru fiecare tabel din listă

revoke all on table
  public.billing_plans, public.coupons, public.customizations, public.media, public.pages,
  public.reviews, public.subscriptions, public.users, public.workspace_domains
from anon;

-- anon nu are politici de INSERT pe acestea; INSERT-ul era grant mort.
revoke insert on table public.categories, public.products, public.workspaces from anon;

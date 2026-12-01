-- Harness local pentru testele pasului 2 (Postgres 16, fără Supabase). Creat 01.12.2026 din memorie de lucru, NU copia exactă a producției.
-- Ordinea: acest fișier → pas-1-workspace-domains → fix-rls-orders-user-roles → orders-insert-limite → pas-2-schema-gama → reparații R1-R7, N8-N14, N15, N16, N17, N19 → tests/*.
-- Limite: orders/products/categories/user_roles/workspaces sunt scheleturi; la rularea pas-2-reparatie-atacuri.sql și pas-2-reparatie-2-atacuri.sql: alter table orders disable row level security (scheletul original nu avea RLS).

do $$ begin create role anon nologin; exception when duplicate_object then null; end $$; do $$ begin create role authenticated nologin; exception when duplicate_object then null; end $$; do $$ begin create role service_role nologin bypassrls; exception when duplicate_object then null; end $$;
create schema auth; create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
grant usage on schema public to anon, authenticated, service_role; grant usage on schema auth to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
create table public.workspaces(id uuid primary key default gen_random_uuid(), name text not null, slug text unique not null);
insert into public.workspaces(id,name,slug) values ('94722422-b939-44d0-a580-7420eebbb554','i-PrintSmart','i-printsmart');
create table public.categories(id uuid primary key default gen_random_uuid(), workspace_id uuid not null references workspaces(id), name text, slug text);
create table public.products(id uuid primary key default gen_random_uuid(), workspace_id uuid not null references workspaces(id), name text not null, slug text, price numeric not null default 0, is_active boolean default true, category_id uuid);
create table public.orders(id uuid primary key default gen_random_uuid(), workspace_id uuid not null references workspaces(id), order_number text, customer_email text, total_amount numeric default 0, status text default 'new', payment_status text default 'pending', user_id uuid, created_at timestamptz default now(), updated_at timestamptz default now(), customer_name text, customer_phone text, notes text);
create table public.user_roles(id uuid primary key default gen_random_uuid(), user_id uuid, role text, workspace_id uuid);
alter table orders enable row level security; alter table user_roles enable row level security; alter table products enable row level security; alter table workspaces enable row level security; alter table categories enable row level security;
create policy "Super admin vede tot" on user_roles for select using (true);
create policy "Public read orders" on orders for select using (true);
create policy "Public update orders" on orders for update using (true);
create policy "Public insert orders" on orders for insert with check (true);
create schema storage; create table storage.buckets(id text primary key, name text, public bool, file_size_limit bigint, allowed_mime_types text[]);
create table storage.objects(id uuid primary key default gen_random_uuid(), bucket_id text, name text); alter table storage.objects enable row level security;

alter table orders add column if not exists currency text default 'MDL', add column if not exists delivery_method text, add column if not exists payment_method text, add column if not exists shipping_address jsonb;
create policy "ws public read" on workspaces for select using (true);

-- =========================================================================
-- Bonita Pharm ERP PWA v11 - Supabase Setup SQL (Hardened 3-Role Permissions)
-- آمن 100% للتشغيل على قاعدة بياناتك الحالية (لا يحذف أي بيانات سابقة)
-- Run once in: Supabase Dashboard -> SQL Editor -> New Query -> Run
-- =========================================================================

-- 1. Core synced records table (existing data preserved)
create table if not exists public.bp_records (
  collection text not null,
  record_id  text not null,
  data       jsonb not null,
  updated_at timestamptz not null default now(),
  deleted    boolean not null default false,
  primary key (collection, record_id)
);

create index if not exists idx_bp_records_updated
  on public.bp_records (updated_at);

-- 2. Opening Balances table (أرصدة بداية المدة)
create table if not exists public.opening_balances (
  id          text primary key,
  kind        text not null check (kind in ('main_safe', 'customer', 'rep')),
  ref_name    text not null default '',
  cash_amount numeric(14,2) not null default 0,
  stock       jsonb not null default '{}'::jsonb,
  notes       text not null default '',
  updated_at  timestamptz not null default now()
);

create index if not exists idx_opening_balances_kind
  on public.opening_balances (kind);

-- 3. Sales Returns & Expired/Damaged Goods table (مرتجعات المبيعات والهالك / الإكسباير)
create table if not exists public.sales_returns (
  id            text primary key,
  return_date   date not null default current_date,
  customer      text not null,
  city          text not null default '',
  governorate   text not null default '',
  rep           text not null default '',
  condition     text not null default 'good' check (condition in ('good', 'expired')),
  warehouse     text not null default '',
  discount      numeric(8,4) not null default 0,
  cash_discount numeric(8,4) not null default 0,
  items         jsonb not null default '{}'::jsonb,
  total_amount  numeric(14,2) not null default 0,
  cost_total    numeric(14,2) not null default 0,
  reason        text not null default '',
  batch_no      text not null default '',
  expiry_date   text not null default '',
  notes         text not null default '',
  updated_at    timestamptz not null default now()
);

create index if not exists idx_sales_returns_date on public.sales_returns (return_date desc);
create index if not exists idx_sales_returns_customer on public.sales_returns (customer);

-- 4. User profiles & dynamic real-time permissions (14 toggles + optional rep_gov)
create table if not exists public.user_profiles (
  id           uuid primary key references auth.users(id) on delete cascade,
  email        text unique not null,
  display_name text not null default '',
  rep_name     text not null default '',
  rep_gov      text not null default '',
  role         text not null default 'rep' check (role in ('admin', 'rep', 'warehouse', 'staff')),
  is_active    boolean not null default true,
  is_deleted   boolean not null default false,
  permissions  jsonb not null default '{
    "sales": true,
    "collections": true,
    "own_sales_only": true,
    "edit_discount": false,
    "edit_delete_invoices": false,
    "returns_access": false,
    "inventory_view": false,
    "inventory_edit": false,
    "product_movement": false,
    "rep_reports": false,
    "costs_profits": false,
    "other_reps_regions": false,
    "opening_balances": false,
    "whatsapp_export": true
  }'::jsonb,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

-- Safe column upgrade if user_profiles already existed from v7
alter table public.user_profiles add column if not exists rep_gov text not null default '';
create index if not exists idx_user_profiles_email on public.user_profiles (email);

-- 5. AUTO-TRIGGER: every new user added in Supabase Auth automatically appears in user_profiles!
create or replace function public.bp_handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.user_profiles (id, email, display_name, role, is_active, is_deleted)
  values (new.id, coalesce(new.email, ''), split_part(coalesce(new.email, ''), '@', 1), 'rep', true, false)
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_bp_auth_user_created on auth.users;
create trigger on_bp_auth_user_created
  after insert on auth.users
  for each row execute function public.bp_handle_new_auth_user();

-- Backfill any existing auth.users missing from user_profiles
insert into public.user_profiles (id, email, display_name, role, is_active, is_deleted)
select u.id, u.email, split_part(u.email, '@', 1), 'rep', true, false
from auth.users u
on conflict (id) do nothing;

-- Promote owner account to ADMIN with 100% permissions
insert into public.user_profiles (id, email, display_name, role, is_active, is_deleted, permissions)
select
  u.id, u.email, 'المدير العام', 'admin', true, false,
  '{
    "sales": true,
    "collections": true,
    "own_sales_only": false,
    "edit_discount": true,
    "edit_delete_invoices": true,
    "returns_access": true,
    "inventory_view": true,
    "inventory_edit": true,
    "product_movement": true,
    "rep_reports": true,
    "costs_profits": true,
    "other_reps_regions": true,
    "opening_balances": true,
    "whatsapp_export": true
  }'::jsonb
from auth.users u
where u.email = 'aymn.adly@gmail.com'
on conflict (id) do update
  set role = 'admin',
      is_active = true,
      is_deleted = false,
      permissions = excluded.permissions;

-- 6. Security helper functions (security definer avoids RLS recursion)
create or replace function public.bp_is_active_user()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.user_profiles
    where id = auth.uid()
      and is_active = true
      and is_deleted = false
  );
$$;

create or replace function public.bp_is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.user_profiles
    where id = auth.uid()
      and role = 'admin'
      and is_active = true
      and is_deleted = false
  );
$$;

-- 7. Explicit privileges & hardened RLS policies (prevents self-promotion to admin!)
grant usage on schema public to authenticated;
grant select, insert, update, delete on public.bp_records to authenticated;
grant select, insert, update, delete on public.opening_balances to authenticated;
grant select, insert, update, delete on public.sales_returns to authenticated;
grant select, insert, update, delete on public.user_profiles to authenticated;
grant execute on function public.bp_is_active_user() to authenticated;
grant execute on function public.bp_is_admin() to authenticated;

alter table public.bp_records enable row level security;
alter table public.opening_balances enable row level security;
alter table public.sales_returns enable row level security;
alter table public.user_profiles enable row level security;

drop policy if exists "bp_authenticated_all" on public.bp_records;
drop policy if exists "bp_active_users_access" on public.bp_records;
create policy "bp_active_users_access" on public.bp_records
  for all to authenticated
  using (public.bp_is_active_user())
  with check (public.bp_is_active_user());

drop policy if exists "opening_authenticated_all" on public.opening_balances;
drop policy if exists "opening_read_active" on public.opening_balances;
drop policy if exists "opening_write_admin" on public.opening_balances;
create policy "opening_read_active" on public.opening_balances
  for select to authenticated using (public.bp_is_active_user());
create policy "opening_write_admin" on public.opening_balances
  for all to authenticated using (public.bp_is_admin()) with check (public.bp_is_admin());

drop policy if exists "returns_authenticated_all" on public.sales_returns;
drop policy if exists "returns_active_access" on public.sales_returns;
create policy "returns_active_access" on public.sales_returns
  for all to authenticated
  using (public.bp_is_active_user())
  with check (public.bp_is_active_user());

-- user_profiles: own read; ADMIN-ONLY insert/update/delete (no self-admin escalation!)
drop policy if exists "profiles_read_own_or_admin" on public.user_profiles;
create policy "profiles_read_own_or_admin" on public.user_profiles
  for select to authenticated
  using (id = auth.uid() or public.bp_is_admin());

drop policy if exists "profiles_admin_write" on public.user_profiles;
create policy "profiles_admin_write" on public.user_profiles
  for insert to authenticated
  with check (public.bp_is_admin());

drop policy if exists "profiles_admin_update" on public.user_profiles;
create policy "profiles_admin_update" on public.user_profiles
  for update to authenticated
  using (public.bp_is_admin())
  with check (public.bp_is_admin());

drop policy if exists "profiles_admin_delete" on public.user_profiles;
create policy "profiles_admin_delete" on public.user_profiles
  for delete to authenticated
  using (public.bp_is_admin());

-- 8. Enable Supabase Realtime on user_profiles (instant live sync!)
do $$
begin
  alter publication supabase_realtime add table public.user_profiles;
exception
  when duplicate_object then null;
  when undefined_object then null;
end $$;

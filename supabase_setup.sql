-- =========================================================================
-- Bonita Pharm ERP PWA v8 - Supabase Setup SQL (Single-Owner + Returns)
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

-- 2. Opening Balances table (أرصدة بداية المدة: المخزن الرئيسي + الخزنة + العملاء + المناديب)
create table if not exists public.opening_balances (
  id          text primary key,              -- 'main_safe' | 'customers_all' | 'rep:<name>'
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
  warehouse     text not null default '',    -- empty when condition = 'expired'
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

create index if not exists idx_sales_returns_date
  on public.sales_returns (return_date desc);

create index if not exists idx_sales_returns_customer
  on public.sales_returns (customer);

-- 4. Explicit privileges (required in Supabase 2026+) & simple owner-authenticated RLS
grant usage on schema public to authenticated;
grant select, insert, update, delete on public.bp_records to authenticated;
grant select, insert, update, delete on public.opening_balances to authenticated;
grant select, insert, update, delete on public.sales_returns to authenticated;

alter table public.bp_records enable row level security;
alter table public.opening_balances enable row level security;
alter table public.sales_returns enable row level security;

drop policy if exists "bp_active_users_access" on public.bp_records;
drop policy if exists "bp_authenticated_all" on public.bp_records;
create policy "bp_authenticated_all" on public.bp_records
  for all to authenticated
  using (true)
  with check (true);

drop policy if exists "opening_read_active" on public.opening_balances;
drop policy if exists "opening_write_admin" on public.opening_balances;
drop policy if exists "opening_authenticated_all" on public.opening_balances;
create policy "opening_authenticated_all" on public.opening_balances
  for all to authenticated
  using (true)
  with check (true);

drop policy if exists "returns_authenticated_all" on public.sales_returns;
create policy "returns_authenticated_all" on public.sales_returns
  for all to authenticated
  using (true)
  with check (true);

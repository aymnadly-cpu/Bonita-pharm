-- =========================================================================
-- Bonita Pharm ERP - Supabase Cloud Sync Setup SQL
-- Run this once in Supabase Dashboard -> SQL Editor -> New Query -> Run
-- =========================================================================

create table if not exists bp_records (
  collection text not null,
  record_id  text not null,
  data       jsonb not null,
  updated_at timestamptz not null default now(),
  deleted    boolean not null default false,
  primary key (collection, record_id)
);

create index if not exists idx_bp_records_updated
  on bp_records (updated_at);

-- Enable Row Level Security (only logged-in users can read/write)
alter table bp_records enable row level security;

-- Required in newer Supabase projects (2026+): grant table privileges to authenticated role
grant select, insert, update, delete on public.bp_records to authenticated;

drop policy if exists "bp_authenticated_all" on bp_records;
create policy "bp_authenticated_all" on bp_records
  for all to authenticated
  using (true)
  with check (true);

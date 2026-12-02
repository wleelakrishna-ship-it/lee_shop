-- ============================================================================
-- Lee_sale_monitor: cloud backup schema (Firebase UID as owner)
-- Migration: 0004_lee_sale_monitor_backup
-- ----------------------------------------------------------------------------
-- Shared Supabase project (ozqktruzxyjcozalsbqj) also hosts Lee_shop tables.
-- Every object here is prefixed with lee_sale_ so the two apps never collide.
--
-- Auth model: Firebase Auth is a third-party provider. The Firebase ID token's
-- `sub` claim (a 28-char string, NOT a UUID) is used as the owner key.
-- RLS therefore compares auth.jwt()->>'sub' against the text column owner_uid.
--
-- IMPORTANT: every Firebase user MUST carry the custom claim
--   { "role": "authenticated" }
-- or Supabase maps the request to `anon` and these policies return zero rows.
-- Set it with tools/firebase_claim/set_authenticated_claim.js (firebase-admin).
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Helper: keep the newer row on conflict (last-write-wins by updated_at).
-- ----------------------------------------------------------------------------
create or replace function public.lee_sale_keep_newest()
returns trigger
language plpgsql
as $$
begin
  if new.updated_at <= old.updated_at then
    return null;                -- ignore older / equal backup
  end if;
  new.backed_up_at := now();
  return new;
end;
$$;

-- ----------------------------------------------------------------------------
-- 1. lee_sale_category_rates
-- ----------------------------------------------------------------------------
create table if not exists public.lee_sale_category_rates (
  owner_uid          text not null,
  id                 text not null,
  date               date not null,
  category           text not null,
  rate_per_kg        double precision not null default 0,
  commission_per_kg  double precision not null default 0,
  updated_at         timestamptz not null,
  deleted            boolean not null default false,
  backed_up_at       timestamptz not null default now(),
  primary key (owner_uid, id)
);

alter table public.lee_sale_category_rates enable row level security;
drop policy if exists lee_sale_category_rates_owner on public.lee_sale_category_rates;
create policy lee_sale_category_rates_owner
on public.lee_sale_category_rates
for all to authenticated
using      ((select auth.jwt()->>'sub') = owner_uid)
with check ((select auth.jwt()->>'sub') = owner_uid);

revoke all on public.lee_sale_category_rates from anon;
grant select, insert, update, delete on public.lee_sale_category_rates to authenticated;

drop trigger if exists lee_sale_category_rates_keep_newest on public.lee_sale_category_rates;
create trigger lee_sale_category_rates_keep_newest
before update on public.lee_sale_category_rates
for each row execute function public.lee_sale_keep_newest();

create index if not exists lee_sale_category_rates_owner_updated_idx
  on public.lee_sale_category_rates (owner_uid, updated_at);

-- ----------------------------------------------------------------------------
-- 2. lee_sale_sales
-- ----------------------------------------------------------------------------
create table if not exists public.lee_sale_sales (
  owner_uid          text not null,
  id                 text not null,
  date               date not null,
  buyer_name         text not null,
  category           text not null,
  rate_per_kg        double precision not null,
  kilograms          double precision not null,
  amount             double precision not null,
  created_at         timestamptz not null,
  commission_per_kg  double precision not null default 0,
  updated_at         timestamptz not null,
  deleted            boolean not null default false,
  backed_up_at       timestamptz not null default now(),
  primary key (owner_uid, id)
);

alter table public.lee_sale_sales enable row level security;
drop policy if exists lee_sale_sales_owner on public.lee_sale_sales;
create policy lee_sale_sales_owner
on public.lee_sale_sales
for all to authenticated
using      ((select auth.jwt()->>'sub') = owner_uid)
with check ((select auth.jwt()->>'sub') = owner_uid);

revoke all on public.lee_sale_sales from anon;
grant select, insert, update, delete on public.lee_sale_sales to authenticated;

drop trigger if exists lee_sale_sales_keep_newest on public.lee_sale_sales;
create trigger lee_sale_sales_keep_newest
before update on public.lee_sale_sales
for each row execute function public.lee_sale_keep_newest();

create index if not exists lee_sale_sales_owner_updated_idx
  on public.lee_sale_sales (owner_uid, updated_at);
create index if not exists lee_sale_sales_owner_date_idx
  on public.lee_sale_sales (owner_uid, date) where deleted = false;

-- ----------------------------------------------------------------------------
-- 3. lee_sale_payments
-- ----------------------------------------------------------------------------
create table if not exists public.lee_sale_payments (
  owner_uid    text not null,
  id           text not null,
  date         date not null,
  buyer_name   text not null,
  amount_given double precision not null,
  created_at   timestamptz not null,
  updated_at   timestamptz not null,
  deleted      boolean not null default false,
  backed_up_at timestamptz not null default now(),
  primary key (owner_uid, id)
);

alter table public.lee_sale_payments enable row level security;
drop policy if exists lee_sale_payments_owner on public.lee_sale_payments;
create policy lee_sale_payments_owner
on public.lee_sale_payments
for all to authenticated
using      ((select auth.jwt()->>'sub') = owner_uid)
with check ((select auth.jwt()->>'sub') = owner_uid);

revoke all on public.lee_sale_payments from anon;
grant select, insert, update, delete on public.lee_sale_payments to authenticated;

drop trigger if exists lee_sale_payments_keep_newest on public.lee_sale_payments;
create trigger lee_sale_payments_keep_newest
before update on public.lee_sale_payments
for each row execute function public.lee_sale_keep_newest();

create index if not exists lee_sale_payments_owner_updated_idx
  on public.lee_sale_payments (owner_uid, updated_at);
create index if not exists lee_sale_payments_owner_date_idx
  on public.lee_sale_payments (owner_uid, date) where deleted = false;

-- ----------------------------------------------------------------------------
-- 4. lee_sale_investors
-- ----------------------------------------------------------------------------
create table if not exists public.lee_sale_investors (
  owner_uid    text not null,
  id           text not null,
  name         text not null,
  amount       double precision not null,
  date         date not null,
  note         text,
  created_at   timestamptz not null,
  updated_at   timestamptz not null,
  deleted      boolean not null default false,
  backed_up_at timestamptz not null default now(),
  primary key (owner_uid, id)
);

alter table public.lee_sale_investors enable row level security;
drop policy if exists lee_sale_investors_owner on public.lee_sale_investors;
create policy lee_sale_investors_owner
on public.lee_sale_investors
for all to authenticated
using      ((select auth.jwt()->>'sub') = owner_uid)
with check ((select auth.jwt()->>'sub') = owner_uid);

revoke all on public.lee_sale_investors from anon;
grant select, insert, update, delete on public.lee_sale_investors to authenticated;

drop trigger if exists lee_sale_investors_keep_newest on public.lee_sale_investors;
create trigger lee_sale_investors_keep_newest
before update on public.lee_sale_investors
for each row execute function public.lee_sale_keep_newest();

create index if not exists lee_sale_investors_owner_updated_idx
  on public.lee_sale_investors (owner_uid, updated_at);

-- ----------------------------------------------------------------------------
-- 5. lee_sale_expenses
-- ----------------------------------------------------------------------------
create table if not exists public.lee_sale_expenses (
  owner_uid    text not null,
  id           text not null,
  description  text not null,
  amount       double precision not null,
  date         date not null,
  created_at   timestamptz not null,
  updated_at   timestamptz not null,
  deleted      boolean not null default false,
  backed_up_at timestamptz not null default now(),
  primary key (owner_uid, id)
);

alter table public.lee_sale_expenses enable row level security;
drop policy if exists lee_sale_expenses_owner on public.lee_sale_expenses;
create policy lee_sale_expenses_owner
on public.lee_sale_expenses
for all to authenticated
using      ((select auth.jwt()->>'sub') = owner_uid)
with check ((select auth.jwt()->>'sub') = owner_uid);

revoke all on public.lee_sale_expenses from anon;
grant select, insert, update, delete on public.lee_sale_expenses to authenticated;

drop trigger if exists lee_sale_expenses_keep_newest on public.lee_sale_expenses;
create trigger lee_sale_expenses_keep_newest
before update on public.lee_sale_expenses
for each row execute function public.lee_sale_keep_newest();

create index if not exists lee_sale_expenses_owner_updated_idx
  on public.lee_sale_expenses (owner_uid, updated_at);

-- ----------------------------------------------------------------------------
-- 6. lee_sale_profit_shares
-- ----------------------------------------------------------------------------
create table if not exists public.lee_sale_profit_shares (
  owner_uid      text not null,
  id             text not null,
  investor_name  text not null,
  amount         double precision not null,
  date           date not null,
  note           text,
  created_at     timestamptz not null,
  updated_at     timestamptz not null,
  deleted        boolean not null default false,
  backed_up_at   timestamptz not null default now(),
  primary key (owner_uid, id)
);

alter table public.lee_sale_profit_shares enable row level security;
drop policy if exists lee_sale_profit_shares_owner on public.lee_sale_profit_shares;
create policy lee_sale_profit_shares_owner
on public.lee_sale_profit_shares
for all to authenticated
using      ((select auth.jwt()->>'sub') = owner_uid)
with check ((select auth.jwt()->>'sub') = owner_uid);

revoke all on public.lee_sale_profit_shares from anon;
grant select, insert, update, delete on public.lee_sale_profit_shares to authenticated;

drop trigger if exists lee_sale_profit_shares_keep_newest on public.lee_sale_profit_shares;
create trigger lee_sale_profit_shares_keep_newest
before update on public.lee_sale_profit_shares
for each row execute function public.lee_sale_keep_newest();

create index if not exists lee_sale_profit_shares_owner_updated_idx
  on public.lee_sale_profit_shares (owner_uid, updated_at);

-- ----------------------------------------------------------------------------
-- 7. lee_sale_backups (one row per backup run)
-- ----------------------------------------------------------------------------
create table if not exists public.lee_sale_backups (
  id           uuid primary key default gen_random_uuid(),
  owner_uid    text not null,
  created_at   timestamptz not null default now(),
  app_version  text,
  device_info  text,
  row_counts   jsonb not null default '{}'::jsonb
);

alter table public.lee_sale_backups enable row level security;
drop policy if exists lee_sale_backups_owner on public.lee_sale_backups;
create policy lee_sale_backups_owner
on public.lee_sale_backups
for all to authenticated
using      ((select auth.jwt()->>'sub') = owner_uid)
with check ((select auth.jwt()->>'sub') = owner_uid);

revoke all on public.lee_sale_backups from anon;
grant select, insert, update, delete on public.lee_sale_backups to authenticated;

create index if not exists lee_sale_backups_owner_created_idx
  on public.lee_sale_backups (owner_uid, created_at desc);

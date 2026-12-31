-- ============================================================================
-- Lee_shop — Work Hire (additive only)
-- Generated 2026-12-18 for owner execution in Supabase -> SQL Editor.
--
-- WHAT THIS SCRIPT DOES
--   * Creates ONLY new objects:
--       tables  : public.worker_profiles, public.work_bookings, public.work_payments
--       view    : public.worker_public_profiles (safe public columns only)
--       triggers/functions/indexes/policies for those new objects
--       bucket  : work-hire-photos (+ policies for that new bucket only)
--   * Does NOT alter, drop, truncate, or write to any existing table, policy,
--     trigger, function or bucket. Existing rows (shop orders, profiles,
--     products, lee_sale_*, etc.) are untouched.
--   * Requires ONLY that the existing public.profiles table and
--     public.is_admin() function exist (they already power the current app).
--   * Safe to re-run: every object is IF NOT EXISTS / CREATE OR REPLACE;
--     policies/triggers are dropped only by this script's own new names on
--     its own new tables.
--   * Money is stored as BIGINT paise (matches the existing repo convention).
--   * Workers register as PENDING and must be APPROVED by an admin before
--     they appear in worker_public_profiles / Find Workers.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. worker_profiles (one row per auth user; user_id is UNIQUE)
-- ----------------------------------------------------------------------------
create table if not exists public.worker_profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.profiles(id) on delete cascade,
  full_name text not null
    check (char_length(btrim(full_name)) between 2 and 100),
  mobile_number text not null
    check (mobile_number ~ '^[6-9][0-9]{9}$'),
  primary_skill text not null
    check (primary_skill in (
      'Electrician', 'Plumber', 'Carpenter', 'Painter', 'Mason',
      'Construction Worker', 'Cleaning', 'Gardening',
      'Agricultural Worker', 'Driver', 'Housekeeping', 'Other'
    )),
  -- "Additional skills" is OPTIONAL (nullable / empty array allowed).
  additional_skills text[] default '{}'::text[]
    check (additional_skills is null
           or cardinality(additional_skills) between 0 and 10),
  description text not null
    check (char_length(btrim(description)) between 5 and 1000),
  expected_daily_salary_paise bigint not null
    check (expected_daily_salary_paise > 0
           and expected_daily_salary_paise <= 10000000),
  work_location text not null
    check (char_length(btrim(work_location)) between 2 and 120),
  profile_photo_path text
    check (profile_photo_path is null or char_length(profile_photo_path) <= 500),
  years_experience integer
    check (years_experience is null or years_experience between 0 and 60),
  is_available boolean not null default true,
  verification_status text not null default 'PENDING'
    check (verification_status in ('PENDING', 'APPROVED', 'REJECTED', 'SUSPENDED')),
  status_reason text
    check (status_reason is null or char_length(status_reason) <= 500),
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 2. work_bookings (customer hires a worker; immutable price snapshot)
-- ----------------------------------------------------------------------------
create table if not exists public.work_bookings (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.profiles(id) on delete restrict,
  customer_name text not null,
  worker_profile_id uuid not null references public.worker_profiles(id) on delete restrict,
  worker_user_id uuid not null references public.profiles(id) on delete restrict,
  worker_name text not null,
  worker_primary_skill text not null,
  work_description text not null
    check (char_length(btrim(work_description)) between 5 and 1000),
  work_location text not null
    check (char_length(btrim(work_location)) between 2 and 200),
  work_date date not null,
  number_of_days integer not null
    check (number_of_days between 1 and 30),
  contact_number text not null
    check (contact_number ~ '^[6-9][0-9]{9}$'),
  additional_instructions text
    check (additional_instructions is null
           or char_length(additional_instructions) <= 1000),
  payment_method text not null
    check (payment_method in ('CASH', 'UPI')),
  daily_salary_paise bigint not null
    check (daily_salary_paise > 0),
  estimated_total_paise bigint not null
    check (estimated_total_paise = daily_salary_paise * number_of_days),
  status text not null default 'PENDING'
    check (status in ('PENDING', 'ACCEPTED', 'REJECTED', 'IN_PROGRESS',
                      'COMPLETED', 'CANCELLED')),
  status_reason text
    check (status_reason is null or char_length(status_reason) <= 500),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 3. work_payments (one per booking; status is independent of booking status)
-- ----------------------------------------------------------------------------
create table if not exists public.work_payments (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null unique
    references public.work_bookings(id) on delete restrict,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  worker_user_id uuid not null references public.profiles(id) on delete restrict,
  amount_paise bigint not null check (amount_paise > 0),
  payment_method text not null check (payment_method in ('CASH', 'UPI')),
  status text not null default 'PENDING'
    check (status in ('PENDING', 'RECEIVED')),
  received_at timestamptz,
  received_by uuid references public.profiles(id) on delete set null,
  confirmation_details text
    check (confirmation_details is null or char_length(confirmation_details) <= 500),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 4. Indexes (new tables only)
-- ----------------------------------------------------------------------------
create index if not exists idx_worker_profiles_status
  on public.worker_profiles (verification_status);

create index if not exists idx_worker_profiles_listing
  on public.worker_profiles (primary_skill, work_location)
  where verification_status = 'APPROVED' and is_available = true;

create index if not exists idx_work_bookings_customer
  on public.work_bookings (customer_id, created_at desc);

create index if not exists idx_work_bookings_worker
  on public.work_bookings (worker_user_id, created_at desc);

create index if not exists idx_work_bookings_status
  on public.work_bookings (status);

-- Prevent duplicate active booking for the same customer + worker + work date.
create unique index if not exists idx_work_bookings_active_unique
  on public.work_bookings (customer_id, worker_profile_id, work_date)
  where status in ('PENDING', 'ACCEPTED', 'IN_PROGRESS');

create index if not exists idx_work_payments_customer
  on public.work_payments (customer_id);

create index if not exists idx_work_payments_worker
  on public.work_payments (worker_user_id);

-- ----------------------------------------------------------------------------
-- 5. Trigger functions (all new, prefixed work_hire_)
-- ----------------------------------------------------------------------------

-- 5a. worker_profiles: on INSERT force PENDING and caller ownership.
create or replace function public.work_hire_worker_profiles_guard_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;

  new.user_id := auth.uid();
  new.verification_status := 'PENDING';
  new.status_reason := null;
  new.reviewed_at := null;
  new.reviewed_by := null;
  new.created_at := now();
  new.updated_at := now();

  if new.profile_photo_path is not null
     and split_part(new.profile_photo_path, '/', 1) <> new.user_id::text then
    raise exception 'Invalid profile photo path.' using errcode = '22023';
  end if;

  return new;
end;
$$;

-- 5b. worker_profiles: on UPDATE
--   * non-admin: cannot edit SUSPENDED, cannot touch user_id/created_at or
--     review columns; editing content of APPROVED/REJECTED resets to PENDING.
--   * admin: may change verification_status / status_reason; review metadata
--     is stamped automatically.
create or replace function public.work_hire_worker_profiles_guard_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_content_changed boolean;
begin
  if auth.uid() is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;

  if new.user_id is distinct from old.user_id
     or new.created_at is distinct from old.created_at then
    raise exception 'Profile identity fields cannot be changed.' using errcode = '42501';
  end if;

  if public.is_admin() then
    new.updated_at := now();
    if new.verification_status is distinct from old.verification_status then
      new.reviewed_at := now();
      new.reviewed_by := auth.uid();
      if new.verification_status = 'APPROVED' then
        new.status_reason := null;
      end if;
    end if;
    return new;
  end if;

  -- Non-admin (the worker editing their own profile).
  if old.verification_status = 'SUSPENDED' then
    raise exception 'This worker profile is suspended and cannot be edited.'
      using errcode = '42501';
  end if;

  if new.profile_photo_path is not null
     and split_part(new.profile_photo_path, '/', 1) <> old.user_id::text then
    raise exception 'Invalid profile photo path.' using errcode = '22023';
  end if;

  v_content_changed :=
    new.full_name is distinct from old.full_name
    or new.mobile_number is distinct from old.mobile_number
    or new.primary_skill is distinct from old.primary_skill
    or new.additional_skills is distinct from old.additional_skills
    or new.description is distinct from old.description
    or new.expected_daily_salary_paise is distinct from old.expected_daily_salary_paise
    or new.work_location is distinct from old.work_location
    or new.profile_photo_path is distinct from old.profile_photo_path
    or new.years_experience is distinct from old.years_experience;

  if old.verification_status in ('APPROVED', 'REJECTED') and v_content_changed then
    -- Any listing-detail edit needs re-verification by an admin.
    new.verification_status := 'PENDING';
    new.status_reason := null;
    new.reviewed_at := null;
    new.reviewed_by := null;
  else
    if new.verification_status is distinct from old.verification_status
       or new.status_reason is distinct from old.status_reason
       or new.reviewed_at is distinct from old.reviewed_at
       or new.reviewed_by is distinct from old.reviewed_by then
      raise exception 'Only an administrator can change verification status.'
        using errcode = '42501';
    end if;
  end if;

  new.updated_at := now();
  return new;
end;
$$;

-- 5c. work_bookings: on INSERT the server owns identity, snapshots, price and
-- initial status; the client cannot spoof them.
create or replace function public.work_hire_bookings_before_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_worker public.worker_profiles%rowtype;
  v_customer_name text;
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;

  select * into v_worker
  from public.worker_profiles
  where id = new.worker_profile_id;

  if not found then
    raise exception 'Worker profile not found.' using errcode = 'P0002';
  end if;

  if v_worker.verification_status <> 'APPROVED' or not v_worker.is_available then
    raise exception 'This worker is not currently available for booking.'
      using errcode = '55000';
  end if;

  if v_worker.user_id = v_uid then
    raise exception 'You cannot hire yourself.' using errcode = '42501';
  end if;

  if new.work_date is null or new.work_date < current_date then
    raise exception 'Work date cannot be in the past.' using errcode = '22023';
  end if;

  select full_name into v_customer_name
  from public.profiles
  where id = v_uid;

  new.customer_id := v_uid;
  new.customer_name := coalesce(nullif(btrim(v_customer_name), ''), 'Customer');
  new.worker_user_id := v_worker.user_id;
  new.worker_name := v_worker.full_name;
  new.worker_primary_skill := v_worker.primary_skill;
  new.daily_salary_paise := v_worker.expected_daily_salary_paise;
  new.estimated_total_paise := v_worker.expected_daily_salary_paise * new.number_of_days;
  new.status := 'PENDING';
  new.status_reason := null;
  new.created_at := now();
  new.updated_at := now();
  return new;
end;
$$;

-- 5d. work_bookings: on UPDATE only legal status transitions by the right
-- participant are allowed; every detail/snapshot column is immutable.
create or replace function public.work_hire_bookings_guard_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;

  if new.customer_id is distinct from old.customer_id
     or new.customer_name is distinct from old.customer_name
     or new.worker_profile_id is distinct from old.worker_profile_id
     or new.worker_user_id is distinct from old.worker_user_id
     or new.worker_name is distinct from old.worker_name
     or new.worker_primary_skill is distinct from old.worker_primary_skill
     or new.work_description is distinct from old.work_description
     or new.work_location is distinct from old.work_location
     or new.work_date is distinct from old.work_date
     or new.number_of_days is distinct from old.number_of_days
     or new.contact_number is distinct from old.contact_number
     or new.additional_instructions is distinct from old.additional_instructions
     or new.payment_method is distinct from old.payment_method
     or new.daily_salary_paise is distinct from old.daily_salary_paise
     or new.estimated_total_paise is distinct from old.estimated_total_paise
     or new.created_at is distinct from old.created_at then
    raise exception 'Booking details cannot be changed after submission.'
      using errcode = '55000';
  end if;

  if new.status is not distinct from old.status
     and new.status_reason is distinct from old.status_reason then
    raise exception 'Status reason can only change with a status transition.'
      using errcode = '55000';
  end if;

  if new.status is distinct from old.status then
    if v_uid = old.customer_id then
      if not (old.status = 'PENDING' and new.status = 'CANCELLED') then
        raise exception 'Customer can only cancel a pending booking.'
          using errcode = '55000';
      end if;
    elsif v_uid = old.worker_user_id then
      if not (
        (old.status = 'PENDING' and new.status in ('ACCEPTED', 'REJECTED'))
        or (old.status = 'ACCEPTED' and new.status = 'IN_PROGRESS')
        or (old.status = 'IN_PROGRESS' and new.status = 'COMPLETED')
      ) then
        raise exception 'Invalid booking status transition.'
          using errcode = '55000';
      end if;
    else
      raise exception 'You are not allowed to update this booking.'
        using errcode = '42501';
    end if;
  end if;

  new.updated_at := now();
  return new;
end;
$$;

-- 5e. work_payments: created automatically when a booking is inserted.
create or replace function public.work_hire_bookings_after_insert_payment()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.work_payments (
    booking_id, customer_id, worker_user_id, amount_paise, payment_method
  )
  values (
    new.id, new.customer_id, new.worker_user_id,
    new.estimated_total_paise, new.payment_method
  );
  return new;
end;
$$;

-- 5f. work_payments: immutable facts; only the assigned worker (or an admin)
-- can move PENDING -> RECEIVED and stamps received_by/received_at.
create or replace function public.work_hire_payments_guard_update()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;

  if new.booking_id is distinct from old.booking_id
     or new.customer_id is distinct from old.customer_id
     or new.worker_user_id is distinct from old.worker_user_id
     or new.amount_paise is distinct from old.amount_paise
     or new.payment_method is distinct from old.payment_method
     or new.created_at is distinct from old.created_at then
    raise exception 'Payment facts cannot be changed.' using errcode = '55000';
  end if;

  if public.is_admin() then
    if new.status = 'RECEIVED' and old.status <> 'RECEIVED' then
      new.received_at := now();
      new.received_by := v_uid;
    end if;
    new.updated_at := now();
    return new;
  end if;

  if v_uid <> old.worker_user_id then
    raise exception 'Only the assigned worker or an admin can update payment status.'
      using errcode = '42501';
  end if;

  if old.status = 'RECEIVED' then
    raise exception 'Payment is already marked as received.' using errcode = '55000';
  end if;

  if new.status = 'RECEIVED' and old.status = 'PENDING' then
    new.received_at := now();
    new.received_by := v_uid;
    new.updated_at := now();
    return new;
  end if;

  raise exception 'Payment can only move from PENDING to RECEIVED.'
    using errcode = '55000';
end;
$$;

-- Trigger functions are never meant to be called directly.
revoke all on function public.work_hire_worker_profiles_guard_insert() from public, anon, authenticated;
revoke all on function public.work_hire_worker_profiles_guard_update() from public, anon, authenticated;
revoke all on function public.work_hire_bookings_before_insert() from public, anon, authenticated;
revoke all on function public.work_hire_bookings_guard_update() from public, anon, authenticated;
revoke all on function public.work_hire_bookings_after_insert_payment() from public, anon, authenticated;
revoke all on function public.work_hire_payments_guard_update() from public, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 6. Triggers (new tables only)
-- ----------------------------------------------------------------------------
drop trigger if exists trg_work_hire_worker_profiles_insert on public.worker_profiles;
create trigger trg_work_hire_worker_profiles_insert
  before insert on public.worker_profiles
  for each row execute function public.work_hire_worker_profiles_guard_insert();

drop trigger if exists trg_work_hire_worker_profiles_update on public.worker_profiles;
create trigger trg_work_hire_worker_profiles_update
  before update on public.worker_profiles
  for each row execute function public.work_hire_worker_profiles_guard_update();

drop trigger if exists trg_work_hire_bookings_insert on public.work_bookings;
create trigger trg_work_hire_bookings_insert
  before insert on public.work_bookings
  for each row execute function public.work_hire_bookings_before_insert();

drop trigger if exists trg_work_hire_bookings_update on public.work_bookings;
create trigger trg_work_hire_bookings_update
  before update on public.work_bookings
  for each row execute function public.work_hire_bookings_guard_update();

drop trigger if exists trg_work_hire_bookings_after_insert on public.work_bookings;
create trigger trg_work_hire_bookings_after_insert
  after insert on public.work_bookings
  for each row execute function public.work_hire_bookings_after_insert_payment();

drop trigger if exists trg_work_hire_payments_update on public.work_payments;
create trigger trg_work_hire_payments_update
  before update on public.work_payments
  for each row execute function public.work_hire_payments_guard_update();

-- ----------------------------------------------------------------------------
-- 7. Row Level Security (enabled on the 3 new tables only)
-- ----------------------------------------------------------------------------
alter table public.worker_profiles enable row level security;
alter table public.work_bookings enable row level security;
alter table public.work_payments enable row level security;

-- 7a. worker_profiles: own row + admin can read everything. No public select
--     on this table (mobile_number stays private; use the view below).
drop policy if exists "work_hire_worker_profiles_select_own" on public.worker_profiles;
create policy "work_hire_worker_profiles_select_own"
  on public.worker_profiles
  for select
  to authenticated
  using (user_id = auth.uid());

drop policy if exists "work_hire_worker_profiles_admin_all" on public.worker_profiles;
create policy "work_hire_worker_profiles_admin_all"
  on public.worker_profiles
  for all
  to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "work_hire_worker_profiles_insert_own" on public.worker_profiles;
create policy "work_hire_worker_profiles_insert_own"
  on public.worker_profiles
  for insert
  to authenticated
  with check (
    user_id = auth.uid()
    and verification_status = 'PENDING'
    and status_reason is null
    and reviewed_at is null
    and reviewed_by is null
  );

drop policy if exists "work_hire_worker_profiles_update_own" on public.worker_profiles;
create policy "work_hire_worker_profiles_update_own"
  on public.worker_profiles
  for update
  to authenticated
  using (user_id = auth.uid()
         and verification_status in ('PENDING', 'APPROVED', 'REJECTED'))
  with check (user_id = auth.uid()
              and verification_status in ('PENDING', 'APPROVED', 'REJECTED'));

-- 7b. work_bookings: participants and admin read; customer inserts own;
--     participants update (transitions enforced by the trigger above).
drop policy if exists "work_hire_bookings_select_participants" on public.work_bookings;
create policy "work_hire_bookings_select_participants"
  on public.work_bookings
  for select
  to authenticated
  using (
    customer_id = auth.uid()
    or worker_user_id = auth.uid()
    or public.is_admin()
  );

drop policy if exists "work_hire_bookings_insert_customer" on public.work_bookings;
create policy "work_hire_bookings_insert_customer"
  on public.work_bookings
  for insert
  to authenticated
  with check (customer_id = auth.uid() and worker_user_id <> auth.uid());

drop policy if exists "work_hire_bookings_update_customer" on public.work_bookings;
create policy "work_hire_bookings_update_customer"
  on public.work_bookings
  for update
  to authenticated
  using (customer_id = auth.uid())
  with check (customer_id = auth.uid());

drop policy if exists "work_hire_bookings_update_worker" on public.work_bookings;
create policy "work_hire_bookings_update_worker"
  on public.work_bookings
  for update
  to authenticated
  using (worker_user_id = auth.uid())
  with check (worker_user_id = auth.uid());

-- 7c. work_payments: booking participants and admin read; only the assigned
--     worker or admin may update (no client insert/delete).
drop policy if exists "work_hire_payments_select_participants" on public.work_payments;
create policy "work_hire_payments_select_participants"
  on public.work_payments
  for select
  to authenticated
  using (
    customer_id = auth.uid()
    or worker_user_id = auth.uid()
    or public.is_admin()
  );

drop policy if exists "work_hire_payments_update_participant" on public.work_payments;
create policy "work_hire_payments_update_participant"
  on public.work_payments
  for update
  to authenticated
  using (worker_user_id = auth.uid() or public.is_admin())
  with check (worker_user_id = auth.uid() or public.is_admin());

-- ----------------------------------------------------------------------------
-- 8. Safe public listing view (public columns only, approved + available only)
--    mobile_number, review metadata and customer data are NOT exposed here.
-- ----------------------------------------------------------------------------
create or replace view public.worker_public_profiles as
select
  wp.id,
  wp.full_name,
  wp.primary_skill,
  wp.additional_skills,
  wp.description,
  wp.expected_daily_salary_paise,
  wp.work_location,
  wp.profile_photo_path,
  wp.years_experience,
  wp.is_available,
  wp.verification_status,
  wp.created_at,
  wp.updated_at
from public.worker_profiles wp
where wp.verification_status = 'APPROVED'
  and wp.is_available = true;

-- ----------------------------------------------------------------------------
-- 9. Explicit table privileges (no DELETE for API roles; no anon access).
-- ----------------------------------------------------------------------------
revoke all on table public.worker_profiles from public, anon, authenticated;
revoke all on table public.work_bookings from public, anon, authenticated;
revoke all on table public.work_payments from public, anon, authenticated;
revoke all on table public.worker_public_profiles from public, anon, authenticated;

grant select, insert, update on table public.worker_profiles to authenticated;
grant select, insert, update on table public.work_bookings to authenticated;
grant select, update on table public.work_payments to authenticated;
grant select on table public.worker_public_profiles to authenticated;

-- ----------------------------------------------------------------------------
-- 10. Storage for profile photos: NEW bucket + its own new policies only.
--     Path convention: <auth.uid()>/<file>. (No identity documents.)
-- ----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'work-hire-photos',
  'work-hire-photos',
  true,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do nothing;

drop policy if exists "work_hire_photos_public_read" on storage.objects;
create policy "work_hire_photos_public_read"
  on storage.objects
  for select
  using (bucket_id = 'work-hire-photos');

drop policy if exists "work_hire_photos_owner_insert" on storage.objects;
create policy "work_hire_photos_owner_insert"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'work-hire-photos'
    and auth.uid() is not null
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "work_hire_photos_owner_update" on storage.objects;
create policy "work_hire_photos_owner_update"
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'work-hire-photos'
    and auth.uid() is not null
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "work_hire_photos_owner_delete" on storage.objects;
create policy "work_hire_photos_owner_delete"
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'work-hire-photos'
    and auth.uid() is not null
    and (storage.foldername(name))[1] = auth.uid()::text
  );

commit;

-- ============================================================================
-- READ-ONLY POST-CHECK (optional): lists only Work Hire objects.
-- ============================================================================
-- select table_name from information_schema.tables
--  where table_schema = 'public'
--    and table_name in ('worker_profiles', 'work_bookings', 'work_payments',
--                       'worker_public_profiles');
-- select tablename, policyname, cmd from pg_policies
--  where schemaname = 'public'
--    and tablename in ('worker_profiles', 'work_bookings', 'work_payments');
-- select trigger_name, event_object_table from information_schema.triggers
--  where trigger_schema = 'public'
--    and event_object_table in ('worker_profiles', 'work_bookings', 'work_payments');
-- select id, name, public from storage.buckets where id = 'work-hire-photos';

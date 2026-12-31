-- ============================================================================
-- Lee_shop — Work Hire Phase 2 (additive only)
-- Services, availability slots and admin-managed service categories.
--
-- Run this AFTER supabase/manual/work_hire_setup.sql in Supabase -> SQL Editor.
-- It does NOT alter, drop or rewrite any existing table, row, policy, trigger,
-- function or bucket from Phase 1 or the shop app.
--
-- WHAT THIS SCRIPT ADDS
--   * public.work_categories            (admin-managed catalogue + 10 seed rows)
--   * public.worker_services            (fixed-price services per worker)
--   * public.worker_slots               (future bookable availability slots)
--   * public.worker_public_services     (safe public view: active only)
--   * public.worker_public_slots        (safe public view: future, unreserved)
--   * trigger functions, RLS policies, indexes and explicit grants for the
--     new objects only.
--
-- Guard summary
--   * Workers can only manage services/slots for their own worker profile and
--     cannot manage them while SUSPENDED (admins may).
--   * Slot schedule fields are immutable after creation (add a new slot
--     instead); a slot can only be deactivated while it is future and
--     UNRESERVED. RESERVED slots cannot be deactivated or edited.
--   * Overlapping active slots for the same worker are rejected under a
--     per-worker transaction advisory lock.
--   * Service/slot/category rows are never hard-deleted through the API.
--   * Categories can only be written by an admin (public.is_admin()).
--
-- Safe to re-run: every object is IF NOT EXISTS / CREATE OR REPLACE; policies
-- and triggers use this script's own names on its own new tables.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. work_categories (Work Hire service catalogue, admin-managed)
-- ----------------------------------------------------------------------------
create table if not exists public.work_categories (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique
    check (slug = lower(slug)
           and slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'
           and char_length(slug) between 2 and 60),
  display_name text not null
    check (char_length(btrim(display_name)) between 2 and 80),
  description text
    check (description is null or char_length(description) <= 500),
  active boolean not null default true,
  ordering integer not null default 100
    check (ordering between 0 and 10000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Illustrative Chennai launch catalogue (final launch list still needs D2).
-- Existing slugs are never overwritten on re-run.
insert into public.work_categories (slug, display_name, description, ordering)
values
  ('electrician', 'Electrician',
   'Wiring, switches, fans and electrical repairs.', 10),
  ('plumber', 'Plumber',
   'Tap, pipe, bathroom and water line repairs.', 20),
  ('carpenter', 'Carpenter',
   'Furniture, doors, cupboards and woodwork.', 30),
  ('painter', 'Painter',
   'Interior and exterior painting and touch-ups.', 40),
  ('ac-technician', 'AC Technician',
   'AC service, installation and cooling repairs.', 50),
  ('house-cleaning', 'House Cleaning',
   'Home deep cleaning and regular cleaning.', 60),
  ('driver', 'Driver',
   'Local driving and errand support.', 70),
  ('construction-worker', 'Construction Worker',
   'Masonry and construction site support.', 80),
  ('mechanic', 'Mechanic',
   'Two-wheeler and minor vehicle repairs.', 90),
  ('gardener', 'Gardener',
   'Garden maintenance and plant care.', 100)
on conflict (slug) do nothing;

-- ----------------------------------------------------------------------------
-- 2. worker_services (fixed-price services owned by a worker profile)
-- ----------------------------------------------------------------------------
create table if not exists public.worker_services (
  id uuid primary key default gen_random_uuid(),
  worker_id uuid not null
    references public.worker_profiles(id) on delete restrict,
  category_id uuid
    references public.work_categories(id) on delete restrict,
  title text not null
    check (char_length(btrim(title)) between 3 and 100),
  scope_description text not null
    check (char_length(btrim(scope_description)) between 10 and 1000),
  price_paise bigint not null
    check (price_paise > 0 and price_paise <= 100000000),
  currency text not null default 'INR'
    check (currency = 'INR'),
  duration_minutes integer not null
    check (duration_minutes between 15 and 1440),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ----------------------------------------------------------------------------
-- 3. worker_slots (future bookable availability for a worker profile)
-- ----------------------------------------------------------------------------
create table if not exists public.worker_slots (
  id uuid primary key default gen_random_uuid(),
  worker_id uuid not null
    references public.worker_profiles(id) on delete restrict,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  active boolean not null default true,
  reservation_state text not null default 'UNRESERVED'
    check (reservation_state in ('UNRESERVED', 'RESERVED')),
  version integer not null default 1 check (version > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at > starts_at),
  check (ends_at - starts_at >= interval '15 minutes'
         and ends_at - starts_at <= interval '12 hours'),
  unique (worker_id, starts_at, ends_at)
);

-- ----------------------------------------------------------------------------
-- 4. Indexes (new tables only)
-- ----------------------------------------------------------------------------
create index if not exists idx_work_categories_active_order
  on public.work_categories (active, ordering);

create index if not exists idx_worker_services_worker_active
  on public.worker_services (worker_id, active);

create index if not exists idx_worker_services_category_active
  on public.worker_services (category_id, active);

create index if not exists idx_worker_slots_worker_start
  on public.worker_slots (worker_id, starts_at)
  where active = true;

-- ----------------------------------------------------------------------------
-- 5. Trigger functions (new, prefixed work_hire_)
-- ----------------------------------------------------------------------------

-- 5a. work_categories: admin-only writes; trim/normalise values and stamps.
create or replace function public.work_hire_work_categories_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- RLS enforces admin-only writes for API callers; direct SQL editor runs
  -- (auth.uid() is null) are allowed so this script can seed the catalogue.
  if auth.uid() is not null and not public.is_admin() then
    raise exception 'Only an administrator can manage work categories.'
      using errcode = '42501';
  end if;

  new.slug := lower(btrim(new.slug));
  new.display_name := btrim(new.display_name);
  new.description := nullif(btrim(coalesce(new.description, '')), '');

  if tg_op = 'INSERT' then
    new.created_at := now();
  elsif new.created_at is distinct from old.created_at then
    raise exception 'Category creation time cannot be changed.'
      using errcode = '55000';
  end if;

  new.updated_at := now();
  return new;
end;
$$;

-- 5b. worker_services: ownership, suspension guard, category guard and
--     immutable identity/creation fields; updates affect future quotes only.
create or replace function public.work_hire_worker_services_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_is_admin boolean := public.is_admin();
  v_worker public.worker_profiles%rowtype;
  v_category_active boolean;
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;

  if tg_op = 'INSERT' then
    select * into v_worker
    from public.worker_profiles
    where id = new.worker_id;
    if not found then
      raise exception 'Worker profile not found.' using errcode = 'P0002';
    end if;

    if not v_is_admin then
      if v_worker.user_id is distinct from v_uid then
        raise exception 'You can only manage your own services.'
          using errcode = '42501';
      end if;
      if v_worker.verification_status = 'SUSPENDED' then
        raise exception 'This worker profile is suspended and services cannot be changed.'
          using errcode = '42501';
      end if;
    end if;

    if new.category_id is not null then
      select active into v_category_active
      from public.work_categories
      where id = new.category_id;
      if not found or not v_category_active then
        raise exception 'Choose an active service category.'
          using errcode = '55000';
      end if;
    end if;

    new.currency := 'INR';
    new.active := coalesce(new.active, true);
    new.created_at := now();
    new.updated_at := now();
    return new;
  end if;

  -- UPDATE: identity and creation fields stay immutable for everyone.
  if new.id is distinct from old.id
     or new.worker_id is distinct from old.worker_id
     or new.currency is distinct from old.currency
     or new.created_at is distinct from old.created_at then
    raise exception 'Service identity fields cannot be changed.'
      using errcode = '55000';
  end if;

  if not v_is_admin then
    select * into v_worker
    from public.worker_profiles
    where id = old.worker_id;
    if not found or v_worker.user_id is distinct from v_uid then
      raise exception 'You can only manage your own services.'
        using errcode = '42501';
    end if;
    if v_worker.verification_status = 'SUSPENDED' then
      raise exception 'This worker profile is suspended and services cannot be changed.'
        using errcode = '42501';
    end if;
  end if;

  -- Existing inactive categories may stay attached, but a changed category
  -- must be an existing active category.
  if new.category_id is distinct from old.category_id
     and new.category_id is not null then
    select active into v_category_active
    from public.work_categories
    where id = new.category_id;
    if not found or not v_category_active then
      raise exception 'Choose an active service category.'
        using errcode = '55000';
    end if;
  end if;

  new.updated_at := now();
  return new;
end;
$$;

-- 5c. worker_slots: ownership, scheduling guards, immutable schedule fields,
--     only future UNRESERVED slots can be deactivated; reservation state is
--     server/booking-engine owned.
create or replace function public.work_hire_worker_slots_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_is_admin boolean := public.is_admin();
  v_worker public.worker_profiles%rowtype;
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;

  if tg_op = 'INSERT' then
    select * into v_worker
    from public.worker_profiles
    where id = new.worker_id;
    if not found then
      raise exception 'Worker profile not found.' using errcode = 'P0002';
    end if;

    if not v_is_admin then
      if v_worker.user_id is distinct from v_uid then
        raise exception 'You can only manage your own availability.'
          using errcode = '42501';
      end if;
      if v_worker.verification_status = 'SUSPENDED' then
        raise exception 'This worker profile is suspended and availability cannot be changed.'
          using errcode = '42501';
      end if;
    end if;

    if new.starts_at <= now() then
      raise exception 'Choose a future start time for this slot.'
        using errcode = '55000';
    end if;
    if new.ends_at <= new.starts_at then
      raise exception 'Slot end time must be after the start time.'
        using errcode = '55000';
    end if;
    if new.ends_at - new.starts_at < interval '15 minutes'
       or new.ends_at - new.starts_at > interval '12 hours' then
      raise exception 'Slots must be between 15 minutes and 12 hours long.'
        using errcode = '55000';
    end if;

    -- Serialize slot creation per worker so overlapping inserts cannot race.
    perform pg_advisory_xact_lock(
      hashtextextended('work_hire_slots:' || new.worker_id::text, 0)
    );
    if exists (
      select 1
      from public.worker_slots s
      where s.worker_id = new.worker_id
        and s.active = true
        and s.starts_at < new.ends_at
        and s.ends_at > new.starts_at
    ) then
      raise exception 'This slot overlaps another active slot.'
        using errcode = '55000';
    end if;

    new.active := true;
    new.reservation_state := 'UNRESERVED';
    new.version := 1;
    new.created_at := now();
    new.updated_at := now();
    return new;
  end if;

  -- UPDATE: schedule identity fields are immutable; add a new slot instead.
  if new.id is distinct from old.id
     or new.worker_id is distinct from old.worker_id
     or new.starts_at is distinct from old.starts_at
     or new.ends_at is distinct from old.ends_at
     or new.created_at is distinct from old.created_at then
    raise exception 'Slot schedule fields cannot be changed. Add a new slot instead.'
      using errcode = '55000';
  end if;

  if not v_is_admin then
    select * into v_worker
    from public.worker_profiles
    where id = old.worker_id;
    if not found or v_worker.user_id is distinct from v_uid then
      raise exception 'You can only manage your own availability.'
        using errcode = '42501';
    end if;
    if v_worker.verification_status = 'SUSPENDED' then
      raise exception 'This worker profile is suspended and availability cannot be changed.'
        using errcode = '42501';
    end if;

    if new.reservation_state is distinct from old.reservation_state then
      raise exception 'Slot reservation state is managed by the booking system.'
        using errcode = '42501';
    end if;

    if new.active is distinct from old.active then
      if not (old.active = true and new.active = false) then
        raise exception 'Only deactivating an available slot is supported. Add a new slot instead.'
          using errcode = '55000';
      end if;
      if old.starts_at <= now() then
        raise exception 'Only future slots can be deactivated.'
          using errcode = '55000';
      end if;
      if old.reservation_state <> 'UNRESERVED' then
        raise exception 'This slot is reserved and cannot be deactivated.'
          using errcode = '55000';
      end if;
    end if;
  end if;

  new.version := old.version + 1;
  new.updated_at := now();
  return new;
end;
$$;

-- Trigger functions are never called directly.
revoke all on function public.work_hire_work_categories_guard()
  from public, anon, authenticated;
revoke all on function public.work_hire_worker_services_guard()
  from public, anon, authenticated;
revoke all on function public.work_hire_worker_slots_guard()
  from public, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 6. Triggers (new tables only)
-- ----------------------------------------------------------------------------
drop trigger if exists trg_work_hire_work_categories_guard on public.work_categories;
create trigger trg_work_hire_work_categories_guard
  before insert or update on public.work_categories
  for each row execute function public.work_hire_work_categories_guard();

drop trigger if exists trg_work_hire_worker_services_guard on public.worker_services;
create trigger trg_work_hire_worker_services_guard
  before insert or update on public.worker_services
  for each row execute function public.work_hire_worker_services_guard();

drop trigger if exists trg_work_hire_worker_slots_guard on public.worker_slots;
create trigger trg_work_hire_worker_slots_guard
  before insert or update on public.worker_slots
  for each row execute function public.work_hire_worker_slots_guard();

-- ----------------------------------------------------------------------------
-- 7. Row Level Security (enabled on the 3 new tables only)
-- ----------------------------------------------------------------------------
alter table public.work_categories enable row level security;
alter table public.worker_services enable row level security;
alter table public.worker_slots enable row level security;

-- 7a. work_categories: authenticated users read active categories; admins
--     read all and manage (no DELETE grant; deactivate instead).
drop policy if exists "work_hire_work_categories_select_active" on public.work_categories;
create policy "work_hire_work_categories_select_active"
  on public.work_categories
  for select
  to authenticated
  using (active = true);

drop policy if exists "work_hire_work_categories_admin_all" on public.work_categories;
create policy "work_hire_work_categories_admin_all"
  on public.work_categories
  for all
  to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- 7b. worker_services: own worker or admin only (public reads go through the
--     worker_public_services view).
drop policy if exists "work_hire_worker_services_select_own" on public.worker_services;
create policy "work_hire_worker_services_select_own"
  on public.worker_services
  for select
  to authenticated
  using (exists (
    select 1 from public.worker_profiles wp
    where wp.id = worker_services.worker_id
      and wp.user_id = auth.uid()
  ));

drop policy if exists "work_hire_worker_services_admin_all" on public.worker_services;
create policy "work_hire_worker_services_admin_all"
  on public.worker_services
  for all
  to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "work_hire_worker_services_insert_own" on public.worker_services;
create policy "work_hire_worker_services_insert_own"
  on public.worker_services
  for insert
  to authenticated
  with check (exists (
    select 1 from public.worker_profiles wp
    where wp.id = worker_services.worker_id
      and wp.user_id = auth.uid()
      and wp.verification_status <> 'SUSPENDED'
  ));

drop policy if exists "work_hire_worker_services_update_own" on public.worker_services;
create policy "work_hire_worker_services_update_own"
  on public.worker_services
  for update
  to authenticated
  using (exists (
    select 1 from public.worker_profiles wp
    where wp.id = worker_services.worker_id
      and wp.user_id = auth.uid()
      and wp.verification_status <> 'SUSPENDED'
  ))
  with check (exists (
    select 1 from public.worker_profiles wp
    where wp.id = worker_services.worker_id
      and wp.user_id = auth.uid()
      and wp.verification_status <> 'SUSPENDED'
  ));

-- 7c. worker_slots: own worker or admin only (public reads go through the
--     worker_public_slots view).
drop policy if exists "work_hire_worker_slots_select_own" on public.worker_slots;
create policy "work_hire_worker_slots_select_own"
  on public.worker_slots
  for select
  to authenticated
  using (exists (
    select 1 from public.worker_profiles wp
    where wp.id = worker_slots.worker_id
      and wp.user_id = auth.uid()
  ));

drop policy if exists "work_hire_worker_slots_admin_all" on public.worker_slots;
create policy "work_hire_worker_slots_admin_all"
  on public.worker_slots
  for all
  to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "work_hire_worker_slots_insert_own" on public.worker_slots;
create policy "work_hire_worker_slots_insert_own"
  on public.worker_slots
  for insert
  to authenticated
  with check (exists (
    select 1 from public.worker_profiles wp
    where wp.id = worker_slots.worker_id
      and wp.user_id = auth.uid()
      and wp.verification_status <> 'SUSPENDED'
  ));

drop policy if exists "work_hire_worker_slots_update_own" on public.worker_slots;
create policy "work_hire_worker_slots_update_own"
  on public.worker_slots
  for update
  to authenticated
  using (exists (
    select 1 from public.worker_profiles wp
    where wp.id = worker_slots.worker_id
      and wp.user_id = auth.uid()
      and wp.verification_status <> 'SUSPENDED'
  ))
  with check (exists (
    select 1 from public.worker_profiles wp
    where wp.id = worker_slots.worker_id
      and wp.user_id = auth.uid()
      and wp.verification_status <> 'SUSPENDED'
  ));

-- ----------------------------------------------------------------------------
-- 8. Safe public views (only approved + available workers; safe columns only)
-- ----------------------------------------------------------------------------
create or replace view public.worker_public_services as
select
  s.id,
  s.worker_id,
  s.category_id,
  c.display_name as category_name,
  s.title,
  s.scope_description,
  s.price_paise,
  s.currency,
  s.duration_minutes,
  s.created_at,
  s.updated_at
from public.worker_services s
join public.worker_profiles wp on wp.id = s.worker_id
left join public.work_categories c on c.id = s.category_id
where s.active = true
  and wp.verification_status = 'APPROVED'
  and wp.is_available = true;

create or replace view public.worker_public_slots as
select
  sl.id,
  sl.worker_id,
  sl.starts_at,
  sl.ends_at
from public.worker_slots sl
join public.worker_profiles wp on wp.id = sl.worker_id
where sl.active = true
  and sl.reservation_state = 'UNRESERVED'
  and sl.starts_at > now()
  and wp.verification_status = 'APPROVED'
  and wp.is_available = true;

-- ----------------------------------------------------------------------------
-- 9. Explicit table/view privileges (no DELETE for API roles; no anon access)
-- ----------------------------------------------------------------------------
revoke all on table public.work_categories from public, anon, authenticated;
revoke all on table public.worker_services from public, anon, authenticated;
revoke all on table public.worker_slots from public, anon, authenticated;
revoke all on table public.worker_public_services from public, anon, authenticated;
revoke all on table public.worker_public_slots from public, anon, authenticated;

grant select, insert, update on table public.work_categories to authenticated;
grant select, insert, update on table public.worker_services to authenticated;
grant select, insert, update on table public.worker_slots to authenticated;
grant select on table public.worker_public_services to authenticated;
grant select on table public.worker_public_slots to authenticated;

commit;

-- ============================================================================
-- READ-ONLY POST-CHECK (optional): lists only Phase 2 Work Hire objects.
-- ============================================================================
-- select table_name from information_schema.tables
--  where table_schema = 'public'
--    and table_name in ('work_categories', 'worker_services', 'worker_slots',
--                       'worker_public_services', 'worker_public_slots');
-- select slug, display_name, active, ordering
--   from public.work_categories order by ordering;
-- select tablename, policyname, cmd from pg_policies
--  where schemaname = 'public'
--    and tablename in ('work_categories', 'worker_services', 'worker_slots');
-- select trigger_name, event_object_table from information_schema.triggers
--  where trigger_schema = 'public'
--    and event_object_table in ('work_categories', 'worker_services',
--                               'worker_slots');

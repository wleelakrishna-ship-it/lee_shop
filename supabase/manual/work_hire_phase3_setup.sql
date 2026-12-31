-- ============================================================================
-- Lee_shop — Work Hire Phase 3 (Booking engine, additive)
--
-- PREREQUISITE: run supabase/manual/work_hire_setup.sql and then
-- supabase/manual/work_hire_phase2_setup.sql first, in Supabase SQL Editor.
-- THIS SCRIPT IS WRITTEN BUT NOT APPLIED. Do not run against production
-- without owner approval and a backup.
--
-- WHAT THIS SCRIPT ADDS
--   * Additive booking-engine columns on public.work_bookings. Legacy columns,
--     legacy rows, legacy statuses and the legacy date/days booking flow remain
--     valid. Phase 3 rows use engine_version = 'phase3' and the booking state
--     machine: PENDING_ADVANCE -> AWAITING_WORKER -> CONFIRMED -> IN_PROGRESS
--     -> WORK_DONE -> (BALANCE_DUE ->) COMPLETED, plus EXPIRED / CANCELLED /
--     DISPUTED.
--   * New tables:
--       work_booking_quotes        immutable accepted quote + policy snapshot
--       work_booking_private_details  exact address/contact (restricted RLS)
--       work_active_reservations   active slot reservations; overlap checked
--       work_booking_status_history append-only transition timeline
--       work_payment_attempts      local attempt rows (fake test gateway only)
--       work_payment_obligations   ADVANCE / BALANCE required amounts
--       work_refund_obligations    refund obligation placeholder (Phase 4)
--       work_booking_disputes      dispute placeholder + prior state
--       work_booking_notifications durable notification outbox rows
--       work_idempotency           request keys + stored result (no API grants)
--   * Server-authoritative SECURITY DEFINER RPCs (execute granted only to
--     authenticated; never anon):
--       work_hire_get_booking(p_booking_id)
--       work_hire_create_booking(...)            atomic quote + reservation
--       work_hire_booking_action(...)            state machine transitions
--       work_hire_create_payment_order(...)      TEST fake gateway order
--       work_hire_confirm_fake_payment(...)      TEST fake capture/pending
--       work_hire_expire_due_bookings()          expiry sweep
--       work_hire_resolve_dispute(...)           privileged admin placeholder
--   * Existing Phase 1/2 guard functions are replaced in place (same trigger
--     names) so:
--       - the legacy client flow (PENDING/ACCEPTED/...) is unchanged;
--       - direct client updates still cannot edit snapshots or Phase 3 fields;
--       - only the RPCs above flip the transaction-local
--         `work_hire.phase3_write` flag and write engine fields/statuses.
--
-- MONEY: integer paise (BIGINT), currency INR. Policy "mvp-test-v1" defaults
-- are ILLUSTRATIVE and pending owner approval D3–D6:
--   advance 20% rounded half-up (minimum 1 paise), balance = total - advance,
--   commission 10% (1000 basis points, illustrative), booking hold 15 min,
--   worker acceptance SLA 30 min, minimum booking lead time 60 min, full
--   refund of captured advance for eligible pre-service cancellation / worker
--   rejection or timeout / expiry / late capture (test policy only).
-- PAYMENTS: Phase 3 uses a TEST-ONLY fake gateway. No Razorpay, no secrets, no
-- live capture. Phase 4 replaces the fake payment RPCs with verified provider
-- order/webhook/signature handling. Payouts remain disabled (D7).
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. Additive columns on public.work_bookings
-- ----------------------------------------------------------------------------
alter table public.work_bookings
  add column if not exists engine_version text not null default 'legacy',
  add column if not exists service_id uuid
    references public.worker_services(id) on delete restrict,
  add column if not exists slot_id uuid
    references public.worker_slots(id) on delete restrict,
  add column if not exists starts_at timestamptz,
  add column if not exists ends_at timestamptz,
  add column if not exists total_paise bigint,
  add column if not exists advance_paise bigint,
  add column if not exists balance_paise bigint,
  add column if not exists commission_basis_points integer,
  add column if not exists commission_paise bigint,
  add column if not exists policy_version text,
  add column if not exists quote_id uuid,
  add column if not exists hold_expires_at timestamptz,
  add column if not exists acceptance_expires_at timestamptz,
  add column if not exists completed_at timestamptz,
  add column if not exists version integer not null default 1;

-- Expand the legacy status CHECK to include the Phase 3 state machine. Legacy
-- values remain valid so existing rows and the legacy date/days flow keep
-- working. Only engine_version = 'phase3' rows may use the new states (the
-- engine-status check below enforces the split).
alter table public.work_bookings
  drop constraint if exists work_bookings_status_check;
alter table public.work_bookings
  add constraint work_bookings_status_check
  check (status in (
    'PENDING', 'ACCEPTED', 'REJECTED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED',
    'PENDING_ADVANCE', 'AWAITING_WORKER', 'CONFIRMED', 'WORK_DONE',
    'BALANCE_DUE', 'EXPIRED', 'DISPUTED'
  ));

alter table public.work_bookings
  drop constraint if exists work_bookings_engine_version_check;
alter table public.work_bookings
  add constraint work_bookings_engine_version_check
  check (engine_version in ('legacy', 'phase3'));

alter table public.work_bookings
  drop constraint if exists work_bookings_version_check;
alter table public.work_bookings
  add constraint work_bookings_version_check check (version > 0);

alter table public.work_bookings
  drop constraint if exists work_bookings_engine_fields_check;
alter table public.work_bookings
  add constraint work_bookings_engine_fields_check
  check (
    engine_version = 'legacy'
    or (
      service_id is not null
      and slot_id is not null
      and starts_at is not null
      and ends_at is not null
      and ends_at > starts_at
      and total_paise is not null and total_paise > 0
      and advance_paise is not null and advance_paise > 0
      and advance_paise <= total_paise
      and balance_paise is not null
      and balance_paise = total_paise - advance_paise
      and commission_basis_points is not null
      and commission_basis_points between 0 and 10000
      and commission_paise is not null and commission_paise >= 0
      and policy_version is not null
      and hold_expires_at is not null
    )
  );

alter table public.work_bookings
  drop constraint if exists work_bookings_engine_status_check;
alter table public.work_bookings
  add constraint work_bookings_engine_status_check
  check (
    engine_version = 'legacy'
    or status in (
      'PENDING_ADVANCE', 'AWAITING_WORKER', 'CONFIRMED', 'IN_PROGRESS',
      'WORK_DONE', 'BALANCE_DUE', 'COMPLETED', 'EXPIRED', 'CANCELLED',
      'DISPUTED'
    )
  );

create index if not exists idx_work_bookings_engine_due
  on public.work_bookings (status, hold_expires_at, acceptance_expires_at)
  where engine_version = 'phase3';

create index if not exists idx_work_bookings_engine_worker_status
  on public.work_bookings (worker_profile_id, status)
  where engine_version = 'phase3';

-- ----------------------------------------------------------------------------
-- 2. New tables (additive only; existing tables untouched except columns above)
-- ----------------------------------------------------------------------------

-- 2a. Immutable accepted quote snapshot (written atomically with the booking).
create table if not exists public.work_booking_quotes (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null unique
    references public.work_bookings(id) on delete restrict,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  worker_profile_id uuid not null
    references public.worker_profiles(id) on delete restrict,
  service_id uuid not null
    references public.worker_services(id) on delete restrict,
  slot_id uuid not null references public.worker_slots(id) on delete restrict,
  service_title text not null,
  service_scope text not null,
  duration_minutes integer not null check (duration_minutes > 0),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  total_paise bigint not null check (total_paise > 0),
  advance_paise bigint not null
    check (advance_paise > 0 and advance_paise <= total_paise),
  balance_paise bigint not null
    check (balance_paise = total_paise - advance_paise),
  commission_basis_points integer not null
    check (commission_basis_points between 0 and 10000),
  commission_paise bigint not null check (commission_paise >= 0),
  currency text not null default 'INR' check (currency = 'INR'),
  policy_version text not null,
  cancellation_terms text not null,
  hold_expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at),
  check (ends_at - starts_at = duration_minutes * interval '1 minute')
);

-- 2b. Exact service address / contact number, separated from the row that the
-- worker can read before accepting (worker sees only approximate locality and
-- task details until CONFIRMED). Written only by the booking RPC.
create table if not exists public.work_booking_private_details (
  booking_id uuid primary key
    references public.work_bookings(id) on delete restrict,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  worker_profile_id uuid not null
    references public.worker_profiles(id) on delete restrict,
  locality text not null
    check (char_length(btrim(locality)) between 2 and 120),
  service_address text not null
    check (char_length(btrim(service_address)) between 5 and 500),
  contact_number text not null
    check (contact_number ~ '^[6-9][0-9]{9}$'),
  task_notes text
    check (task_notes is null or char_length(task_notes) <= 1000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 2c. Active reservations only. One active row per slot (PK) and per booking
-- (UNIQUE). Non-overlap is enforced by the RPCs under a per-worker advisory
-- lock (same lock key used by worker_slots slot creation).
create table if not exists public.work_active_reservations (
  slot_id uuid primary key
    references public.worker_slots(id) on delete restrict,
  booking_id uuid not null unique
    references public.work_bookings(id) on delete restrict,
  worker_id uuid not null
    references public.worker_profiles(id) on delete restrict,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  reservation_state text not null default 'ACTIVE'
    check (reservation_state = 'ACTIVE'),
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at > starts_at)
);

create index if not exists idx_work_active_reservations_worker_interval
  on public.work_active_reservations (worker_id, starts_at, ends_at);

-- 2d. Append-only booking timeline (no UPDATE/DELETE API grants).
create table if not exists public.work_booking_status_history (
  id bigint generated always as identity primary key,
  booking_id uuid not null
    references public.work_bookings(id) on delete restrict,
  from_status text,
  to_status text not null,
  actor_type text not null
    check (actor_type in ('customer', 'worker', 'system', 'admin', 'gateway')),
  actor_id uuid references public.profiles(id) on delete set null,
  reason_code text,
  reason text check (reason is null or char_length(reason) <= 1000),
  request_id text,
  created_at timestamptz not null default now()
);

create index if not exists idx_work_booking_status_history_booking
  on public.work_booking_status_history (booking_id, created_at, id);

-- 2e. Local payment attempts. Phase 3 provider is TEST-ONLY 'fake'.
-- Phase 4 adds real provider orders/verification and webhook inbox/dedupe.
create table if not exists public.work_payment_attempts (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null
    references public.work_bookings(id) on delete restrict,
  purpose text not null check (purpose in ('ADVANCE', 'BALANCE')),
  amount_paise bigint not null check (amount_paise > 0),
  currency text not null default 'INR' check (currency = 'INR'),
  provider text not null default 'fake' check (provider = 'fake'),
  provider_order_id text unique,
  provider_payment_id text unique,
  operation_key text not null unique,
  status text not null default 'CREATED'
    check (status in (
      'CREATED', 'PENDING_VERIFICATION', 'CAPTURED', 'FAILED', 'CANCELLED',
      'LATE_UNRECONCILED'
    )),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_work_payment_attempts_booking
  on public.work_payment_attempts (booking_id, purpose, created_at desc);

-- 2f. Obligations: one ADVANCE and at most one BALANCE row per booking.
create table if not exists public.work_payment_obligations (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null
    references public.work_bookings(id) on delete restrict,
  purpose text not null check (purpose in ('ADVANCE', 'BALANCE')),
  required_paise bigint not null check (required_paise > 0),
  captured_paise bigint not null default 0 check (captured_paise >= 0),
  captured_payment_attempt_id uuid
    references public.work_payment_attempts(id) on delete restrict,
  net_refunded_paise bigint not null default 0 check (net_refunded_paise >= 0),
  status text not null default 'PENDING'
    check (status in (
      'PENDING', 'CAPTURED', 'REFUND_PENDING', 'REFUNDED', 'WAIVED'
    )),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (booking_id, purpose),
  check (captured_paise <= required_paise),
  check (net_refunded_paise <= captured_paise)
);

-- 2g. Refund obligation placeholder. Phase 4 executes provider refunds;
-- Phase 3 records the obligation and exposes its state separately from the
-- booking status so cancellation never waits on refund processing.
create table if not exists public.work_refund_obligations (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null
    references public.work_bookings(id) on delete restrict,
  payment_attempt_id uuid
    references public.work_payment_attempts(id) on delete restrict,
  amount_paise bigint not null check (amount_paise > 0),
  reason text not null,
  policy_version text,
  status text not null default 'REQUESTED'
    check (status in (
      'REQUESTED', 'PROCESSING', 'REFUNDED', 'FAILED', 'NEEDS_ASSISTANCE'
    )),
  dedup_key text not null unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_work_refund_obligations_booking
  on public.work_refund_obligations (booking_id, created_at desc);

-- 2h. Dispute case placeholder; resolution is privileged admin RPC only.
create table if not exists public.work_booking_disputes (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null
    references public.work_bookings(id) on delete restrict,
  opened_by uuid not null
    references public.profiles(id) on delete restrict,
  category text not null default 'OTHER'
    check (category in (
      'NO_SHOW', 'QUALITY', 'PAYMENT', 'CANCELLATION', 'SAFETY', 'OTHER'
    )),
  details text not null
    check (char_length(btrim(details)) between 5 and 2000),
  status text not null default 'OPEN'
    check (status in ('OPEN', 'UNDER_REVIEW', 'RESOLVED')),
  previous_status text not null,
  resolution text,
  resolved_by uuid references public.profiles(id) on delete set null,
  resolved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists idx_work_booking_disputes_one_open
  on public.work_booking_disputes (booking_id)
  where status in ('OPEN', 'UNDER_REVIEW');

-- 2i. Durable notification outbox (safe payload only: ids/statuses, never
-- address, phone, documents or bank details). Delivery worker arrives Phase 5.
create table if not exists public.work_booking_notifications (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null default gen_random_uuid(),
  user_id uuid not null
    references public.profiles(id) on delete cascade,
  booking_id uuid
    references public.work_bookings(id) on delete restrict,
  template_key text not null,
  safe_payload jsonb not null default '{}'::jsonb,
  status text not null default 'PENDING'
    check (status in ('PENDING', 'PROCESSING', 'SENT', 'FAILED')),
  attempts integer not null default 0 check (attempts >= 0),
  dedup_key text not null unique,
  created_at timestamptz not null default now(),
  processed_at timestamptz
);

create index if not exists idx_work_booking_notifications_user
  on public.work_booking_notifications (user_id, created_at desc);

-- 2j. Idempotency keys for booking creation and lifecycle actions. No API
-- grants: only SECURITY DEFINER RPCs read/write this table.
create table if not exists public.work_idempotency (
  actor_id uuid not null references public.profiles(id) on delete cascade,
  operation text not null,
  request_key text not null,
  request_hash text not null,
  response jsonb,
  status text not null default 'IN_PROGRESS'
    check (status in ('IN_PROGRESS', 'COMPLETED')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '24 hours'),
  primary key (actor_id, operation, request_key)
);

-- Mark end of part 1 for chunked file assembly.
-- ----------------------------------------------------------------------------
-- 3. Trigger function replacements (same trigger names; legacy behavior kept)
-- ----------------------------------------------------------------------------

-- 3a. work_bookings BEFORE INSERT: internal RPC writes keep the values the RPC
-- computed; direct client inserts keep the legacy Phase 1 behavior.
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
  if current_setting('work_hire.phase3_write', true) = 'on' then
    return new;
  end if;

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

-- 3b. work_bookings BEFORE UPDATE: RPC writes (transaction-local flag) bypass
-- only the legacy status transition check. Direct clients keep the exact
-- legacy transition rules and cannot touch Phase 3 engine columns.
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

  if current_setting('work_hire.phase3_write', true) = 'on' then
    new.updated_at := now();
    return new;
  end if;

  if new.engine_version is distinct from old.engine_version
     or new.service_id is distinct from old.service_id
     or new.slot_id is distinct from old.slot_id
     or new.starts_at is distinct from old.starts_at
     or new.ends_at is distinct from old.ends_at
     or new.total_paise is distinct from old.total_paise
     or new.advance_paise is distinct from old.advance_paise
     or new.balance_paise is distinct from old.balance_paise
     or new.commission_basis_points is distinct from old.commission_basis_points
     or new.commission_paise is distinct from old.commission_paise
     or new.policy_version is distinct from old.policy_version
     or new.quote_id is distinct from old.quote_id
     or new.hold_expires_at is distinct from old.hold_expires_at
     or new.acceptance_expires_at is distinct from old.acceptance_expires_at
     or new.completed_at is distinct from old.completed_at
     or new.version is distinct from old.version then
    raise exception 'Booking engine fields are managed by the booking system.'
      using errcode = '42501';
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

-- 3c. worker_slots guard replacement: identical Phase 2 rules, plus an
-- internal RPC branch that allows reservation_state/version changes only.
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

  if tg_op = 'UPDATE'
     and current_setting('work_hire.phase3_write', true) = 'on' then
    if new.id is distinct from old.id
       or new.worker_id is distinct from old.worker_id
       or new.starts_at is distinct from old.starts_at
       or new.ends_at is distinct from old.ends_at
       or new.created_at is distinct from old.created_at then
      raise exception 'Slot schedule fields cannot be changed. Add a new slot instead.'
        using errcode = '55000';
    end if;
    new.updated_at := now();
    return new;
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

-- Trigger helpers are never called directly by API roles.
revoke all on function public.work_hire_bookings_before_insert()
  from public, anon, authenticated;
revoke all on function public.work_hire_bookings_guard_update()
  from public, anon, authenticated;
revoke all on function public.work_hire_worker_slots_guard()
  from public, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 4. Internal helper functions (execute revoked from API roles)
-- ----------------------------------------------------------------------------

create or replace function public._work_hire_record_history(
  p_booking_id uuid,
  p_from_status text,
  p_to_status text,
  p_actor_type text,
  p_actor_id uuid,
  p_reason_code text,
  p_reason text,
  p_request_id text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.work_booking_status_history (
    booking_id, from_status, to_status, actor_type, actor_id,
    reason_code, reason, request_id
  ) values (
    p_booking_id, p_from_status, p_to_status, p_actor_type, p_actor_id,
    p_reason_code, nullif(btrim(coalesce(p_reason, '')), ''), p_request_id
  );
end;
$$;

create or replace function public._work_hire_notify(
  p_user_id uuid,
  p_booking_id uuid,
  p_template_key text,
  p_dedup_key text,
  p_safe_payload jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_user_id is null or p_dedup_key is null then
    return;
  end if;
  insert into public.work_booking_notifications (
    user_id, booking_id, template_key, dedup_key, safe_payload
  ) values (
    p_user_id, p_booking_id, p_template_key, p_dedup_key,
    coalesce(p_safe_payload, '{}'::jsonb)
  )
  on conflict (dedup_key) do nothing;
end;
$$;

create or replace function public._work_hire_release_reservation(
  p_booking_id uuid,
  p_worker_id uuid,
  p_slot_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform set_config('work_hire.phase3_write', 'on', true);
  delete from public.work_active_reservations r
  where r.booking_id = p_booking_id;

  if p_slot_id is not null then
    update public.worker_slots sl
    set reservation_state = 'UNRESERVED',
        version = sl.version + 1,
        updated_at = now()
    where sl.id = p_slot_id
      and sl.reservation_state = 'RESERVED'
      and not exists (
        select 1 from public.work_active_reservations ar
        where ar.slot_id = p_slot_id
      );
  end if;
end;
$$;

-- Records the refund obligation placeholder at most once per dedup key and
-- marks the captured advance obligation REFUND_PENDING. It never executes a
-- provider refund (Phase 4).
create or replace function public._work_hire_obligate_refund(
  p_booking_id uuid,
  p_attempt_id uuid,
  p_amount_paise bigint,
  p_reason text,
  p_dedup_key text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_inserted uuid;
begin
  if p_amount_paise is null or p_amount_paise <= 0 then
    return;
  end if;
  insert into public.work_refund_obligations (
    booking_id, payment_attempt_id, amount_paise, reason, policy_version,
    dedup_key, status
  ) values (
    p_booking_id, p_attempt_id, p_amount_paise, p_reason, 'mvp-test-v1',
    p_dedup_key, 'REQUESTED'
  )
  on conflict (dedup_key) do nothing
  returning id into v_inserted;

  if v_inserted is not null then
    update public.work_payment_obligations
    set status = 'REFUND_PENDING', updated_at = now()
    where booking_id = p_booking_id
      and purpose = 'ADVANCE'
      and status = 'CAPTURED';
  end if;
end;
$$;

-- Cancels/expires a locked booking with the MVP test policy:
--   * release slot reservation;
--   * record a refund obligation once if the advance was captured;
--   * keep refund state separate from the booking status;
--   * append status history and safe notifications.
-- The caller must hold the per-worker advisory lock and the booking row lock.
create or replace function public._work_hire_cancel_booking_locked(
  p_booking_id uuid,
  p_new_status text,
  p_reason_code text,
  p_reason_text text,
  p_actor_type text,
  p_actor_id uuid,
  p_request_id text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_booking public.work_bookings%rowtype;
  v_adv public.work_payment_obligations%rowtype;
  v_reason text := left(coalesce(nullif(btrim(p_reason_text), ''),
                                  'Booking cancelled.'), 500);
begin
  perform set_config('work_hire.phase3_write', 'on', true);

  select * into v_booking
  from public.work_bookings
  where id = p_booking_id
  for update;
  if not found then
    raise exception 'Booking not found.' using errcode = 'P0002';
  end if;

  select * into v_adv
  from public.work_payment_obligations
  where booking_id = p_booking_id and purpose = 'ADVANCE'
  for update;

  if found and v_adv.captured_paise > 0 then
    perform public._work_hire_obligate_refund(
      p_booking_id,
      v_adv.captured_payment_attempt_id,
      greatest(v_adv.captured_paise - v_adv.net_refunded_paise, 0),
      p_reason_code,
      'refund:' || p_booking_id::text || ':' || p_reason_code
    );
  end if;

  perform public._work_hire_release_reservation(
    p_booking_id, v_booking.worker_profile_id, v_booking.slot_id
  );

  update public.work_bookings
  set status = p_new_status,
      status_reason = v_reason,
      version = version + 1,
      updated_at = now()
  where id = p_booking_id;

  perform public._work_hire_record_history(
    p_booking_id, v_booking.status, p_new_status, p_actor_type, p_actor_id,
    p_reason_code, v_reason, p_request_id
  );

  perform public._work_hire_notify(
    v_booking.customer_id, p_booking_id, 'booking_cancelled',
    'notify:' || p_booking_id::text || ':cancelled:' || p_reason_code,
    jsonb_build_object(
      'booking_reference', p_booking_id,
      'status', p_new_status,
      'reason_code', p_reason_code
    )
  );
  perform public._work_hire_notify(
    v_booking.worker_user_id, p_booking_id, 'booking_cancelled_worker',
    'notify:' || p_booking_id::text || ':cancelled_worker:' || p_reason_code,
    jsonb_build_object(
      'booking_reference', p_booking_id,
      'status', p_new_status,
      'reason_code', p_reason_code
    )
  );
end;
$$;

-- Expires a due PENDING_ADVANCE hold or AWAITING_WORKER acceptance deadline.
-- Caller must hold the worker advisory lock and the booking row lock.
create or replace function public._work_hire_expire_booking_locked(
  p_booking_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_booking public.work_bookings%rowtype;
begin
  select * into v_booking
  from public.work_bookings
  where id = p_booking_id
  for update;
  if not found or v_booking.engine_version <> 'phase3' then
    return false;
  end if;

  if v_booking.status = 'PENDING_ADVANCE'
     and v_booking.hold_expires_at is not null
     and v_booking.hold_expires_at <= now() then
    perform public._work_hire_cancel_booking_locked(
      p_booking_id,
      'EXPIRED',
      'ADVANCE_HOLD_EXPIRED',
      'The advance hold expired before payment was confirmed.',
      'system',
      null,
      null
    );
    return true;
  end if;

  if v_booking.status = 'AWAITING_WORKER'
     and v_booking.acceptance_expires_at is not null
     and v_booking.acceptance_expires_at <= now() then
    perform public._work_hire_cancel_booking_locked(
      p_booking_id,
      'CANCELLED',
      'WORKER_ACCEPTANCE_TIMEOUT',
      'The worker did not accept before the acceptance deadline.',
      'system',
      null,
      null
    );
    return true;
  end if;

  return false;
end;
$$;

-- Expire every due engine booking, serialized per worker with the same
-- advisory lock key used by create_booking (worker -> booking lock order).
create or replace function public._work_hire_expire_due_all()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rec record;
  v_worker uuid;
  v_ids jsonb := '[]'::jsonb;
  v_count integer := 0;
begin
  for v_rec in
    select b.id, b.worker_profile_id
    from public.work_bookings b
    where b.engine_version = 'phase3'
      and (
        (b.status = 'PENDING_ADVANCE' and b.hold_expires_at <= now())
        or (b.status = 'AWAITING_WORKER' and b.acceptance_expires_at <= now())
      )
    order by b.worker_profile_id, b.created_at
  loop
    v_worker := v_rec.worker_profile_id;
    perform pg_advisory_xact_lock(
      hashtextextended('work_hire_slots:' || v_worker::text, 0)
    );
    if public._work_hire_expire_booking_locked(v_rec.id) then
      v_count := v_count + 1;
      v_ids := v_ids || to_jsonb(v_rec.id);
    end if;
  end loop;
  return jsonb_build_object(
    'expired_count', v_count,
    'expired_booking_ids', v_ids
  );
end;
$$;

revoke all on function public._work_hire_record_history(uuid, text, text, text, uuid, text, text, text)
  from public, anon, authenticated;
revoke all on function public._work_hire_notify(uuid, uuid, text, text, jsonb)
  from public, anon, authenticated;
revoke all on function public._work_hire_release_reservation(uuid, uuid, uuid)
  from public, anon, authenticated;
revoke all on function public._work_hire_obligate_refund(uuid, uuid, bigint, text, text)
  from public, anon, authenticated;
revoke all on function public._work_hire_cancel_booking_locked(uuid, text, text, text, text, uuid, text)
  from public, anon, authenticated;
revoke all on function public._work_hire_expire_booking_locked(uuid)
  from public, anon, authenticated;
revoke all on function public._work_hire_expire_due_all()
  from public, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 5. Immutability triggers for append-only snapshots/history
-- ----------------------------------------------------------------------------
create or replace function public._work_hire_forbid_mutation()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  raise exception 'This record is immutable and cannot be changed.' using errcode = '55000';
end;
$$;

revoke all on function public._work_hire_forbid_mutation()
  from public, anon, authenticated;

drop trigger if exists trg_work_hire_quotes_immutable on public.work_booking_quotes;
create trigger trg_work_hire_quotes_immutable
  before update or delete on public.work_booking_quotes
  for each row execute function public._work_hire_forbid_mutation();

drop trigger if exists trg_work_hire_history_append_only on public.work_booking_status_history;
create trigger trg_work_hire_history_append_only
  before update or delete on public.work_booking_status_history
  for each row execute function public._work_hire_forbid_mutation();

-- ----------------------------------------------------------------------------
-- 6. Role-safe booking projection
-- ----------------------------------------------------------------------------
create or replace function public._work_hire_booking_json(p_booking_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_booking public.work_bookings%rowtype;
  v_quote public.work_booking_quotes%rowtype;
  v_private public.work_booking_private_details%rowtype;
  v_has_private boolean := false;
  v_is_customer boolean := false;
  v_is_worker boolean := false;
  v_is_admin boolean := false;
  v_reveal_exact boolean := false;
  v_reveal_legacy_private boolean := false;
  v_timeline jsonb;
  v_obligations jsonb;
  v_refunds jsonb;
  v_attempts jsonb;
  v_dispute jsonb;
  v_next_actions jsonb := '[]'::jsonb;
  v_service_title text;
  v_service_scope text;
  v_duration_minutes integer;
  v_cancellation_terms text;
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  if p_booking_id is null then
    return null;
  end if;

  select * into v_booking
  from public.work_bookings
  where id = p_booking_id;
  if not found then
    return null;
  end if;

  v_is_customer := v_booking.customer_id = v_uid;
  v_is_worker := v_booking.worker_user_id = v_uid;
  v_is_admin := public.is_admin();
  if not (v_is_customer or v_is_worker or v_is_admin) then
    return null;
  end if;

  if v_booking.engine_version = 'phase3' then
    select * into v_quote
    from public.work_booking_quotes
    where booking_id = p_booking_id;
    if found then
      v_service_title := v_quote.service_title;
      v_service_scope := v_quote.service_scope;
      v_duration_minutes := v_quote.duration_minutes;
      v_cancellation_terms := v_quote.cancellation_terms;
    end if;
    select * into v_private
    from public.work_booking_private_details
    where booking_id = p_booking_id;
    v_has_private := found;

    -- Exact address/contact goes only to the customer, admin, or the assigned
    -- worker after the request has been accepted.
    v_reveal_exact := v_is_customer
      or v_is_admin
      or (
        v_is_worker
        and v_booking.status in (
          'CONFIRMED', 'IN_PROGRESS', 'WORK_DONE', 'BALANCE_DUE',
          'COMPLETED', 'DISPUTED'
        )
      );
  else
    -- Legacy date/days bookings keep their existing visibility.
    v_reveal_exact := v_is_customer or v_is_admin or v_is_worker;
    v_reveal_legacy_private := true;
  end if;

  if v_booking.engine_version = 'phase3' then
    if v_is_customer and not v_is_admin then
      if v_booking.status = 'PENDING_ADVANCE' then
        v_next_actions := '["PAY_ADVANCE","CANCEL"]'::jsonb;
      elsif v_booking.status in ('AWAITING_WORKER', 'CONFIRMED') then
        v_next_actions := '["CANCEL"]'::jsonb;
      elsif v_booking.status in ('IN_PROGRESS', 'WORK_DONE', 'BALANCE_DUE') then
        v_next_actions := '["OPEN_DISPUTE"]'::jsonb;
      end if;
      if v_booking.status = 'WORK_DONE' then
        v_next_actions := '["CONFIRM_WORK","OPEN_DISPUTE"]'::jsonb;
      elsif v_booking.status = 'BALANCE_DUE' then
        v_next_actions := '["PAY_BALANCE","OPEN_DISPUTE"]'::jsonb;
      end if;
    elsif v_is_worker and not v_is_admin then
      if v_booking.status = 'AWAITING_WORKER' then
        v_next_actions := '["ACCEPT","REJECT"]'::jsonb;
      elsif v_booking.status = 'CONFIRMED' then
        v_next_actions := '["START","OPEN_DISPUTE"]'::jsonb;
      elsif v_booking.status = 'IN_PROGRESS' then
        v_next_actions := '["MARK_WORK_DONE","OPEN_DISPUTE"]'::jsonb;
      elsif v_booking.status in ('WORK_DONE', 'BALANCE_DUE') then
        v_next_actions := '["OPEN_DISPUTE"]'::jsonb;
      end if;
    end if;
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', h.id,
      'from_status', h.from_status,
      'to_status', h.to_status,
      'actor_type', h.actor_type,
      'actor_id', h.actor_id,
      'reason_code', h.reason_code,
      'reason', h.reason,
      'created_at', h.created_at
    ) order by h.created_at, h.id
  ), '[]'::jsonb) into v_timeline
  from public.work_booking_status_history h
  where h.booking_id = p_booking_id;

  if v_timeline = '[]'::jsonb then
    v_timeline := jsonb_build_array(jsonb_build_object(
      'id', 0,
      'from_status', null,
      'to_status', v_booking.status,
      'actor_type', 'system',
      'actor_id', null,
      'reason_code', 'CURRENT_STATUS',
      'reason', null,
      'created_at', v_booking.created_at
    ));
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', o.id,
      'booking_id', o.booking_id,
      'purpose', o.purpose,
      'required_paise', o.required_paise,
      'captured_paise', o.captured_paise,
      'net_refunded_paise', o.net_refunded_paise,
      'status', o.status,
      'created_at', o.created_at,
      'updated_at', o.updated_at
    ) order by case o.purpose when 'ADVANCE' then 1 else 2 end
  ), '[]'::jsonb) into v_obligations
  from public.work_payment_obligations o
  where o.booking_id = p_booking_id;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', r.id,
      'amount_paise', r.amount_paise,
      'reason', r.reason,
      'status', r.status,
      'created_at', r.created_at,
      'updated_at', r.updated_at
    ) order by r.created_at desc
  ), '[]'::jsonb) into v_refunds
  from public.work_refund_obligations r
  where r.booking_id = p_booking_id;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'id', a.id,
      'purpose', a.purpose,
      'amount_paise', a.amount_paise,
      'currency', a.currency,
      'status', a.status,
      'provider', a.provider,
      'provider_order_id', a.provider_order_id,
      'created_at', a.created_at,
      'updated_at', a.updated_at
    ) order by a.created_at desc
  ), '[]'::jsonb) into v_attempts
  from public.work_payment_attempts a
  where a.booking_id = p_booking_id;

  select jsonb_build_object(
    'id', d.id,
    'category', d.category,
    'details', d.details,
    'status', d.status,
    'previous_status', d.previous_status,
    'resolution', d.resolution,
    'created_at', d.created_at,
    'updated_at', d.updated_at,
    'resolved_at', d.resolved_at
  ) into v_dispute
  from public.work_booking_disputes d
  where d.booking_id = p_booking_id
  order by d.created_at desc
  limit 1;

  return jsonb_build_object(
    'id', v_booking.id,
    'customer_id', v_booking.customer_id,
    'customer_name', v_booking.customer_name,
    'worker_profile_id', v_booking.worker_profile_id,
    'worker_user_id', v_booking.worker_user_id,
    'worker_name', v_booking.worker_name,
    'worker_primary_skill', v_booking.worker_primary_skill,
    'work_description', case
      when v_booking.engine_version = 'phase3' and v_has_private
        then coalesce(v_private.task_notes, v_booking.work_description)
      else v_booking.work_description
    end,
    'work_location', v_booking.work_location,
    'work_date', v_booking.work_date,
    'number_of_days', v_booking.number_of_days,
    'contact_number', case
      when v_booking.engine_version = 'phase3' then
        case when v_reveal_exact and v_has_private
          then v_private.contact_number else '' end
      else v_booking.contact_number
    end,
    'additional_instructions', v_booking.additional_instructions,
    'payment_method', v_booking.payment_method,
    'daily_salary_paise', v_booking.daily_salary_paise,
    'estimated_total_paise', case
      when v_booking.engine_version = 'phase3'
        then coalesce(v_booking.total_paise, v_booking.estimated_total_paise)
      else v_booking.estimated_total_paise
    end,
    'status', v_booking.status,
    'status_reason', v_booking.status_reason,
    'created_at', v_booking.created_at,
    'updated_at', v_booking.updated_at
  ) || jsonb_build_object(
    'engine_version', v_booking.engine_version,
    'service_id', v_booking.service_id,
    'slot_id', v_booking.slot_id,
    'starts_at', v_booking.starts_at,
    'ends_at', v_booking.ends_at,
    'total_paise', v_booking.total_paise,
    'advance_paise', v_booking.advance_paise,
    'balance_paise', v_booking.balance_paise,
    'commission_basis_points', v_booking.commission_basis_points,
    'commission_paise', v_booking.commission_paise,
    'policy_version', v_booking.policy_version,
    'quote_id', v_booking.quote_id,
    'hold_expires_at', v_booking.hold_expires_at,
    'acceptance_expires_at', v_booking.acceptance_expires_at,
    'completed_at', v_booking.completed_at,
    'version', v_booking.version,
    'currency', 'INR',
    'service_title', v_service_title,
    'service_scope', v_service_scope,
    'duration_minutes', v_duration_minutes,
    'cancellation_terms', v_cancellation_terms
  ) || jsonb_build_object(
    'locality', case
      when v_booking.engine_version = 'phase3' and v_has_private
        then v_private.locality
      else v_booking.work_location
    end,
    'service_address', case
      when v_booking.engine_version = 'phase3' then
        case when v_reveal_exact and v_has_private
          then v_private.service_address else null end
      else v_booking.work_location
    end,
    'task_notes', case
      when v_booking.engine_version = 'phase3' and v_has_private
        then v_private.task_notes
      else v_booking.additional_instructions
    end,
    'private_details_visible', v_reveal_exact,
    'next_actions', v_next_actions,
    'timeline', v_timeline,
    'obligations', v_obligations,
    'refunds', v_refunds,
    'attempts', v_attempts,
    'dispute', v_dispute
  );
end;
$$;

revoke all on function public._work_hire_booking_json(uuid)
  from public, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 7. Expiry helper scoped to one worker (caller holds worker slot lock)
-- ----------------------------------------------------------------------------
create or replace function public._work_hire_expire_for_worker(p_worker_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rec record;
  v_ids jsonb := '[]'::jsonb;
  v_count integer := 0;
begin
  for v_rec in
    select b.id
    from public.work_bookings b
    where b.engine_version = 'phase3'
      and b.worker_profile_id = p_worker_id
      and (
        (b.status = 'PENDING_ADVANCE' and b.hold_expires_at <= now())
        or (b.status = 'AWAITING_WORKER' and b.acceptance_expires_at <= now())
      )
    order by b.created_at
  loop
    if public._work_hire_expire_booking_locked(v_rec.id) then
      v_count := v_count + 1;
      v_ids := v_ids || to_jsonb(v_rec.id);
    end if;
  end loop;

  -- Release reservations whose booked interval has passed or whose booking
  -- already reached a terminal state.
  for v_rec in
    select ar.booking_id, ar.worker_id, ar.slot_id
    from public.work_active_reservations ar
    join public.work_bookings b on b.id = ar.booking_id
    where ar.worker_id = p_worker_id
      and (
        ar.ends_at <= now()
        or b.status in ('COMPLETED', 'CANCELLED', 'EXPIRED', 'REJECTED')
      )
  loop
    perform public._work_hire_release_reservation(
      v_rec.booking_id, v_rec.worker_id, v_rec.slot_id
    );
  end loop;

  return jsonb_build_object(
    'expired_count', v_count,
    'expired_booking_ids', v_ids
  );
end;
$$;

revoke all on function public._work_hire_expire_for_worker(uuid)
  from public, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 8. Server quote preview (integer paise) + atomic create booking
-- ----------------------------------------------------------------------------
-- Policy "mvp-test-v1" (illustrative, pending owner approval):
--   advance = round_half_up(total * 20%), min 1 paise, max total
--   balance = total - advance
--   commission = round_half_up(total * 10%) (1000 basis points)
--   hold = 15 min, acceptance SLA = 30 min, minimum lead time = 60 min
create or replace function public.work_hire_preview_quote(
  p_worker_id uuid,
  p_service_id uuid,
  p_slot_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_worker public.worker_profiles%rowtype;
  v_service public.worker_services%rowtype;
  v_slot public.worker_slots%rowtype;
  v_total bigint;
  v_advance bigint;
  v_balance bigint;
  v_commission bigint;
  v_terms constant text :=
    'Test policy mvp-test-v1: full refund of the captured advance for eligible pre-service cancellation, worker rejection or timeout, hold expiry, or late capture. After work starts, support review is required. Payouts are disabled.';
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  if p_worker_id is null or p_service_id is null or p_slot_id is null then
    raise exception 'Choose a worker, service and time slot.' using errcode = 'WH422';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('work_hire_slots:' || p_worker_id::text, 0)
  );
  perform public._work_hire_expire_for_worker(p_worker_id);

  select * into v_worker
  from public.worker_profiles
  where id = p_worker_id;
  if not found then
    raise exception 'Worker profile not found.' using errcode = 'WH404';
  end if;
  if v_worker.user_id = v_uid then
    raise exception 'You cannot hire yourself.' using errcode = 'WH422';
  end if;
  if v_worker.verification_status <> 'APPROVED' or not v_worker.is_available then
    raise exception 'This worker is not currently available for booking.'
      using errcode = 'WH422';
  end if;

  select * into v_service
  from public.worker_services
  where id = p_service_id
    and worker_id = p_worker_id
    and active = true;
  if not found then
    raise exception 'This service is no longer available.' using errcode = 'WH404';
  end if;

  select * into v_slot
  from public.worker_slots
  where id = p_slot_id
    and worker_id = p_worker_id;
  if not found then
    raise exception 'This time slot no longer exists.' using errcode = 'WH404';
  end if;
  if v_slot.active <> true or v_slot.reservation_state <> 'UNRESERVED' then
    raise exception 'This time is no longer available.' using errcode = 'WH409';
  end if;
  if v_slot.starts_at <= now() + interval '60 minutes' then
    raise exception 'Choose a slot at least 60 minutes from now.'
      using errcode = 'WH422';
  end if;
  if v_slot.ends_at - v_slot.starts_at
     <> v_service.duration_minutes * interval '1 minute' then
    raise exception 'This service does not match the selected slot duration.'
      using errcode = 'WH422';
  end if;
  if exists (
    select 1
    from public.work_active_reservations ar
    where ar.worker_id = p_worker_id
      and ar.starts_at < v_slot.ends_at
      and ar.ends_at > v_slot.starts_at
  ) then
    raise exception 'This time is no longer available.' using errcode = 'WH409';
  end if;

  v_total := v_service.price_paise;
  v_advance := least(v_total, greatest(1, ((v_total * 20 + 50) / 100)));
  v_balance := v_total - v_advance;
  v_commission := ((v_total * 1000 + 5000) / 10000);

  return jsonb_build_object(
    'worker_id', v_worker.id,
    'worker_name', v_worker.full_name,
    'worker_primary_skill', v_worker.primary_skill,
    'service_id', v_service.id,
    'service_title', v_service.title,
    'service_scope', v_service.scope_description,
    'duration_minutes', v_service.duration_minutes,
    'slot_id', v_slot.id,
    'starts_at', v_slot.starts_at,
    'ends_at', v_slot.ends_at,
    'locality', v_worker.work_location,
    'total_paise', v_total,
    'advance_paise', v_advance,
    'balance_paise', v_balance,
    'commission_basis_points', 1000,
    'commission_paise', v_commission,
    'currency', 'INR',
    'policy_version', 'mvp-test-v1',
    'cancellation_terms', v_terms,
    'hold_minutes', 15,
    'acceptance_minutes', 30,
    'min_lead_minutes', 60,
    'quoted_at', now()
  );
end;
$$;

create or replace function public.work_hire_create_booking(
  p_worker_id uuid,
  p_service_id uuid,
  p_slot_id uuid,
  p_expected_total_paise bigint,
  p_accepted_policy_version text,
  p_locality text,
  p_service_address text,
  p_contact_number text,
  p_task_notes text,
  p_request_key text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_request_key text := btrim(coalesce(p_request_key, ''));
  v_hash text;
  v_idem public.work_idempotency%rowtype;
  v_worker public.worker_profiles%rowtype;
  v_service public.worker_services%rowtype;
  v_slot public.worker_slots%rowtype;
  v_locality text := btrim(coalesce(p_locality, ''));
  v_address text := btrim(coalesce(p_service_address, ''));
  v_notes text := nullif(btrim(coalesce(p_task_notes, '')), '');
  v_total bigint;
  v_advance bigint;
  v_balance bigint;
  v_commission bigint;
  v_now timestamptz := now();
  v_hold timestamptz;
  v_booking_id uuid := gen_random_uuid();
  v_quote_id uuid := gen_random_uuid();
  v_customer_name text;
  v_description text;
  v_work_date date;
  v_terms constant text :=
    'Test policy mvp-test-v1: full refund of the captured advance for eligible pre-service cancellation, worker rejection or timeout, hold expiry, or late capture. After work starts, support review is required. Payouts are disabled.';
  v_response jsonb;
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  if p_worker_id is null or p_service_id is null or p_slot_id is null then
    raise exception 'Choose a worker, service and time slot.' using errcode = 'WH422';
  end if;
  if char_length(v_request_key) not between 8 and 128 then
    raise exception 'A valid request key is required.' using errcode = 'WH422';
  end if;
  if char_length(v_locality) not between 2 and 120 then
    raise exception 'Enter a valid locality (2 to 120 characters).'
      using errcode = 'WH422';
  end if;
  if char_length(v_address) not between 5 and 500 then
    raise exception 'Enter the service address (5 to 500 characters).'
      using errcode = 'WH422';
  end if;
  if p_contact_number is null or p_contact_number !~ '^[6-9][0-9]{9}$' then
    raise exception 'Enter a valid 10-digit Indian mobile number.'
      using errcode = 'WH422';
  end if;
  if v_notes is not null and char_length(v_notes) > 1000 then
    raise exception 'Task notes cannot exceed 1000 characters.'
      using errcode = 'WH422';
  end if;
  if p_expected_total_paise is null or p_expected_total_paise <= 0 then
    raise exception 'A valid expected quote total is required.'
      using errcode = 'WH422';
  end if;

  v_hash := md5(concat_ws(
    '|',
    p_worker_id::text,
    p_service_id::text,
    p_slot_id::text,
    p_expected_total_paise::text,
    coalesce(p_accepted_policy_version, ''),
    v_locality,
    v_address,
    p_contact_number,
    coalesce(v_notes, '')
  ));

  -- Claim the idempotency key first. A concurrent identical request waits on
  -- the primary key, then sees the completed response below.
  insert into public.work_idempotency (
    actor_id, operation, request_key, request_hash
  ) values (
    v_uid, 'create_booking', v_request_key, v_hash
  )
  on conflict (actor_id, operation, request_key) do nothing;

  select * into v_idem
  from public.work_idempotency
  where actor_id = v_uid
    and operation = 'create_booking'
    and request_key = v_request_key
  for update;

  if v_idem.request_hash <> v_hash then
    raise exception 'This request key was already used with different booking details.'
      using errcode = 'WH409';
  end if;
  if v_idem.status = 'COMPLETED' and v_idem.response is not null then
    return v_idem.response;
  end if;

  -- Serialize all bookings and expiry work for this worker.
  perform pg_advisory_xact_lock(
    hashtextextended('work_hire_slots:' || p_worker_id::text, 0)
  );
  perform set_config('work_hire.phase3_write', 'on', true);
  perform public._work_hire_expire_for_worker(p_worker_id);

  select * into v_worker
  from public.worker_profiles
  where id = p_worker_id
  for share;
  if not found then
    raise exception 'Worker profile not found.' using errcode = 'WH404';
  end if;
  if v_worker.user_id = v_uid then
    raise exception 'You cannot hire yourself.' using errcode = 'WH422';
  end if;
  if v_worker.verification_status <> 'APPROVED' or not v_worker.is_available then
    raise exception 'This worker is not currently available for booking.'
      using errcode = 'WH422';
  end if;

  select * into v_service
  from public.worker_services
  where id = p_service_id
    and worker_id = p_worker_id
    and active = true
  for share;
  if not found then
    raise exception 'This service is no longer available.' using errcode = 'WH404';
  end if;

  select * into v_slot
  from public.worker_slots
  where id = p_slot_id
    and worker_id = p_worker_id
  for update;
  if not found then
    raise exception 'This time slot no longer exists.' using errcode = 'WH404';
  end if;
  if v_slot.active <> true or v_slot.reservation_state <> 'UNRESERVED' then
    raise exception 'This time is no longer available.' using errcode = 'WH409';
  end if;
  if v_slot.starts_at <= v_now + interval '60 minutes' then
    raise exception 'Choose a slot at least 60 minutes from now.'
      using errcode = 'WH422';
  end if;
  if v_slot.ends_at - v_slot.starts_at
     <> v_service.duration_minutes * interval '1 minute' then
    raise exception 'This service does not match the selected slot duration.'
      using errcode = 'WH422';
  end if;
  if exists (
    select 1
    from public.work_active_reservations ar
    where ar.worker_id = p_worker_id
      and ar.starts_at < v_slot.ends_at
      and ar.ends_at > v_slot.starts_at
  ) then
    raise exception 'This time is no longer available.' using errcode = 'WH409';
  end if;

  v_total := v_service.price_paise;
  v_advance := least(v_total, greatest(1, ((v_total * 20 + 50) / 100)));
  v_balance := v_total - v_advance;
  v_commission := ((v_total * 1000 + 5000) / 10000);

  if p_expected_total_paise <> v_total then
    raise exception 'The price changed. Review the updated quote before reserving.'
      using errcode = 'WH409';
  end if;
  if p_accepted_policy_version is distinct from 'mvp-test-v1' then
    raise exception 'The booking policy changed. Review the updated quote before reserving.'
      using errcode = 'WH409';
  end if;

  v_hold := v_now + interval '15 minutes';
  select full_name into v_customer_name
  from public.profiles
  where id = v_uid;
  v_customer_name := coalesce(nullif(btrim(v_customer_name), ''), 'Customer');
  v_description := left(
    coalesce(
      v_notes,
      v_service.title || ' - ' || v_service.scope_description
    ),
    1000
  );
  if char_length(btrim(v_description)) < 5 then
    v_description := 'Work Hire service booking';
  end if;
  v_work_date := (v_slot.starts_at at time zone 'Asia/Kolkata')::date;

  insert into public.work_bookings (
    id, customer_id, customer_name,
    worker_profile_id, worker_user_id, worker_name, worker_primary_skill,
    work_description, work_location, work_date, number_of_days,
    contact_number, additional_instructions, payment_method,
    daily_salary_paise, estimated_total_paise, status, status_reason,
    created_at, updated_at,
    engine_version, service_id, slot_id, starts_at, ends_at,
    total_paise, advance_paise, balance_paise,
    commission_basis_points, commission_paise, policy_version,
    quote_id, hold_expires_at, acceptance_expires_at, completed_at, version
  ) values (
    v_booking_id, v_uid, v_customer_name,
    v_worker.id, v_worker.user_id, v_worker.full_name, v_worker.primary_skill,
    v_description, v_locality, v_work_date, 1,
    p_contact_number, v_notes, 'UPI',
    v_total, v_total, 'PENDING_ADVANCE', null,
    v_now, v_now,
    'phase3', v_service.id, v_slot.id, v_slot.starts_at, v_slot.ends_at,
    v_total, v_advance, v_balance,
    1000, v_commission, 'mvp-test-v1',
    null, v_hold, null, null, 1
  );

  insert into public.work_booking_quotes (
    id, booking_id, customer_id, worker_profile_id, service_id, slot_id,
    service_title, service_scope, duration_minutes, starts_at, ends_at,
    total_paise, advance_paise, balance_paise,
    commission_basis_points, commission_paise, currency,
    policy_version, cancellation_terms, hold_expires_at, created_at
  ) values (
    v_quote_id, v_booking_id, v_uid, v_worker.id, v_service.id, v_slot.id,
    v_service.title, v_service.scope_description, v_service.duration_minutes,
    v_slot.starts_at, v_slot.ends_at,
    v_total, v_advance, v_balance,
    1000, v_commission, 'INR',
    'mvp-test-v1', v_terms, v_hold, v_now
  );

  update public.work_bookings
  set quote_id = v_quote_id
  where id = v_booking_id;

  insert into public.work_booking_private_details (
    booking_id, customer_id, worker_profile_id,
    locality, service_address, contact_number, task_notes,
    created_at, updated_at
  ) values (
    v_booking_id, v_uid, v_worker.id,
    v_locality, v_address, p_contact_number, v_notes,
    v_now, v_now
  );

  update public.worker_slots
  set reservation_state = 'RESERVED',
      version = version + 1,
      updated_at = now()
  where id = v_slot.id;

  insert into public.work_active_reservations (
    slot_id, booking_id, worker_id, starts_at, ends_at, expires_at,
    created_at, updated_at
  ) values (
    v_slot.id, v_booking_id, v_worker.id, v_slot.starts_at, v_slot.ends_at,
    v_hold, v_now, v_now
  );

  insert into public.work_payment_obligations (
    booking_id, purpose, required_paise, status, created_at, updated_at
  ) values (
    v_booking_id, 'ADVANCE', v_advance, 'PENDING', v_now, v_now
  );
  if v_balance > 0 then
    insert into public.work_payment_obligations (
      booking_id, purpose, required_paise, status, created_at, updated_at
    ) values (
      v_booking_id, 'BALANCE', v_balance, 'PENDING', v_now, v_now
    );
  end if;

  perform public._work_hire_record_history(
    v_booking_id, null, 'PENDING_ADVANCE', 'customer', v_uid,
    'BOOKING_CREATED', null, v_request_key
  );
  perform public._work_hire_notify(
    v_uid, v_booking_id, 'booking_created',
    'notify:' || v_booking_id::text || ':created',
    jsonb_build_object(
      'booking_reference', v_booking_id,
      'status', 'PENDING_ADVANCE'
    )
  );

  v_response := public._work_hire_booking_json(v_booking_id);
  update public.work_idempotency
  set response = v_response,
      status = 'COMPLETED'
  where actor_id = v_uid
    and operation = 'create_booking'
    and request_key = v_request_key;

  return v_response;
end;
$$;

create or replace function public.work_hire_get_booking(p_booking_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_json jsonb;
  v_worker uuid;
begin
  if auth.uid() is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  v_json := public._work_hire_booking_json(p_booking_id);
  if v_json is null then
    return null;
  end if;
  v_worker := (v_json->>'worker_profile_id')::uuid;
  if v_worker is not null then
    perform pg_advisory_xact_lock(
      hashtextextended('work_hire_slots:' || v_worker::text, 0)
    );
    perform public._work_hire_expire_for_worker(v_worker);
    v_json := public._work_hire_booking_json(p_booking_id);
  end if;
  return v_json;
end;
$$;

create or replace function public.work_hire_expire_due_bookings()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  return public._work_hire_expire_due_all();
end;
$$;

-- ----------------------------------------------------------------------------
-- 9. Lifecycle action RPC (authoritative state machine)
-- ----------------------------------------------------------------------------
-- p_action: ACCEPT | REJECT | CANCEL | START | MARK_WORK_DONE |
--           CONFIRM_WORK | OPEN_DISPUTE
-- Optimistic concurrency: pass p_expected_version to reject stale screens.
create or replace function public.work_hire_booking_action(
  p_booking_id uuid,
  p_action text,
  p_reason text default null,
  p_request_key text default null,
  p_expected_version integer default null,
  p_dispute_category text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_action text := upper(btrim(coalesce(p_action, '')));
  v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 1000), '');
  v_category text := upper(btrim(coalesce(p_dispute_category, 'OTHER')));
  v_request_key text := coalesce(
    nullif(btrim(coalesce(p_request_key, '')), ''),
    gen_random_uuid()::text
  );
  v_hash text;
  v_op text;
  v_idem public.work_idempotency%rowtype;
  v_booking public.work_bookings%rowtype;
  v_worker_id uuid;
  v_worker public.worker_profiles%rowtype;
  v_adv public.work_payment_obligations%rowtype;
  v_dispute_id uuid;
  v_actor_type text;
  v_new_status text;
  v_reason_code text;
  v_response jsonb;
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  if p_booking_id is null then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;
  if char_length(v_request_key) not between 8 and 128 then
    raise exception 'A valid request key is required.' using errcode = 'WH422';
  end if;
  if v_action not in (
    'ACCEPT', 'REJECT', 'CANCEL', 'START', 'MARK_WORK_DONE',
    'CONFIRM_WORK', 'OPEN_DISPUTE'
  ) then
    raise exception 'Unsupported booking action.' using errcode = 'WH422';
  end if;
  if v_reason is not null then
    v_reason := left(v_reason, 1000);
  end if;
  if v_category not in ('NO_SHOW', 'QUALITY', 'PAYMENT', 'CANCELLATION', 'SAFETY', 'OTHER') then
    raise exception 'Choose a valid dispute category.' using errcode = 'WH422';
  end if;

  v_op := 'booking_action:' || v_action || ':' || p_booking_id::text;
  v_hash := md5(concat_ws(
    '|', p_booking_id::text, v_action, coalesce(v_reason, ''),
    coalesce(p_expected_version::text, ''), v_category
  ));

  insert into public.work_idempotency (
    actor_id, operation, request_key, request_hash
  ) values (
    v_uid, v_op, v_request_key, v_hash
  )
  on conflict (actor_id, operation, request_key) do nothing;

  select * into v_idem
  from public.work_idempotency
  where actor_id = v_uid
    and operation = v_op
    and request_key = v_request_key
  for update;

  if v_idem.request_hash <> v_hash then
    raise exception 'This request key was already used with different action details.'
      using errcode = 'WH409';
  end if;
  if v_idem.status = 'COMPLETED' and v_idem.response is not null then
    return v_idem.response;
  end if;

  select worker_profile_id into v_worker_id
  from public.work_bookings
  where id = p_booking_id;
  if not found then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('work_hire_slots:' || v_worker_id::text, 0)
  );
  perform set_config('work_hire.phase3_write', 'on', true);
  perform public._work_hire_expire_for_worker(v_worker_id);

  select * into v_booking
  from public.work_bookings
  where id = p_booking_id
  for update;
  if not found then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;

  if v_uid = v_booking.customer_id then
    v_actor_type := 'customer';
  elsif v_uid = v_booking.worker_user_id then
    v_actor_type := 'worker';
  else
    raise exception 'You are not allowed to act on this booking.'
      using errcode = 'WH403';
  end if;

  if v_booking.engine_version <> 'phase3' then
    raise exception 'This action is only available for advance-paid Work Hire bookings.'
      using errcode = 'WH422';
  end if;
  if p_expected_version is not null and p_expected_version <> v_booking.version then
    raise exception 'This booking changed. Refresh and try again.'
      using errcode = 'WH409';
  end if;

  if v_action = 'ACCEPT' then
    if v_actor_type <> 'worker' then
      raise exception 'Only the assigned worker can accept this booking.'
        using errcode = 'WH403';
    end if;
    if v_booking.status <> 'AWAITING_WORKER' then
      raise exception 'Only a paid request awaiting worker acceptance can be accepted.'
        using errcode = 'WH422';
    end if;
    if v_booking.acceptance_expires_at is not null
       and v_booking.acceptance_expires_at <= now() then
      raise exception 'The worker acceptance deadline has passed.'
        using errcode = 'WH409';
    end if;
    select * into v_worker
    from public.worker_profiles
    where id = v_booking.worker_profile_id;
    if not found or v_worker.verification_status <> 'APPROVED' then
      raise exception 'Only an approved worker can accept this booking.'
        using errcode = 'WH422';
    end if;
    select * into v_adv
    from public.work_payment_obligations
    where booking_id = p_booking_id and purpose = 'ADVANCE';
    if not found or v_adv.status <> 'CAPTURED' or v_adv.captured_paise <= 0 then
      raise exception 'The advance payment must be captured before the worker can accept.'
        using errcode = 'WH409';
    end if;
    if not exists (
      select 1 from public.work_active_reservations
      where booking_id = p_booking_id
    ) then
      raise exception 'The slot reservation is no longer active.'
        using errcode = 'WH409';
    end if;

    v_new_status := 'CONFIRMED';
    v_reason_code := 'WORKER_ACCEPTED';
    update public.work_bookings
    set status = v_new_status,
        version = version + 1
    where id = p_booking_id;
    update public.work_active_reservations
    set expires_at = ends_at, updated_at = now()
    where booking_id = p_booking_id;
    perform public._work_hire_record_history(
      p_booking_id, v_booking.status, v_new_status, 'worker', v_uid,
      v_reason_code, null, v_request_key
    );
    perform public._work_hire_notify(
      v_booking.customer_id, p_booking_id, 'booking_confirmed',
      'notify:' || p_booking_id::text || ':confirmed',
      jsonb_build_object(
        'booking_reference', p_booking_id,
        'status', v_new_status
      )
    );

  elsif v_action = 'REJECT' then
    if v_actor_type <> 'worker' then
      raise exception 'Only the assigned worker can reject this booking.'
        using errcode = 'WH403';
    end if;
    if v_booking.status <> 'AWAITING_WORKER' then
      raise exception 'Only a paid request awaiting worker acceptance can be rejected.'
        using errcode = 'WH422';
    end if;
    if v_reason is null or char_length(v_reason) < 3 then
      raise exception 'Enter a reason for rejecting this request (at least 3 characters).'
        using errcode = 'WH422';
    end if;
    perform public._work_hire_cancel_booking_locked(
      p_booking_id, 'CANCELLED', 'WORKER_REJECTED', v_reason,
      'worker', v_uid, v_request_key
    );

  elsif v_action = 'CANCEL' then
    if v_actor_type = 'customer' then
      if v_booking.status not in ('PENDING_ADVANCE', 'AWAITING_WORKER', 'CONFIRMED') then
        raise exception 'This booking can no longer be cancelled. Open a dispute for support.'
          using errcode = 'WH422';
      end if;
      v_reason_code := 'CUSTOMER_CANCELLED';
      v_reason := coalesce(v_reason, 'Cancelled by customer.');
    else
      if v_booking.status not in ('AWAITING_WORKER', 'CONFIRMED') then
        raise exception 'This booking can no longer be cancelled. Open a dispute for support.'
          using errcode = 'WH422';
      end if;
      if v_reason is null or char_length(v_reason) < 3 then
        raise exception 'Enter a reason for cancelling this booking (at least 3 characters).'
          using errcode = 'WH422';
      end if;
      v_reason_code := 'WORKER_CANCELLED';
    end if;
    perform public._work_hire_cancel_booking_locked(
      p_booking_id, 'CANCELLED', v_reason_code, v_reason,
      v_actor_type, v_uid, v_request_key
    );

  elsif v_action = 'START' then
    if v_actor_type <> 'worker' then
      raise exception 'Only the assigned worker can start this booking.'
        using errcode = 'WH403';
    end if;
    if v_booking.status <> 'CONFIRMED' then
      raise exception 'Only a confirmed booking can be started.'
        using errcode = 'WH422';
    end if;
    if v_booking.ends_at is not null and v_booking.ends_at <= now() then
      raise exception 'The booked time slot has already ended.'
        using errcode = 'WH422';
    end if;
    v_new_status := 'IN_PROGRESS';
    v_reason_code := 'WORK_STARTED';
    update public.work_bookings
    set status = v_new_status,
        version = version + 1
    where id = p_booking_id;
    perform public._work_hire_record_history(
      p_booking_id, v_booking.status, v_new_status, 'worker', v_uid,
      v_reason_code, null, v_request_key
    );
    perform public._work_hire_notify(
      v_booking.customer_id, p_booking_id, 'work_started',
      'notify:' || p_booking_id::text || ':in_progress',
      jsonb_build_object(
        'booking_reference', p_booking_id,
        'status', v_new_status
      )
    );

  elsif v_action = 'MARK_WORK_DONE' then
    if v_actor_type <> 'worker' then
      raise exception 'Only the assigned worker can mark work done.'
        using errcode = 'WH403';
    end if;
    if v_booking.status <> 'IN_PROGRESS' then
      raise exception 'Only work that is in progress can be marked done.'
        using errcode = 'WH422';
    end if;
    v_new_status := 'WORK_DONE';
    v_reason_code := 'WORK_MARKED_DONE';
    update public.work_bookings
    set status = v_new_status,
        version = version + 1
    where id = p_booking_id;
    perform public._work_hire_record_history(
      p_booking_id, v_booking.status, v_new_status, 'worker', v_uid,
      v_reason_code, null, v_request_key
    );
    perform public._work_hire_notify(
      v_booking.customer_id, p_booking_id, 'work_done_confirmation_needed',
      'notify:' || p_booking_id::text || ':work_done',
      jsonb_build_object(
        'booking_reference', p_booking_id,
        'status', v_new_status
      )
    );

  elsif v_action = 'CONFIRM_WORK' then
    if v_actor_type <> 'customer' then
      raise exception 'Only the customer can confirm completed work.'
        using errcode = 'WH403';
    end if;
    if v_booking.status <> 'WORK_DONE' then
      raise exception 'Only work marked done by the worker can be confirmed.'
        using errcode = 'WH422';
    end if;
    if coalesce(v_booking.balance_paise, 0) > 0 then
      v_new_status := 'BALANCE_DUE';
      v_reason_code := 'WORK_CONFIRMED_BALANCE_DUE';
      update public.work_bookings
      set status = v_new_status,
          version = version + 1
      where id = p_booking_id;
      perform public._work_hire_notify(
        v_booking.customer_id, p_booking_id, 'balance_due',
        'notify:' || p_booking_id::text || ':balance_due',
        jsonb_build_object(
          'booking_reference', p_booking_id,
          'status', v_new_status
        )
      );
      perform public._work_hire_notify(
        v_booking.worker_user_id, p_booking_id, 'work_confirmed',
        'notify:' || p_booking_id::text || ':work_confirmed',
        jsonb_build_object(
          'booking_reference', p_booking_id,
          'status', v_new_status
        )
      );
    else
      v_new_status := 'COMPLETED';
      v_reason_code := 'WORK_CONFIRMED_COMPLETED';
      update public.work_bookings
      set status = v_new_status,
          completed_at = now(),
          version = version + 1
      where id = p_booking_id;
      perform public._work_hire_release_reservation(
        p_booking_id, v_booking.worker_profile_id, v_booking.slot_id
      );
      perform public._work_hire_notify(
        v_booking.customer_id, p_booking_id, 'booking_completed',
        'notify:' || p_booking_id::text || ':completed',
        jsonb_build_object(
          'booking_reference', p_booking_id,
          'status', v_new_status
        )
      );
      perform public._work_hire_notify(
        v_booking.worker_user_id, p_booking_id, 'booking_completed_worker',
        'notify:' || p_booking_id::text || ':completed_worker',
        jsonb_build_object(
          'booking_reference', p_booking_id,
          'status', v_new_status
        )
      );
    end if;
    perform public._work_hire_record_history(
      p_booking_id, v_booking.status, v_new_status, 'customer', v_uid,
      v_reason_code, null, v_request_key
    );

  elsif v_action = 'OPEN_DISPUTE' then
    if v_booking.status not in (
      'CONFIRMED', 'IN_PROGRESS', 'WORK_DONE', 'BALANCE_DUE', 'DISPUTED'
    ) then
      raise exception 'A dispute cannot be opened for this booking status.'
        using errcode = 'WH422';
    end if;
    if v_booking.status = 'DISPUTED' or exists (
      select 1 from public.work_booking_disputes
      where booking_id = p_booking_id and status in ('OPEN', 'UNDER_REVIEW')
    ) then
      raise exception 'A dispute is already open for this booking.'
        using errcode = 'WH409';
    end if;
    if v_reason is null or char_length(v_reason) < 5 then
      raise exception 'Describe the issue (at least 5 characters).'
        using errcode = 'WH422';
    end if;
    insert into public.work_booking_disputes (
      booking_id, opened_by, category, details, status, previous_status
    ) values (
      p_booking_id, v_uid, v_category, v_reason, 'OPEN', v_booking.status
    )
    returning id into v_dispute_id;
    v_new_status := 'DISPUTED';
    v_reason_code := 'DISPUTE_OPENED';
    update public.work_bookings
    set status = v_new_status,
        version = version + 1
    where id = p_booking_id;
    perform public._work_hire_record_history(
      p_booking_id, v_booking.status, v_new_status, v_actor_type, v_uid,
      v_reason_code, v_reason, v_request_key
    );
    perform public._work_hire_notify(
      case when v_actor_type = 'customer'
        then v_booking.worker_user_id else v_booking.customer_id end,
      p_booking_id,
      'dispute_opened',
      'notify:' || p_booking_id::text || ':disputed:' || v_dispute_id::text,
      jsonb_build_object(
        'booking_reference', p_booking_id,
        'status', v_new_status,
        'dispute_id', v_dispute_id,
        'category', v_category
      )
    );
  end if;

  v_response := public._work_hire_booking_json(p_booking_id);
  update public.work_idempotency
  set response = v_response,
      status = 'COMPLETED'
  where actor_id = v_uid
    and operation = v_op
    and request_key = v_request_key;

  return v_response;
end;
$$;

-- ----------------------------------------------------------------------------
-- 10. Test-only fake gateway order + confirmation RPCs (NO live payments)
-- ----------------------------------------------------------------------------
create or replace function public.work_hire_create_payment_order(
  p_booking_id uuid,
  p_purpose text,
  p_request_key text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_purpose text := upper(btrim(coalesce(p_purpose, '')));
  v_request_key text := btrim(coalesce(p_request_key, ''));
  v_op text;
  v_hash text;
  v_idem public.work_idempotency%rowtype;
  v_worker_id uuid;
  v_booking public.work_bookings%rowtype;
  v_ob public.work_payment_obligations%rowtype;
  v_attempt public.work_payment_attempts%rowtype;
  v_attempt_id uuid;
  v_order_id text;
  v_response jsonb;
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  if p_booking_id is null then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;
  if v_purpose not in ('ADVANCE', 'BALANCE') then
    raise exception 'Choose a valid payment purpose.' using errcode = 'WH422';
  end if;
  if char_length(v_request_key) not between 8 and 128 then
    raise exception 'A valid request key is required.' using errcode = 'WH422';
  end if;

  v_op := 'payment_order:' || v_purpose || ':' || p_booking_id::text;
  v_hash := md5(concat_ws('|', p_booking_id::text, v_purpose));

  insert into public.work_idempotency (
    actor_id, operation, request_key, request_hash
  ) values (
    v_uid, v_op, v_request_key, v_hash
  )
  on conflict (actor_id, operation, request_key) do nothing;

  select * into v_idem
  from public.work_idempotency
  where actor_id = v_uid and operation = v_op and request_key = v_request_key
  for update;
  if v_idem.request_hash <> v_hash then
    raise exception 'This request key was already used with different payment details.'
      using errcode = 'WH409';
  end if;
  if v_idem.status = 'COMPLETED' and v_idem.response is not null then
    return v_idem.response;
  end if;

  select worker_profile_id into v_worker_id
  from public.work_bookings where id = p_booking_id;
  if not found then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('work_hire_slots:' || v_worker_id::text, 0)
  );
  perform set_config('work_hire.phase3_write', 'on', true);
  perform public._work_hire_expire_for_worker(v_worker_id);

  select * into v_booking
  from public.work_bookings
  where id = p_booking_id
  for update;
  if not found then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;
  if v_booking.customer_id <> v_uid then
    raise exception 'Only the customer can pay for this booking.'
      using errcode = 'WH403';
  end if;
  if v_booking.engine_version <> 'phase3' then
    raise exception 'Online advance payment is not available for this booking.'
      using errcode = 'WH422';
  end if;

  if v_purpose = 'ADVANCE' then
    if v_booking.status = 'AWAITING_WORKER' or v_booking.status = 'CONFIRMED'
       or v_booking.status = 'IN_PROGRESS' or v_booking.status = 'WORK_DONE'
       or v_booking.status = 'BALANCE_DUE' or v_booking.status = 'COMPLETED' then
      raise exception 'The advance has already been received for this booking.'
        using errcode = 'WH409';
    end if;
    if v_booking.status <> 'PENDING_ADVANCE'
       or v_booking.hold_expires_at is null
       or v_booking.hold_expires_at <= now() then
      raise exception 'The advance hold is no longer active. Reserve the slot again.'
        using errcode = 'WH409';
    end if;
  else
    if v_booking.status <> 'BALANCE_DUE' then
      raise exception 'The remaining balance can only be paid after work confirmation.'
        using errcode = 'WH409';
    end if;
  end if;

  select * into v_ob
  from public.work_payment_obligations
  where booking_id = p_booking_id and purpose = v_purpose
  for update;
  if not found then
    raise exception 'No payment is due for this booking.' using errcode = 'WH422';
  end if;
  if v_ob.status = 'CAPTURED' or v_ob.status = 'REFUND_PENDING'
     or v_ob.status = 'REFUNDED' then
    raise exception 'This payment has already been recorded.'
      using errcode = 'WH409';
  end if;
  if v_ob.status <> 'PENDING' then
    raise exception 'No payment is due for this booking.' using errcode = 'WH409';
  end if;

  -- Reuse the active local attempt after a refresh/lost callback.
  select * into v_attempt
  from public.work_payment_attempts
  where booking_id = p_booking_id
    and purpose = v_purpose
    and status in ('CREATED', 'PENDING_VERIFICATION')
  order by created_at desc
  limit 1
  for update;
  if not found then
    v_attempt_id := gen_random_uuid();
    v_order_id := 'fake_order_' || replace(v_attempt_id::text, '-', '');
    insert into public.work_payment_attempts (
      id, booking_id, purpose, amount_paise, currency, provider,
      provider_order_id, operation_key, status
    ) values (
      v_attempt_id, p_booking_id, v_purpose, v_ob.required_paise, 'INR',
      'fake', v_order_id, gen_random_uuid()::text, 'CREATED'
    )
    returning * into v_attempt;
  end if;

  v_response := jsonb_build_object(
    'attempt_id', v_attempt.id,
    'booking_id', p_booking_id,
    'purpose', v_purpose,
    'gateway_order_id', v_attempt.provider_order_id,
    'gateway_key_id', 'fake_test_key',
    'amount_paise', v_attempt.amount_paise,
    'currency', v_attempt.currency,
    'status', v_attempt.status,
    'provider', 'fake',
    'test_mode', true,
    'booking_status', v_booking.status
  );

  update public.work_idempotency
  set response = v_response, status = 'COMPLETED'
  where actor_id = v_uid and operation = v_op and request_key = v_request_key;

  return v_response;
end;
$$;

create or replace function public.work_hire_confirm_fake_payment(
  p_booking_id uuid,
  p_attempt_id uuid,
  p_outcome text,
  p_request_key text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_outcome text := upper(btrim(coalesce(p_outcome, '')));
  v_request_key text := btrim(coalesce(p_request_key, ''));
  v_op text;
  v_hash text;
  v_idem public.work_idempotency%rowtype;
  v_worker_id uuid;
  v_booking public.work_bookings%rowtype;
  v_attempt public.work_payment_attempts%rowtype;
  v_ob public.work_payment_obligations%rowtype;
  v_pay_id text;
  v_capture_valid boolean := false;
  v_attempt_status text;
  v_response jsonb;
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  if p_booking_id is null or p_attempt_id is null then
    raise exception 'Payment attempt not found.' using errcode = 'WH404';
  end if;
  if v_outcome not in ('SUCCESS', 'PENDING', 'FAILURE') then
    raise exception 'Choose a valid fake payment outcome.' using errcode = 'WH422';
  end if;
  if char_length(v_request_key) not between 8 and 128 then
    raise exception 'A valid request key is required.' using errcode = 'WH422';
  end if;

  v_op := 'confirm_fake_payment:' || p_booking_id::text || ':' || p_attempt_id::text;
  v_hash := md5(concat_ws('|', p_booking_id::text, p_attempt_id::text, v_outcome));

  insert into public.work_idempotency (
    actor_id, operation, request_key, request_hash
  ) values (
    v_uid, v_op, v_request_key, v_hash
  )
  on conflict (actor_id, operation, request_key) do nothing;

  select * into v_idem
  from public.work_idempotency
  where actor_id = v_uid and operation = v_op and request_key = v_request_key
  for update;
  if v_idem.request_hash <> v_hash then
    raise exception 'This request key was already used with a different payment result.'
      using errcode = 'WH409';
  end if;
  if v_idem.status = 'COMPLETED' and v_idem.response is not null then
    return v_idem.response;
  end if;

  select worker_profile_id into v_worker_id
  from public.work_bookings where id = p_booking_id;
  if not found then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;

  perform pg_advisory_xact_lock(
    hashtextextended('work_hire_slots:' || v_worker_id::text, 0)
  );
  perform set_config('work_hire.phase3_write', 'on', true);
  perform public._work_hire_expire_for_worker(v_worker_id);

  select * into v_booking
  from public.work_bookings
  where id = p_booking_id
  for update;
  if not found then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;
  if v_booking.customer_id <> v_uid then
    raise exception 'Only the customer can verify payment for this booking.'
      using errcode = 'WH403';
  end if;
  if v_booking.engine_version <> 'phase3' then
    raise exception 'Online payment is not available for this booking.'
      using errcode = 'WH422';
  end if;

  select * into v_attempt
  from public.work_payment_attempts
  where id = p_attempt_id and booking_id = p_booking_id
  for update;
  if not found then
    raise exception 'Payment attempt not found.' using errcode = 'WH404';
  end if;
  if v_attempt.provider <> 'fake' then
    raise exception 'Only test-gateway payment attempts are supported in Phase 3.'
      using errcode = 'WH422';
  end if;

  select * into v_ob
  from public.work_payment_obligations
  where booking_id = p_booking_id and purpose = v_attempt.purpose
  for update;
  if not found or v_attempt.amount_paise <> v_ob.required_paise
     or v_attempt.currency <> 'INR' then
    raise exception 'Payment attempt does not match the booking obligation.'
      using errcode = 'WH422';
  end if;

  -- Repeated verification of an already-processed attempt has no extra effect.
  if v_attempt.status in ('CAPTURED', 'LATE_UNRECONCILED') then
    v_attempt_status := v_attempt.status;
    v_response := public._work_hire_booking_json(p_booking_id);
    v_response := jsonb_set(
      v_response, '{payment_result}',
      jsonb_build_object(
        'attempt_id', v_attempt.id,
        'attempt_status', v_attempt_status,
        'purpose', v_attempt.purpose
      )
    );
    update public.work_idempotency
    set response = v_response, status = 'COMPLETED'
    where actor_id = v_uid and operation = v_op and request_key = v_request_key;
    return v_response;
  end if;

  if v_attempt.status in ('FAILED', 'CANCELLED') then
    raise exception 'This payment attempt is no longer active. Start a new test payment.'
      using errcode = 'WH409';
  end if;

  if v_outcome = 'PENDING' then
    update public.work_payment_attempts
    set status = 'PENDING_VERIFICATION', updated_at = now()
    where id = v_attempt.id;
    v_attempt_status := 'PENDING_VERIFICATION';

  elsif v_outcome = 'FAILURE' then
    update public.work_payment_attempts
    set status = 'FAILED', updated_at = now()
    where id = v_attempt.id;
    v_attempt_status := 'FAILED';

  else
    -- SUCCESS: server verifies the attempt against the booking's current state
    -- and only then captures. Never trusts a client "success" callback alone.
    if v_attempt.purpose = 'ADVANCE' then
      v_capture_valid := (
        v_booking.status = 'PENDING_ADVANCE'
        and v_booking.hold_expires_at is not null
        and v_booking.hold_expires_at > now()
        and v_ob.status = 'PENDING'
        and exists (
          select 1 from public.work_active_reservations ar
          join public.worker_slots sl on sl.id = ar.slot_id
          where ar.booking_id = p_booking_id
            and sl.reservation_state = 'RESERVED'
        )
      );
    elsif v_attempt.purpose = 'BALANCE' then
      v_capture_valid := (
        v_booking.status = 'BALANCE_DUE'
        and v_ob.status = 'PENDING'
      );
    end if;

    v_pay_id := 'fake_pay_' || replace(v_attempt.id::text, '-', '');

    if v_capture_valid then
      update public.work_payment_attempts
      set status = 'CAPTURED',
          provider_payment_id = v_pay_id,
          updated_at = now()
      where id = v_attempt.id;
      v_attempt_status := 'CAPTURED';
      update public.work_payment_obligations
      set captured_paise = required_paise,
          captured_payment_attempt_id = v_attempt.id,
          status = 'CAPTURED',
          updated_at = now()
      where id = v_ob.id;

      if v_attempt.purpose = 'ADVANCE' then
        update public.work_bookings
        set status = 'AWAITING_WORKER',
            acceptance_expires_at = now() + interval '30 minutes',
            version = version + 1
        where id = p_booking_id;
        update public.work_active_reservations
        set expires_at = ends_at, updated_at = now()
        where booking_id = p_booking_id;
        perform public._work_hire_record_history(
          p_booking_id, 'PENDING_ADVANCE', 'AWAITING_WORKER',
          'gateway', null, 'ADVANCE_CAPTURED_FAKE', null, v_request_key
        );
        perform public._work_hire_notify(
          v_booking.customer_id, p_booking_id, 'advance_received',
          'notify:' || p_booking_id::text || ':advance_received',
          jsonb_build_object(
            'booking_reference', p_booking_id,
            'status', 'AWAITING_WORKER'
          )
        );
        perform public._work_hire_notify(
          v_booking.worker_user_id, p_booking_id, 'new_booking_request',
          'notify:' || p_booking_id::text || ':new_request',
          jsonb_build_object(
            'booking_reference', p_booking_id,
            'status', 'AWAITING_WORKER'
          )
        );
      else
        update public.work_bookings
        set status = 'COMPLETED',
            completed_at = now(),
            version = version + 1
        where id = p_booking_id;
        perform public._work_hire_release_reservation(
          p_booking_id, v_booking.worker_profile_id, v_booking.slot_id
        );
        perform public._work_hire_record_history(
          p_booking_id, 'BALANCE_DUE', 'COMPLETED',
          'gateway', null, 'BALANCE_CAPTURED_FAKE', null, v_request_key
        );
        perform public._work_hire_notify(
          v_booking.customer_id, p_booking_id, 'booking_completed',
          'notify:' || p_booking_id::text || ':balance_completed',
          jsonb_build_object(
            'booking_reference', p_booking_id,
            'status', 'COMPLETED'
          )
        );
        perform public._work_hire_notify(
          v_booking.worker_user_id, p_booking_id, 'booking_completed_worker',
          'notify:' || p_booking_id::text || ':balance_completed_worker',
          jsonb_build_object(
            'booking_reference', p_booking_id,
            'status', 'COMPLETED'
          )
        );
      end if;
    else
      -- Capture arrived after expiry/cancellation or outside the allowed state:
      -- never resurrect the booking. Record the money as a reconciliation
      -- exception and request a full refund under the test policy.
      update public.work_payment_attempts
      set status = 'LATE_UNRECONCILED',
          provider_payment_id = v_pay_id,
          updated_at = now()
      where id = v_attempt.id;
      v_attempt_status := 'LATE_UNRECONCILED';
      update public.work_payment_obligations
      set captured_paise = required_paise,
          captured_payment_attempt_id = v_attempt.id,
          status = 'CAPTURED',
          updated_at = now()
      where id = v_ob.id;
      perform public._work_hire_obligate_refund(
        p_booking_id,
        v_attempt.id,
        v_ob.required_paise,
        'LATE_CAPTURE',
        'refund:' || p_booking_id::text || ':LATE_CAPTURE:' || v_attempt.id::text
      );
      perform public._work_hire_record_history(
        p_booking_id, v_booking.status, v_booking.status,
        'gateway', null, 'LATE_CAPTURE_UNRECONCILED',
        'Payment captured after the booking was no longer eligible; refund requested.',
        v_request_key
      );
      perform public._work_hire_notify(
        v_booking.customer_id, p_booking_id, 'late_capture_refund_requested',
        'notify:' || p_booking_id::text || ':late_capture:' || v_attempt.id::text,
        jsonb_build_object(
          'booking_reference', p_booking_id,
          'status', v_booking.status,
          'attempt_id', v_attempt.id,
          'refund_status', 'REQUESTED'
        )
      );
    end if;
  end if;

  v_response := public._work_hire_booking_json(p_booking_id);
  v_response := jsonb_set(
    v_response, '{payment_result}',
    jsonb_build_object(
      'attempt_id', v_attempt.id,
      'attempt_status', v_attempt_status,
      'purpose', v_ob.purpose
    )
  );

  update public.work_idempotency
  set response = v_response, status = 'COMPLETED'
  where actor_id = v_uid and operation = v_op and request_key = v_request_key;

  return v_response;
end;
$$;

-- ----------------------------------------------------------------------------
-- 11. Privileged admin dispute resolution placeholder (Phase 5 expands UI)
-- ----------------------------------------------------------------------------
create or replace function public.work_hire_resolve_dispute(
  p_dispute_id uuid,
  p_outcome text,
  p_resolution text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_outcome text := upper(btrim(coalesce(p_outcome, '')));
  v_resolution text := nullif(left(btrim(coalesce(p_resolution, '')), 1000), '');
  v_booking_id uuid;
  v_worker_id uuid;
  v_dispute public.work_booking_disputes%rowtype;
  v_booking public.work_bookings%rowtype;
  v_balance public.work_payment_obligations%rowtype;
  v_response jsonb;
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  if not public.is_admin() then
    raise exception 'Only an administrator can resolve disputes.'
      using errcode = '42501';
  end if;
  if p_dispute_id is null then
    raise exception 'Dispute not found.' using errcode = 'WH404';
  end if;
  if v_outcome not in ('CANCEL', 'COMPLETE') then
    raise exception 'Choose a valid dispute resolution outcome.'
      using errcode = 'WH422';
  end if;
  if v_resolution is null or char_length(v_resolution) < 5 then
    raise exception 'Enter a resolution note (at least 5 characters).'
      using errcode = 'WH422';
  end if;

  select booking_id into v_booking_id
  from public.work_booking_disputes
  where id = p_dispute_id;
  if not found then
    raise exception 'Dispute not found.' using errcode = 'WH404';
  end if;

  select worker_profile_id into v_worker_id
  from public.work_bookings
  where id = v_booking_id;

  perform pg_advisory_xact_lock(
    hashtextextended('work_hire_slots:' || v_worker_id::text, 0)
  );
  perform set_config('work_hire.phase3_write', 'on', true);

  select * into v_booking
  from public.work_bookings
  where id = v_booking_id
  for update;
  if not found then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;

  select * into v_dispute
  from public.work_booking_disputes
  where id = p_dispute_id
  for update;
  if v_dispute.status not in ('OPEN', 'UNDER_REVIEW') then
    raise exception 'This dispute has already been resolved.' using errcode = 'WH409';
  end if;
  if v_booking.status <> 'DISPUTED' then
    raise exception 'Only a disputed booking can be resolved.' using errcode = 'WH409';
  end if;

  if v_outcome = 'CANCEL' then
    perform public._work_hire_cancel_booking_locked(
      v_booking_id, 'CANCELLED', 'DISPUTE_RESOLVED_CANCELLED',
      v_resolution, 'admin', v_uid, null
    );
  else
    select * into v_balance
    from public.work_payment_obligations
    where booking_id = v_booking_id and purpose = 'BALANCE'
    for update;
    if found and v_balance.status not in ('CAPTURED', 'WAIVED') then
      raise exception 'The remaining balance must be captured or waived before completing.'
        using errcode = 'WH409';
    end if;
    update public.work_bookings
    set status = 'COMPLETED',
        completed_at = now(),
        version = version + 1
    where id = v_booking_id;
    perform public._work_hire_release_reservation(
      v_booking_id, v_booking.worker_profile_id, v_booking.slot_id
    );
    perform public._work_hire_record_history(
      v_booking_id, 'DISPUTED', 'COMPLETED', 'admin', v_uid,
      'DISPUTE_RESOLVED_COMPLETED', v_resolution, null
    );
  end if;

  update public.work_booking_disputes
  set status = 'RESOLVED',
      resolution = v_resolution,
      resolved_by = v_uid,
      resolved_at = now(),
      updated_at = now()
  where id = p_dispute_id;

  perform public._work_hire_record_history(
    v_booking_id, 'DISPUTED', 'DISPUTED', 'admin', v_uid,
    'DISPUTE_RESOLVED', v_resolution, null
  );
  perform public._work_hire_notify(
    v_booking.customer_id, v_booking_id, 'dispute_resolved',
    'notify:' || v_booking_id::text || ':dispute_resolved:' || p_dispute_id::text,
    jsonb_build_object(
      'booking_reference', v_booking_id,
      'dispute_id', p_dispute_id,
      'outcome', v_outcome
    )
  );
  perform public._work_hire_notify(
    v_booking.worker_user_id, v_booking_id, 'dispute_resolved_worker',
    'notify:' || v_booking_id::text || ':dispute_resolved_worker:' || p_dispute_id::text,
    jsonb_build_object(
      'booking_reference', v_booking_id,
      'dispute_id', p_dispute_id,
      'outcome', v_outcome
    )
  );

  v_response := public._work_hire_booking_json(v_booking_id);
  return v_response;
end;
$$;

-- ----------------------------------------------------------------------------
-- 12. Referential integrity, RLS, grants
-- ----------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'work_bookings_quote_fk'
      and conrelid = 'public.work_bookings'::regclass
  ) then
    alter table public.work_bookings
      add constraint work_bookings_quote_fk
      foreign key (quote_id) references public.work_booking_quotes(id)
      on delete restrict;
  end if;
end;
$$;

create index if not exists idx_work_bookings_quote
  on public.work_bookings (quote_id);

alter table public.work_booking_quotes enable row level security;
alter table public.work_booking_private_details enable row level security;
alter table public.work_active_reservations enable row level security;
alter table public.work_booking_status_history enable row level security;
alter table public.work_payment_attempts enable row level security;
alter table public.work_payment_obligations enable row level security;
alter table public.work_refund_obligations enable row level security;
alter table public.work_booking_disputes enable row level security;
alter table public.work_booking_notifications enable row level security;
alter table public.work_idempotency enable row level security;

-- No direct API table access to the new Phase 3 tables: every read/write goes
-- through the SECURITY DEFINER RPCs and their role-safe projection/guards.
revoke all on table public.work_booking_quotes from public, anon, authenticated;
revoke all on table public.work_booking_private_details from public, anon, authenticated;
revoke all on table public.work_active_reservations from public, anon, authenticated;
revoke all on table public.work_booking_status_history from public, anon, authenticated;
revoke all on table public.work_payment_attempts from public, anon, authenticated;
revoke all on table public.work_payment_obligations from public, anon, authenticated;
revoke all on table public.work_refund_obligations from public, anon, authenticated;
revoke all on table public.work_booking_disputes from public, anon, authenticated;
revoke all on table public.work_booking_notifications from public, anon, authenticated;
revoke all on table public.work_idempotency from public, anon, authenticated;

-- Explicit execute grants: authenticated only, never anon/PUBLIC.
revoke all on function public.work_hire_preview_quote(uuid, uuid, uuid)
  from public, anon, authenticated;
revoke all on function public.work_hire_create_booking(uuid, uuid, uuid, bigint, text, text, text, text, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_get_booking(uuid)
  from public, anon, authenticated;
revoke all on function public.work_hire_expire_due_bookings()
  from public, anon, authenticated;
revoke all on function public.work_hire_booking_action(uuid, text, text, text, integer, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_create_payment_order(uuid, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_confirm_fake_payment(uuid, uuid, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_resolve_dispute(uuid, text, text)
  from public, anon, authenticated;

grant execute on function public.work_hire_preview_quote(uuid, uuid, uuid)
  to authenticated;
grant execute on function public.work_hire_create_booking(uuid, uuid, uuid, bigint, text, text, text, text, text, text)
  to authenticated;
grant execute on function public.work_hire_get_booking(uuid)
  to authenticated;
grant execute on function public.work_hire_expire_due_bookings()
  to authenticated;
grant execute on function public.work_hire_booking_action(uuid, text, text, text, integer, text)
  to authenticated;
grant execute on function public.work_hire_create_payment_order(uuid, text, text)
  to authenticated;
grant execute on function public.work_hire_confirm_fake_payment(uuid, uuid, text, text)
  to authenticated;
grant execute on function public.work_hire_resolve_dispute(uuid, text, text)
  to authenticated;

commit;

-- ============================================================================
-- READ-ONLY POST-CHECK (optional; run manually after applying)
-- ============================================================================
-- select table_name from information_schema.tables
--  where table_schema = 'public'
--    and table_name in (
--      'work_booking_quotes', 'work_booking_private_details',
--      'work_active_reservations', 'work_booking_status_history',
--      'work_payment_attempts', 'work_payment_obligations',
--      'work_refund_obligations', 'work_booking_disputes',
--      'work_booking_notifications', 'work_idempotency');
-- select proname, proacl from pg_proc
--  where pronamespace = 'public'::regnamespace
--    and proname like 'work_hire_%'
--  order by proname;
-- select tablename, rowsecurity from pg_tables
--  where schemaname = 'public'
--    and tablename like 'work_%'
--  order by tablename;
-- ============================================================================

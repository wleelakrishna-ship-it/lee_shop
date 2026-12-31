-- ============================================================================
-- Lee_shop - Work Hire Phase 4 (Test-mode payments, verification, refunds)
--
-- PREREQUISITE: run work_hire_setup.sql, work_hire_phase2_setup.sql and
-- work_hire_phase3_setup.sql first. THIS SCRIPT IS WRITTEN BUT NOT APPLIED.
-- Do not run against production without owner approval and a backup.
--
-- WHAT THIS SCRIPT ADDS (additive; legacy and Phase 3 fake paths preserved)
--   * Widens work_payment_attempts provider/status checks for Razorpay test
--     mode: CREATED, ORDER_READY, PENDING, AUTHORIZED, CAPTURED, FAILED,
--     RECONCILIATION_REQUIRED (plus the Phase 3 statuses kept for old rows).
--   * Widens work_refund_obligations for PROCESSED / RECONCILIATION_REQUIRED,
--     adds provider refund reference, operation key, provider payment id,
--     provider status, failure reason, attempt counter and processed_at.
--   * Adds durable webhook inbox work_gateway_events (unique provider+event_id
--     + payload hash, redacted payload only), reconciliation cases and a
--     server-side test-only payment settings row (live payments and payouts
--     disabled by CHECK constraints).
--   * Adds SECURITY DEFINER backend RPCs, granted ONLY to service_role, for:
--       order begin/attach/ambiguous, attempt lookup, verified payment result,
--       reconciliation, webhook inbox/process/dead-letter, admin refund
--       request, refund claim/list/result and server runtime settings.
--     Flutter never receives a provider secret or service-role key.
--   * Existing Phase 3 fake RPCs remain granted to authenticated and keep
--     their behavior. New refunds created after this script inherit provider
--     from the captured attempt.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. Widen Phase 3 payment attempts for the Razorpay adapter (test mode only)
-- ----------------------------------------------------------------------------
alter table public.work_payment_attempts
  drop constraint if exists work_payment_attempts_provider_check;
alter table public.work_payment_attempts
  add constraint work_payment_attempts_provider_check
  check (provider in ('fake', 'razorpay'));

alter table public.work_payment_attempts
  drop constraint if exists work_payment_attempts_status_check;
alter table public.work_payment_attempts
  add constraint work_payment_attempts_status_check
  check (status in (
    'CREATED', 'ORDER_READY', 'PENDING', 'AUTHORIZED', 'CAPTURED', 'FAILED',
    'RECONCILIATION_REQUIRED', 'CANCELLED', 'LATE_UNRECONCILED',
    'PENDING_VERIFICATION'
  ));

alter table public.work_payment_attempts
  add column if not exists provider_status text,
  add column if not exists authorized_at timestamptz,
  add column if not exists captured_at timestamptz,
  add column if not exists last_verified_at timestamptz,
  add column if not exists failure_code text,
  add column if not exists failure_reason text
    check (failure_reason is null or char_length(failure_reason) <= 500),
  add column if not exists reconciliation_reason text
    check (reconciliation_reason is null or char_length(reconciliation_reason) <= 500);

create index if not exists idx_work_payment_attempts_provider
  on public.work_payment_attempts (provider, provider_order_id);
create index if not exists idx_work_payment_attempts_status
  on public.work_payment_attempts (status, updated_at desc);

-- Only one active gateway attempt per booking/purpose. Old fake rows stay
-- outside this partial index so Phase 3 behavior is unchanged.
create unique index if not exists idx_work_payment_attempts_one_active_gateway
  on public.work_payment_attempts (booking_id, purpose)
  where provider = 'razorpay'
    and status in (
      'CREATED', 'ORDER_READY', 'PENDING', 'AUTHORIZED',
      'RECONCILIATION_REQUIRED'
    );

-- ----------------------------------------------------------------------------
-- 2. Widen refund obligations and add provider/refund processing metadata
-- ----------------------------------------------------------------------------
alter table public.work_refund_obligations
  drop constraint if exists work_refund_obligations_status_check;
alter table public.work_refund_obligations
  add constraint work_refund_obligations_status_check
  check (status in (
    'REQUESTED', 'PROCESSING', 'PROCESSED', 'FAILED',
    'RECONCILIATION_REQUIRED', 'REFUNDED', 'NEEDS_ASSISTANCE'
  ));

alter table public.work_refund_obligations
  add column if not exists provider text not null default 'fake',
  add column if not exists provider_payment_id text,
  add column if not exists provider_refund_id text,
  add column if not exists provider_status text,
  add column if not exists operation_key text,
  add column if not exists failure_reason text
    check (failure_reason is null or char_length(failure_reason) <= 500),
  add column if not exists attempt_count integer not null default 0
    check (attempt_count >= 0),
  add column if not exists last_checked_at timestamptz,
  add column if not exists processed_at timestamptz;

alter table public.work_refund_obligations
  drop constraint if exists work_refund_obligations_provider_check;
alter table public.work_refund_obligations
  add constraint work_refund_obligations_provider_check
  check (provider in ('fake', 'razorpay'));

update public.work_refund_obligations r
set provider = a.provider,
    provider_payment_id = coalesce(r.provider_payment_id, a.provider_payment_id)
from public.work_payment_attempts a
where r.payment_attempt_id = a.id
  and (r.provider is distinct from a.provider
       or (r.provider_payment_id is null and a.provider_payment_id is not null));

update public.work_refund_obligations
set operation_key = 'refund:' || dedup_key
where operation_key is null;

alter table public.work_refund_obligations alter column operation_key set not null;

create unique index if not exists idx_work_refund_obligations_operation_key
  on public.work_refund_obligations (operation_key);
create unique index if not exists idx_work_refund_obligations_provider_refund
  on public.work_refund_obligations (provider_refund_id)
  where provider_refund_id is not null;
create index if not exists idx_work_refund_obligations_status
  on public.work_refund_obligations (provider, status, created_at);

-- ----------------------------------------------------------------------------
-- 3. Server-side payment settings (test mode only, live/payouts hard-disabled)
-- ----------------------------------------------------------------------------
create table if not exists public.work_hire_payment_settings (
  singleton boolean primary key default true check (singleton),
  provider text not null default 'razorpay'
    check (provider in ('fake', 'razorpay')),
  payment_mode text not null default 'test' check (payment_mode = 'test'),
  live_payments_enabled boolean not null default false
    check (live_payments_enabled = false),
  payouts_enabled boolean not null default false
    check (payouts_enabled = false),
  updated_at timestamptz not null default now()
);

insert into public.work_hire_payment_settings (singleton)
values (true)
on conflict (singleton) do nothing;

-- ----------------------------------------------------------------------------
-- 4. Durable webhook inbox + reconciliation cases
-- ----------------------------------------------------------------------------
create table if not exists public.work_gateway_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null check (provider in ('razorpay')),
  event_id text not null check (char_length(event_id) between 1 and 200),
  event_type text not null check (char_length(event_type) between 1 and 120),
  payload_hash text not null check (char_length(payload_hash) = 64),
  redacted_payload jsonb not null default '{}'::jsonb,
  status text not null default 'RECEIVED'
    check (status in (
      'RECEIVED', 'PROCESSING', 'PROCESSED', 'IGNORED', 'FAILED',
      'DEAD_LETTER'
    )),
  attempts integer not null default 0 check (attempts >= 0),
  error_code text,
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  unique (provider, event_id)
);

create index if not exists idx_work_gateway_events_status
  on public.work_gateway_events (status, received_at);

create table if not exists public.work_payment_reconciliation_cases (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid references public.work_bookings(id) on delete restrict,
  payment_attempt_id uuid references public.work_payment_attempts(id) on delete restrict,
  refund_obligation_id uuid references public.work_refund_obligations(id) on delete restrict,
  gateway_event_id uuid references public.work_gateway_events(id) on delete restrict,
  provider text not null default 'razorpay' check (provider in ('fake', 'razorpay')),
  kind text not null check (kind in (
    'ORDER_CREATE_AMBIGUOUS', 'PAYMENT_STATE_UNKNOWN', 'AMOUNT_MISMATCH',
    'EXTRA_CAPTURE', 'LATE_CAPTURE', 'REFUND_STATE_UNKNOWN', 'REFUND_FAILED',
    'REFUND_OVER_CAPTURED', 'REFUND_UNKNOWN', 'WEBHOOK_DEAD_LETTER',
    'PROVIDER_AMOUNT_MISMATCH', 'UNKNOWN_ORDER'
  )),
  provider_payment_id text,
  provider_refund_id text,
  amount_paise bigint,
  details text,
  status text not null default 'OPEN' check (status in ('OPEN', 'RESOLVED')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  resolved_at timestamptz
);

create index if not exists idx_work_payment_reconciliation_cases_status
  on public.work_payment_reconciliation_cases (status, created_at desc);
create index if not exists idx_work_payment_reconciliation_cases_attempt
  on public.work_payment_reconciliation_cases (payment_attempt_id);

-- ----------------------------------------------------------------------------
-- 5. Updated refund obligation helper (provider-aware; same signature)
-- ----------------------------------------------------------------------------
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
  v_provider text := 'fake';
  v_purpose text := 'ADVANCE';
  v_payment_id text;
begin
  if p_amount_paise is null or p_amount_paise <= 0 then
    return;
  end if;

  if p_attempt_id is not null then
    select coalesce(a.provider, 'fake'), coalesce(a.purpose, 'ADVANCE'),
           a.provider_payment_id
      into v_provider, v_purpose, v_payment_id
    from public.work_payment_attempts a
    where a.id = p_attempt_id;
    v_provider := coalesce(v_provider, 'fake');
    v_purpose := coalesce(v_purpose, 'ADVANCE');
  end if;

  insert into public.work_refund_obligations (
    booking_id, payment_attempt_id, amount_paise, reason, policy_version,
    dedup_key, status, provider, provider_payment_id, operation_key
  ) values (
    p_booking_id, p_attempt_id, p_amount_paise, p_reason, 'mvp-test-v1',
    p_dedup_key, 'REQUESTED', v_provider, v_payment_id,
    'refund:' || p_dedup_key
  )
  on conflict (dedup_key) do nothing
  returning id into v_inserted;

  if v_inserted is not null then
    update public.work_payment_obligations
    set status = 'REFUND_PENDING', updated_at = now()
    where booking_id = p_booking_id
      and purpose = v_purpose
      and status = 'CAPTURED';
  end if;
end;
$$;

-- ----------------------------------------------------------------------------
-- 6. Internal helpers (service_role only; not callable by app clients)
-- ----------------------------------------------------------------------------
create or replace function public._work_hire_payment_settings()
returns public.work_hire_payment_settings
language plpgsql
security definer
set search_path = public
as $$
declare
  v_settings public.work_hire_payment_settings%rowtype;
begin
  select * into v_settings
  from public.work_hire_payment_settings
  where singleton = true;
  if not found then
    raise exception 'Payment settings are not configured.' using errcode = 'WH422';
  end if;
  if v_settings.payment_mode <> 'test'
     or v_settings.live_payments_enabled
     or v_settings.payouts_enabled then
    raise exception 'Only test-mode payments with payouts disabled are allowed.'
      using errcode = 'WH422';
  end if;
  return v_settings;
end;
$$;

create or replace function public._work_hire_reconciliation_case(
  p_booking_id uuid,
  p_attempt_id uuid,
  p_refund_id uuid,
  p_event_id uuid,
  p_provider text,
  p_kind text,
  p_payment_id text default null,
  p_refund_ref text default null,
  p_amount_paise bigint default null,
  p_details text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  select id into v_id
  from public.work_payment_reconciliation_cases
  where status = 'OPEN'
    and kind = p_kind
    and coalesce(payment_attempt_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = coalesce(p_attempt_id, '00000000-0000-0000-0000-000000000000'::uuid)
    and coalesce(refund_obligation_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = coalesce(p_refund_id, '00000000-0000-0000-0000-000000000000'::uuid)
    and coalesce(provider_payment_id, '') = coalesce(p_payment_id, '')
    and coalesce(provider_refund_id, '') = coalesce(p_refund_ref, '')
  order by created_at
  limit 1;

  if v_id is not null then
    update public.work_payment_reconciliation_cases
    set details = coalesce(p_details, details),
        amount_paise = coalesce(p_amount_paise, amount_paise),
        updated_at = now()
    where id = v_id;
    return v_id;
  end if;

  insert into public.work_payment_reconciliation_cases (
    booking_id, payment_attempt_id, refund_obligation_id, gateway_event_id,
    provider, kind, provider_payment_id, provider_refund_id, amount_paise,
    details
  ) values (
    p_booking_id, p_attempt_id, p_refund_id, p_event_id,
    coalesce(p_provider, 'razorpay'), p_kind, p_payment_id, p_refund_ref,
    p_amount_paise, left(p_details, 1000)
  )
  returning id into v_id;
  return v_id;
end;
$$;

-- Applies a provider-verified payment result to the locked booking/attempt.
-- The caller (Edge Function/backend) has already verified the signature and
-- fetched the authenticated provider payment. Never call from Flutter.
-- Result: attempt_id, attempt_status, purpose, booking_status.
create or replace function public._work_hire_apply_provider_payment(
  p_booking_id uuid,
  p_attempt_id uuid,
  p_payment_id text,
  p_outcome text,
  p_provider_status text,
  p_reason text,
  p_actor_type text,
  p_actor_id uuid,
  p_request_id text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_payment text := nullif(left(btrim(coalesce(p_payment_id, '')), 200), '');
  v_outcome text := upper(btrim(coalesce(p_outcome, '')));
  v_provider_status text := nullif(left(btrim(coalesce(p_provider_status, '')), 80), '');
  v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 500), '');
  v_worker_id uuid;
  v_booking public.work_bookings%rowtype;
  v_attempt public.work_payment_attempts%rowtype;
  v_ob public.work_payment_obligations%rowtype;
  v_other public.work_payment_attempts%rowtype;
  v_capture_valid boolean := false;
  v_attempt_status text;
  v_booking_status text;
  v_was_authorized boolean := false;
begin
  v_outcome := case v_outcome
    when 'CAPTURED' then 'CAPTURED'
    when 'AUTHORIZED' then 'AUTHORIZED'
    when 'PENDING' then 'PENDING'
    when 'FAILED' then 'FAILED'
    when 'RECONCILIATION_REQUIRED' then 'RECONCILIATION_REQUIRED'
    else 'RECONCILIATION_REQUIRED'
  end;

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
  if v_attempt.provider <> 'razorpay' then
    raise exception 'This payment attempt is not a Razorpay attempt.'
      using errcode = 'WH422';
  end if;
  if v_attempt.provider_order_id is null then
    raise exception 'The gateway order was not persisted before checkout.'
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

  if v_payment is not null then
    select * into v_other
    from public.work_payment_attempts
    where provider_payment_id = v_payment and id <> v_attempt.id
    limit 1;
    if found then
      perform public._work_hire_reconciliation_case(
        p_booking_id, v_attempt.id, null, null, 'razorpay', 'EXTRA_CAPTURE',
        v_payment, null, v_attempt.amount_paise,
        'Provider payment ' || v_payment || ' is already linked to another attempt.'
      );
      return jsonb_build_object(
        'attempt_id', v_attempt.id,
        'attempt_status', v_attempt.status,
        'purpose', v_attempt.purpose,
        'booking_status', v_booking.status,
        'reconciliation_required', true
      );
    end if;
    if v_attempt.provider_payment_id is not null
       and v_attempt.provider_payment_id <> v_payment then
      perform public._work_hire_reconciliation_case(
        p_booking_id, v_attempt.id, null, null, 'razorpay', 'EXTRA_CAPTURE',
        v_payment, null, v_attempt.amount_paise,
        'A second provider payment was presented for the same attempt.'
      );
      return jsonb_build_object(
        'attempt_id', v_attempt.id,
        'attempt_status', v_attempt.status,
        'purpose', v_attempt.purpose,
        'booking_status', v_booking.status,
        'reconciliation_required', true
      );
    end if;
    if v_attempt.provider_payment_id = v_payment
       and v_attempt.status in ('CAPTURED', 'LATE_UNRECONCILED') then
      return jsonb_build_object(
        'attempt_id', v_attempt.id,
        'attempt_status', v_attempt.status,
        'purpose', v_attempt.purpose,
        'booking_status', v_booking.status,
        'reconciliation_required', false
      );
    end if;
  end if;

  if v_outcome = 'PENDING' then
    if v_attempt.status in ('CAPTURED', 'LATE_UNRECONCILED', 'AUTHORIZED') then
      null;
    elsif v_attempt.status in (
      'CREATED', 'ORDER_READY', 'PENDING', 'PENDING_VERIFICATION'
    ) then
      update public.work_payment_attempts
      set status = 'PENDING', provider_status = v_provider_status,
          last_verified_at = now(), updated_at = now()
      where id = v_attempt.id;
    end if;

  elsif v_outcome = 'AUTHORIZED' then
    if v_attempt.status in ('CAPTURED', 'LATE_UNRECONCILED') then
      null;
    elsif v_attempt.status in ('FAILED', 'CANCELLED') then
      perform public._work_hire_reconciliation_case(
        p_booking_id, v_attempt.id, null, null, 'razorpay',
        'PAYMENT_STATE_UNKNOWN', v_payment, null, v_attempt.amount_paise,
        'Provider reported authorization after a failed local attempt.'
      );
      update public.work_payment_attempts
      set status = 'RECONCILIATION_REQUIRED',
          provider_status = v_provider_status,
          reconciliation_reason = 'Provider authorization after failure',
          last_verified_at = now(), updated_at = now()
      where id = v_attempt.id;
    else
      if v_payment is null then
        raise exception 'A payment id is required for authorization.'
          using errcode = 'WH422';
      end if;
      update public.work_payment_attempts
      set status = 'AUTHORIZED', provider_payment_id = v_payment,
          provider_status = v_provider_status,
          authorized_at = coalesce(authorized_at, now()),
          last_verified_at = now(), updated_at = now()
      where id = v_attempt.id;
    end if;

  elsif v_outcome = 'FAILED' then
    if v_attempt.status in ('CAPTURED', 'LATE_UNRECONCILED', 'AUTHORIZED') then
      null;
    elsif v_attempt.status in (
      'CREATED', 'ORDER_READY', 'PENDING', 'PENDING_VERIFICATION',
      'RECONCILIATION_REQUIRED'
    ) then
      update public.work_payment_attempts
      set status = 'FAILED',
          provider_payment_id = coalesce(provider_payment_id, v_payment),
          provider_status = v_provider_status,
          failure_code = left(coalesce(v_reason, 'PAYMENT_FAILED'), 80),
          failure_reason = v_reason,
          last_verified_at = now(), updated_at = now()
      where id = v_attempt.id;
    end if;

  elsif v_outcome = 'RECONCILIATION_REQUIRED' then
    if v_attempt.status not in ('CAPTURED', 'LATE_UNRECONCILED') then
      update public.work_payment_attempts
      set status = 'RECONCILIATION_REQUIRED',
          provider_status = coalesce(v_provider_status, provider_status),
          reconciliation_reason = coalesce(
            v_reason, 'Provider state needs reconciliation.'
          ),
          last_verified_at = now(), updated_at = now()
      where id = v_attempt.id;
      perform public._work_hire_reconciliation_case(
        p_booking_id, v_attempt.id, null, null, 'razorpay',
        'PAYMENT_STATE_UNKNOWN', v_payment, null, v_attempt.amount_paise,
        coalesce(v_reason, 'Provider state needs reconciliation.')
      );
    end if;

  elsif v_outcome = 'CAPTURED' then
    if v_payment is null then
      raise exception 'A payment id is required for capture.'
        using errcode = 'WH422';
    end if;

    if v_attempt.status in ('CAPTURED', 'LATE_UNRECONCILED')
       and v_attempt.provider_payment_id = v_payment then
      null;
    elsif v_ob.status in ('CAPTURED', 'REFUND_PENDING', 'REFUNDED', 'WAIVED')
          and v_ob.captured_payment_attempt_id <> v_attempt.id then
      -- Another attempt already fulfilled this obligation: record the extra
      -- capture for reconciliation/refund and never fulfill twice.
      update public.work_payment_attempts
      set status = 'LATE_UNRECONCILED', provider_payment_id = v_payment,
          provider_status = v_provider_status, captured_at = now(),
          reconciliation_reason = 'Extra capture for an already-paid obligation.',
          last_verified_at = now(), updated_at = now()
      where id = v_attempt.id;
      perform public._work_hire_reconciliation_case(
        p_booking_id, v_attempt.id, null, null, 'razorpay', 'EXTRA_CAPTURE',
        v_payment, null, v_attempt.amount_paise,
        'Extra captured payment for an obligation already fulfilled by another attempt.'
      );
    else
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

      v_was_authorized := (v_attempt.status = 'AUTHORIZED');

      if v_capture_valid then
        update public.work_payment_attempts
        set status = 'CAPTURED', provider_payment_id = v_payment,
            provider_status = v_provider_status,
            captured_at = now(), last_verified_at = now(), updated_at = now()
        where id = v_attempt.id;
        update public.work_payment_obligations
        set captured_paise = required_paise,
            captured_payment_attempt_id = v_attempt.id,
            status = 'CAPTURED', updated_at = now()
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
            'gateway', null, 'ADVANCE_CAPTURED', null, p_request_id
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
          set status = 'COMPLETED', completed_at = now(),
              version = version + 1
          where id = p_booking_id;
          perform public._work_hire_release_reservation(
            p_booking_id, v_booking.worker_profile_id, v_booking.slot_id
          );
          perform public._work_hire_record_history(
            p_booking_id, 'BALANCE_DUE', 'COMPLETED',
            'gateway', null, 'BALANCE_CAPTURED', null, p_request_id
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
        -- Late or out-of-state capture: record it, never resurrect the booking,
        -- and create exactly one refund obligation for this captured attempt.
        update public.work_payment_attempts
        set status = 'LATE_UNRECONCILED', provider_payment_id = v_payment,
            provider_status = v_provider_status,
            captured_at = now(), last_verified_at = now(), updated_at = now()
        where id = v_attempt.id;
        update public.work_payment_obligations
        set captured_paise = required_paise,
            captured_payment_attempt_id = v_attempt.id,
            status = 'CAPTURED', updated_at = now()
        where id = v_ob.id;
        perform public._work_hire_obligate_refund(
          p_booking_id,
          v_attempt.id,
          v_attempt.amount_paise,
          'LATE_CAPTURE',
          'refund:' || p_booking_id::text || ':LATE_CAPTURE:' || v_attempt.id::text
        );
        perform public._work_hire_reconciliation_case(
          p_booking_id, v_attempt.id, null, null, 'razorpay', 'LATE_CAPTURE',
          v_payment, null, v_attempt.amount_paise,
          'Captured payment arrived after the booking was no longer eligible.'
        );
        perform public._work_hire_record_history(
          p_booking_id, v_booking.status, v_booking.status,
          'gateway', null, 'LATE_CAPTURE_UNRECONCILED',
          'Payment captured after the booking was no longer eligible; refund requested.',
          p_request_id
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
  end if;

  select status into v_attempt_status
  from public.work_payment_attempts where id = v_attempt.id;
  select status into v_booking_status
  from public.work_bookings where id = p_booking_id;

  return jsonb_build_object(
    'attempt_id', v_attempt.id,
    'attempt_status', v_attempt_status,
    'purpose', v_attempt.purpose,
    'booking_status', v_booking_status,
    'reconciliation_required', v_attempt_status = 'RECONCILIATION_REQUIRED'
  );
end;
$$;

create or replace function public._work_hire_record_refund_result(
  p_refund_id uuid,
  p_provider_refund_id text,
  p_provider_status text,
  p_outcome text,
  p_failure_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ref public.work_refund_obligations%rowtype;
  v_ob public.work_payment_obligations%rowtype;
  v_other uuid;
  v_refund_id text := nullif(left(btrim(coalesce(p_provider_refund_id, '')), 200), '');
  v_status text := upper(btrim(coalesce(p_outcome, '')));
  v_new_net bigint;
begin
  if v_status not in (
    'PROCESSED', 'PROCESSING', 'FAILED', 'RECONCILIATION_REQUIRED'
  ) then
    raise exception 'Invalid refund result.' using errcode = 'WH422';
  end if;

  select * into v_ref
  from public.work_refund_obligations
  where id = p_refund_id
  for update;
  if not found then
    raise exception 'Refund obligation not found.' using errcode = 'WH404';
  end if;

  if v_refund_id is not null then
    select id into v_other
    from public.work_refund_obligations
    where provider_refund_id = v_refund_id and id <> v_ref.id
    limit 1;
    if v_other is not null then
      raise exception 'This provider refund is already linked to another obligation.'
        using errcode = 'WH409';
    end if;
  end if;

  if v_ref.status in ('PROCESSED', 'REFUNDED') then
    if v_refund_id is null or v_ref.provider_refund_id = v_refund_id then
      return jsonb_build_object(
        'refund_id', v_ref.id, 'status', v_ref.status,
        'amount_paise', v_ref.amount_paise,
        'provider_refund_id', v_ref.provider_refund_id
      );
    end if;
    perform public._work_hire_reconciliation_case(
      v_ref.booking_id, v_ref.payment_attempt_id, v_ref.id, null,
      v_ref.provider, 'REFUND_OVER_CAPTURED', v_ref.provider_payment_id,
      v_refund_id, v_ref.amount_paise,
      'A second provider refund id was reported for an already processed obligation.'
    );
    return jsonb_build_object(
      'refund_id', v_ref.id, 'status', v_ref.status,
      'amount_paise', v_ref.amount_paise,
      'provider_refund_id', v_ref.provider_refund_id,
      'reconciliation_required', true
    );
  end if;

  if v_status = 'PROCESSED' then
    if v_refund_id is null then
      raise exception 'A provider refund id is required to mark a refund processed.'
        using errcode = 'WH422';
    end if;
    select * into v_ob
    from public.work_payment_obligations
    where booking_id = v_ref.booking_id
      and purpose = (
        select purpose from public.work_payment_attempts
        where id = v_ref.payment_attempt_id
      )
    for update;
    if not found then
      raise exception 'Payment obligation not found.' using errcode = 'WH404';
    end if;
    v_new_net := v_ob.net_refunded_paise + v_ref.amount_paise;
    if v_new_net > v_ob.captured_paise then
      update public.work_refund_obligations
      set status = 'RECONCILIATION_REQUIRED',
          provider_refund_id = coalesce(provider_refund_id, v_refund_id),
          provider_status = nullif(left(coalesce(p_provider_status, ''), 80), ''),
          failure_reason = 'Provider refund would exceed the captured amount.',
          last_checked_at = now(), updated_at = now()
      where id = v_ref.id;
      perform public._work_hire_reconciliation_case(
        v_ref.booking_id, v_ref.payment_attempt_id, v_ref.id, null,
        v_ref.provider, 'REFUND_OVER_CAPTURED', v_ref.provider_payment_id,
        v_refund_id, v_ref.amount_paise,
        'Provider confirmed a refund that would make cumulative refunds exceed captured amount.'
      );
      return jsonb_build_object(
        'refund_id', v_ref.id, 'status', 'RECONCILIATION_REQUIRED',
        'amount_paise', v_ref.amount_paise,
        'provider_refund_id', v_refund_id,
        'reconciliation_required', true
      );
    end if;
    update public.work_refund_obligations
    set status = 'PROCESSED', provider_refund_id = v_refund_id,
        provider_payment_id = coalesce(provider_payment_id, v_ref.provider_payment_id),
        provider_status = nullif(left(coalesce(p_provider_status, ''), 80), ''),
        failure_reason = null, processed_at = now(), last_checked_at = now(),
        updated_at = now()
    where id = v_ref.id;
    update public.work_payment_obligations
    set net_refunded_paise = v_new_net,
        status = case when v_new_net >= captured_paise then 'REFUNDED'
                      else 'REFUND_PENDING' end,
        updated_at = now()
    where id = v_ob.id;

  elsif v_status = 'PROCESSING' then
    update public.work_refund_obligations
    set status = 'PROCESSING',
        provider_refund_id = coalesce(provider_refund_id, v_refund_id),
        provider_status = nullif(left(coalesce(p_provider_status, ''), 80), ''),
        failure_reason = null, last_checked_at = now(), updated_at = now()
    where id = v_ref.id;

  elsif v_status = 'FAILED' then
    update public.work_refund_obligations
    set status = 'FAILED',
        provider_refund_id = coalesce(provider_refund_id, v_refund_id),
        provider_status = nullif(left(coalesce(p_provider_status, ''), 80), ''),
        failure_reason = left(coalesce(nullif(btrim(p_failure_reason), ''),
                                      'Provider reported the refund failed.'), 500),
        last_checked_at = now(), updated_at = now()
    where id = v_ref.id;
    perform public._work_hire_reconciliation_case(
      v_ref.booking_id, v_ref.payment_attempt_id, v_ref.id, null,
      v_ref.provider, 'REFUND_FAILED', v_ref.provider_payment_id,
      coalesce(v_refund_id, v_ref.provider_refund_id), v_ref.amount_paise,
      coalesce(nullif(btrim(p_failure_reason), ''), 'Provider reported refund failure.')
    );

  else
    update public.work_refund_obligations
    set status = 'RECONCILIATION_REQUIRED',
        provider_refund_id = coalesce(provider_refund_id, v_refund_id),
        provider_status = nullif(left(coalesce(p_provider_status, ''), 80), ''),
        failure_reason = left(coalesce(nullif(btrim(p_failure_reason), ''),
                                      'Refund state is ambiguous and needs reconciliation.'), 500),
        last_checked_at = now(), updated_at = now()
    where id = v_ref.id;
    perform public._work_hire_reconciliation_case(
      v_ref.booking_id, v_ref.payment_attempt_id, v_ref.id, null,
      v_ref.provider, 'REFUND_STATE_UNKNOWN', v_ref.provider_payment_id,
      coalesce(v_refund_id, v_ref.provider_refund_id), v_ref.amount_paise,
      coalesce(nullif(btrim(p_failure_reason), ''), 'Ambiguous provider refund result.')
    );
  end if;

  select * into v_ref from public.work_refund_obligations where id = v_ref.id;
  return jsonb_build_object(
    'refund_id', v_ref.id,
    'status', v_ref.status,
    'amount_paise', v_ref.amount_paise,
    'provider_refund_id', v_ref.provider_refund_id,
    'reconciliation_required', v_ref.status in (
      'RECONCILIATION_REQUIRED', 'FAILED'
    )
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 7. Backend RPCs called by Edge Functions with service_role only
-- ----------------------------------------------------------------------------
create or replace function public.work_hire_get_payment_settings()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_settings public.work_hire_payment_settings%rowtype :=
    public._work_hire_payment_settings();
begin
  return jsonb_build_object(
    'provider', v_settings.provider,
    'payment_mode', v_settings.payment_mode,
    'live_payments_enabled', v_settings.live_payments_enabled,
    'payouts_enabled', v_settings.payouts_enabled
  );
end;
$$;

create or replace function public.work_hire_begin_gateway_order(
  p_actor_id uuid,
  p_booking_id uuid,
  p_purpose text,
  p_request_key text,
  p_provider text default 'razorpay'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_purpose text := upper(btrim(coalesce(p_purpose, '')));
  v_request_key text := btrim(coalesce(p_request_key, ''));
  v_provider text := lower(btrim(coalesce(p_provider, 'razorpay')));
  v_settings public.work_hire_payment_settings%rowtype;
  v_op text;
  v_hash text;
  v_idem public.work_idempotency%rowtype;
  v_rows integer := 0;
  v_worker_id uuid;
  v_booking public.work_bookings%rowtype;
  v_ob public.work_payment_obligations%rowtype;
  v_attempt public.work_payment_attempts%rowtype;
  v_attempt_id uuid;
  v_response jsonb;
begin
  if p_actor_id is null then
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
  if v_provider not in ('razorpay') then
    raise exception 'Unsupported payment gateway provider.' using errcode = 'WH422';
  end if;

  v_settings := public._work_hire_payment_settings();
  if v_settings.provider <> v_provider then
    raise exception 'This payment provider is not enabled.' using errcode = 'WH422';
  end if;

  v_op := 'gateway_order:' || v_purpose || ':' || p_booking_id::text;
  v_hash := md5(concat_ws('|', p_booking_id::text, v_purpose, v_provider));

  insert into public.work_idempotency (
    actor_id, operation, request_key, request_hash
  ) values (
    p_actor_id, v_op, v_request_key, v_hash
  )
  on conflict (actor_id, operation, request_key) do nothing;
  get diagnostics v_rows = row_count;

  select * into v_idem
  from public.work_idempotency
  where actor_id = p_actor_id and operation = v_op
    and request_key = v_request_key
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
  if v_booking.customer_id <> p_actor_id then
    raise exception 'Only the customer can pay for this booking.'
      using errcode = 'WH403';
  end if;
  if v_booking.engine_version <> 'phase3' then
    raise exception 'Online advance payment is not available for this booking.'
      using errcode = 'WH422';
  end if;

  select * into v_attempt
  from public.work_payment_attempts
  where booking_id = p_booking_id and purpose = v_purpose
    and provider = 'razorpay'
    and status in (
      'CREATED', 'ORDER_READY', 'PENDING', 'AUTHORIZED',
      'RECONCILIATION_REQUIRED'
    )
  order by created_at desc
  limit 1
  for update;

  if v_rows = 0 and v_idem.status = 'IN_PROGRESS' then
    -- A prior process may have called the provider before persisting the
    -- order. Never create a duplicate order blindly; reconcile instead.
    if v_attempt.id is not null and v_attempt.provider_order_id is not null then
      v_response := jsonb_build_object(
        'attempt_id', v_attempt.id,
        'booking_id', p_booking_id,
        'purpose', v_purpose,
        'gateway_order_id', v_attempt.provider_order_id,
        'gateway_key_id', '',
        'amount_paise', v_attempt.amount_paise,
        'currency', v_attempt.currency,
        'status', v_attempt.status,
        'provider', v_attempt.provider,
        'test_mode', true,
        'booking_status', v_booking.status
      );
    else
      if v_attempt.id is not null then
        update public.work_payment_attempts
        set status = 'RECONCILIATION_REQUIRED',
            reconciliation_reason = 'Order creation was interrupted; reconcile before retry.',
            last_verified_at = now(), updated_at = now()
        where id = v_attempt.id;
        perform public._work_hire_reconciliation_case(
          p_booking_id, v_attempt.id, null, null, 'razorpay',
          'ORDER_CREATE_AMBIGUOUS', null, null, v_attempt.amount_paise,
          'Order creation was interrupted before the provider order id was stored.'
        );
      end if;
      v_response := jsonb_build_object(
        'attempt_id', coalesce(v_attempt.id, gen_random_uuid()),
        'booking_id', p_booking_id,
        'purpose', v_purpose,
        'gateway_order_id', '',
        'gateway_key_id', '',
        'amount_paise', coalesce(v_attempt.amount_paise, 0),
        'currency', 'INR',
        'status', 'RECONCILIATION_REQUIRED',
        'provider', 'razorpay',
        'test_mode', true,
        'booking_status', v_booking.status
      );
    end if;
    update public.work_idempotency
    set response = v_response, status = 'COMPLETED'
    where actor_id = p_actor_id and operation = v_op
      and request_key = v_request_key;
    return v_response;
  end if;

  -- Reuse any active gateway attempt (refresh/lost callback/double tap).
  if v_attempt.id is not null then
    v_response := jsonb_build_object(
      'attempt_id', v_attempt.id,
      'booking_id', p_booking_id,
      'purpose', v_purpose,
      'gateway_order_id', coalesce(v_attempt.provider_order_id, ''),
      'gateway_key_id', '',
      'amount_paise', v_attempt.amount_paise,
      'currency', v_attempt.currency,
      'status', v_attempt.status,
      'provider', v_attempt.provider,
      'test_mode', true,
      'booking_status', v_booking.status
    );
    update public.work_idempotency
    set response = v_response, status = 'COMPLETED'
    where actor_id = p_actor_id and operation = v_op
      and request_key = v_request_key;
    return v_response;
  end if;

  if v_purpose = 'ADVANCE' then
    if v_booking.status in (
      'AWAITING_WORKER', 'CONFIRMED', 'IN_PROGRESS', 'WORK_DONE',
      'BALANCE_DUE', 'COMPLETED'
    ) then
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
  if v_ob.status <> 'PENDING' then
    if v_ob.status in ('CAPTURED', 'REFUND_PENDING', 'REFUNDED') then
      raise exception 'This payment has already been recorded.'
        using errcode = 'WH409';
    end if;
    raise exception 'No payment is due for this booking.' using errcode = 'WH409';
  end if;

  v_attempt_id := gen_random_uuid();
  insert into public.work_payment_attempts (
    id, booking_id, purpose, amount_paise, currency, provider,
    provider_order_id, operation_key, status
  ) values (
    v_attempt_id, p_booking_id, v_purpose, v_ob.required_paise, 'INR',
    'razorpay', null,
    'gateway_order:' || p_booking_id::text || ':' || v_purpose || ':' || v_attempt_id::text,
    'CREATED'
  )
  returning * into v_attempt;

  v_response := jsonb_build_object(
    'attempt_id', v_attempt.id,
    'booking_id', p_booking_id,
    'purpose', v_purpose,
    'gateway_order_id', '',
    'gateway_key_id', '',
    'amount_paise', v_attempt.amount_paise,
    'currency', v_attempt.currency,
    'status', v_attempt.status,
    'provider', v_attempt.provider,
    'test_mode', true,
    'booking_status', v_booking.status
  );

  update public.work_idempotency
  set response = null, status = 'IN_PROGRESS'
  where actor_id = p_actor_id and operation = v_op
    and request_key = v_request_key;

  return v_response;
end;
$$;

create or replace function public.work_hire_attach_gateway_order(
  p_actor_id uuid,
  p_booking_id uuid,
  p_attempt_id uuid,
  p_request_key text,
  p_provider_order_id text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order_id text := nullif(left(btrim(coalesce(p_provider_order_id, '')), 200), '');
  v_request_key text := btrim(coalesce(p_request_key, ''));
  v_attempt public.work_payment_attempts%rowtype;
  v_booking public.work_bookings%rowtype;
  v_op text;
  v_idem public.work_idempotency%rowtype;
  v_response jsonb;
begin
  if p_actor_id is null or p_booking_id is null or p_attempt_id is null then
    raise exception 'Payment attempt not found.' using errcode = 'WH404';
  end if;
  if v_order_id is null or char_length(v_order_id) < 5 then
    raise exception 'A valid provider order id is required.' using errcode = 'WH422';
  end if;
  if char_length(v_request_key) not between 8 and 128 then
    raise exception 'A valid request key is required.' using errcode = 'WH422';
  end if;

  select * into v_attempt
  from public.work_payment_attempts
  where id = p_attempt_id and booking_id = p_booking_id
  for update;
  if not found then
    raise exception 'Payment attempt not found.' using errcode = 'WH404';
  end if;
  if v_attempt.provider <> 'razorpay' then
    raise exception 'This payment attempt is not a Razorpay attempt.'
      using errcode = 'WH422';
  end if;

  v_op := 'gateway_order:' || v_attempt.purpose || ':' || p_booking_id::text;
  select * into v_idem
  from public.work_idempotency
  where actor_id = p_actor_id and operation = v_op
    and request_key = v_request_key
  for update;
  if not found then
    raise exception 'Payment order request not found.' using errcode = 'WH404';
  end if;

  if v_attempt.provider_order_id is not null
     and v_attempt.provider_order_id <> v_order_id then
    raise exception 'This payment attempt already has a different provider order.'
      using errcode = 'WH409';
  end if;

  if v_attempt.provider_order_id is null then
    update public.work_payment_attempts
    set provider_order_id = v_order_id,
        status = case when status = 'CREATED' then 'ORDER_READY' else status end,
        updated_at = now()
    where id = v_attempt.id;
  else
    update public.work_payment_attempts
    set status = case when status = 'CREATED' then 'ORDER_READY' else status end,
        updated_at = now()
    where id = v_attempt.id;
  end if;

  select * into v_attempt from public.work_payment_attempts where id = v_attempt.id;
  select * into v_booking from public.work_bookings where id = p_booking_id;

  v_response := jsonb_build_object(
    'attempt_id', v_attempt.id,
    'booking_id', p_booking_id,
    'purpose', v_attempt.purpose,
    'gateway_order_id', v_attempt.provider_order_id,
    'gateway_key_id', '',
    'amount_paise', v_attempt.amount_paise,
    'currency', v_attempt.currency,
    'status', v_attempt.status,
    'provider', v_attempt.provider,
    'test_mode', true,
    'booking_status', v_booking.status
  );

  update public.work_idempotency
  set response = v_response, status = 'COMPLETED'
  where actor_id = p_actor_id and operation = v_op
    and request_key = v_request_key;

  return v_response;
end;
$$;

create or replace function public.work_hire_mark_gateway_order_ambiguous(
  p_actor_id uuid,
  p_booking_id uuid,
  p_attempt_id uuid,
  p_request_key text,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_request_key text := btrim(coalesce(p_request_key, ''));
  v_reason text := left(coalesce(nullif(btrim(p_reason), ''),
                                 'Provider order creation outcome is ambiguous.'), 500);
  v_attempt public.work_payment_attempts%rowtype;
  v_booking public.work_bookings%rowtype;
  v_op text;
  v_response jsonb;
begin
  if p_actor_id is null or p_booking_id is null or p_attempt_id is null then
    raise exception 'Payment attempt not found.' using errcode = 'WH404';
  end if;
  select * into v_attempt
  from public.work_payment_attempts
  where id = p_attempt_id and booking_id = p_booking_id
  for update;
  if not found then
    raise exception 'Payment attempt not found.' using errcode = 'WH404';
  end if;
  if v_attempt.provider <> 'razorpay' then
    raise exception 'This payment attempt is not a Razorpay attempt.'
      using errcode = 'WH422';
  end if;

  if v_attempt.provider_order_id is null
     and v_attempt.status in ('CREATED', 'ORDER_READY') then
    update public.work_payment_attempts
    set status = 'RECONCILIATION_REQUIRED',
        reconciliation_reason = v_reason,
        last_verified_at = now(), updated_at = now()
    where id = v_attempt.id;
    perform public._work_hire_reconciliation_case(
      p_booking_id, v_attempt.id, null, null, 'razorpay',
      'ORDER_CREATE_AMBIGUOUS', null, null, v_attempt.amount_paise, v_reason
    );
  end if;

  select * into v_attempt from public.work_payment_attempts where id = v_attempt.id;
  select * into v_booking from public.work_bookings where id = p_booking_id;
  v_response := jsonb_build_object(
    'attempt_id', v_attempt.id,
    'booking_id', p_booking_id,
    'purpose', v_attempt.purpose,
    'gateway_order_id', coalesce(v_attempt.provider_order_id, ''),
    'gateway_key_id', '',
    'amount_paise', v_attempt.amount_paise,
    'currency', v_attempt.currency,
    'status', v_attempt.status,
    'provider', v_attempt.provider,
    'test_mode', true,
    'booking_status', v_booking.status
  );

  if p_actor_id is not null and char_length(v_request_key) between 8 and 128 then
    v_op := 'gateway_order:' || v_attempt.purpose || ':' || p_booking_id::text;
    update public.work_idempotency
    set response = v_response, status = 'COMPLETED'
    where actor_id = p_actor_id and operation = v_op
      and request_key = v_request_key;
  end if;
  return v_response;
end;
$$;

create or replace function public.work_hire_mark_gateway_order_failed(
  p_actor_id uuid,
  p_booking_id uuid,
  p_attempt_id uuid,
  p_request_key text,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_request_key text := btrim(coalesce(p_request_key, ''));
  v_reason text := left(coalesce(nullif(btrim(p_reason), ''),
                                 'The payment provider rejected order creation.'), 500);
  v_attempt public.work_payment_attempts%rowtype;
begin
  if p_actor_id is null or p_booking_id is null or p_attempt_id is null then
    raise exception 'Payment attempt not found.' using errcode = 'WH404';
  end if;
  select * into v_attempt
  from public.work_payment_attempts
  where id = p_attempt_id and booking_id = p_booking_id
  for update;
  if not found then
    raise exception 'Payment attempt not found.' using errcode = 'WH404';
  end if;
  if v_attempt.provider <> 'razorpay' then
    raise exception 'This payment attempt is not a Razorpay attempt.'
      using errcode = 'WH422';
  end if;
  -- A definite provider rejection created no order. Keep the failed attempt
  -- for audit, and release the idempotency row so an explicit retry may start
  -- a fresh attempt. Never use this for an ambiguous timeout/network failure.
  if v_attempt.provider_order_id is null
     and v_attempt.status in ('CREATED', 'ORDER_READY') then
    update public.work_payment_attempts
    set status = 'FAILED', failure_code = 'PROVIDER_REJECTED',
        failure_reason = v_reason, last_verified_at = now(), updated_at = now()
    where id = v_attempt.id;
  end if;
  if char_length(v_request_key) between 8 and 128 then
    delete from public.work_idempotency
    where actor_id = p_actor_id
      and operation = 'gateway_order:' || v_attempt.purpose || ':' ||
                      p_booking_id::text
      and request_key = v_request_key
      and status = 'IN_PROGRESS';
  end if;
  select * into v_attempt from public.work_payment_attempts where id = v_attempt.id;
  return jsonb_build_object(
    'attempt_id', v_attempt.id,
    'attempt_status', v_attempt.status,
    'purpose', v_attempt.purpose,
    'failure_reason', v_attempt.failure_reason
  );
end;
$$;

create or replace function public.work_hire_list_attempts_for_reconciliation(
  p_limit integer default 20
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 20), 1), 50);
  v_rows jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object(
    'attempt_id', a.id,
    'booking_id', a.booking_id,
    'purpose', a.purpose,
    'amount_paise', a.amount_paise,
    'currency', a.currency,
    'provider', a.provider,
    'provider_order_id', a.provider_order_id,
    'provider_payment_id', a.provider_payment_id,
    'status', a.status,
    'updated_at', a.updated_at
  ) order by a.updated_at), '[]'::jsonb)
  into v_rows
  from (
    select * from public.work_payment_attempts
    where provider = 'razorpay'
      and status in (
        'CREATED', 'ORDER_READY', 'PENDING', 'AUTHORIZED',
        'RECONCILIATION_REQUIRED'
      )
    order by updated_at
    limit v_limit
  ) a;
  return v_rows;
end;
$$;

create or replace function public.work_hire_get_attempt_for_verification(
  p_actor_id uuid,
  p_booking_id uuid,
  p_attempt_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_booking public.work_bookings%rowtype;
  v_attempt public.work_payment_attempts%rowtype;
begin
  if p_actor_id is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  select * into v_booking
  from public.work_bookings where id = p_booking_id;
  if not found then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;
  if v_booking.customer_id <> p_actor_id then
    raise exception 'Only the customer can verify payment for this booking.'
      using errcode = 'WH403';
  end if;
  select * into v_attempt
  from public.work_payment_attempts
  where id = p_attempt_id and booking_id = p_booking_id;
  if not found then
    raise exception 'Payment attempt not found.' using errcode = 'WH404';
  end if;
  if v_attempt.provider <> 'razorpay' then
    raise exception 'This payment attempt is not a Razorpay attempt.'
      using errcode = 'WH422';
  end if;
  return jsonb_build_object(
    'attempt_id', v_attempt.id,
    'booking_id', v_attempt.booking_id,
    'purpose', v_attempt.purpose,
    'amount_paise', v_attempt.amount_paise,
    'currency', v_attempt.currency,
    'provider', v_attempt.provider,
    'provider_order_id', v_attempt.provider_order_id,
    'provider_payment_id', v_attempt.provider_payment_id,
    'status', v_attempt.status,
    'booking_status', v_booking.status
  );
end;
$$;

create or replace function public.work_hire_verify_gateway_payment(
  p_actor_id uuid,
  p_booking_id uuid,
  p_attempt_id uuid,
  p_payment_id text,
  p_provider_status text,
  p_outcome text,
  p_request_key text,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_request_key text := btrim(coalesce(p_request_key, ''));
  v_payment text := nullif(left(btrim(coalesce(p_payment_id, '')), 200), '');
  v_provider_status text := coalesce(p_provider_status, '');
  v_outcome text := upper(btrim(coalesce(p_outcome, '')));
  v_op text;
  v_hash text;
  v_idem public.work_idempotency%rowtype;
  v_result jsonb;
begin
  if p_actor_id is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  if p_booking_id is null or p_attempt_id is null then
    raise exception 'Payment attempt not found.' using errcode = 'WH404';
  end if;
  if char_length(v_request_key) not between 8 and 128 then
    raise exception 'A valid request key is required.' using errcode = 'WH422';
  end if;
  if v_outcome not in (
    'CAPTURED', 'AUTHORIZED', 'PENDING', 'FAILED', 'RECONCILIATION_REQUIRED'
  ) then
    raise exception 'Choose a valid payment outcome.' using errcode = 'WH422';
  end if;

  v_op := 'verify_gateway_payment:' || p_booking_id::text || ':' || p_attempt_id::text;
  v_hash := md5(concat_ws('|', p_booking_id::text, p_attempt_id::text,
                          coalesce(v_payment, ''), v_provider_status, v_outcome));

  insert into public.work_idempotency (
    actor_id, operation, request_key, request_hash
  ) values (
    p_actor_id, v_op, v_request_key, v_hash
  )
  on conflict (actor_id, operation, request_key) do nothing;

  select * into v_idem
  from public.work_idempotency
  where actor_id = p_actor_id and operation = v_op
    and request_key = v_request_key
  for update;
  if v_idem.request_hash <> v_hash then
    raise exception 'This request key was already used with different payment details.'
      using errcode = 'WH409';
  end if;
  if v_idem.status = 'COMPLETED' and v_idem.response is not null then
    return v_idem.response;
  end if;

  if not exists (
    select 1 from public.work_bookings b
    where b.id = p_booking_id and b.customer_id = p_actor_id
  ) then
    if not exists (select 1 from public.work_bookings where id = p_booking_id) then
      raise exception 'Booking not found.' using errcode = 'WH404';
    end if;
    raise exception 'Only the customer can verify payment for this booking.'
      using errcode = 'WH403';
  end if;

  v_result := public._work_hire_apply_provider_payment(
    p_booking_id, p_attempt_id, v_payment, v_outcome,
    v_provider_status, p_reason, 'customer', p_actor_id, v_request_key
  );

  update public.work_idempotency
  set response = v_result, status = 'COMPLETED'
  where actor_id = p_actor_id and operation = v_op
    and request_key = v_request_key;

  return v_result;
end;
$$;

create or replace function public.work_hire_reconcile_gateway_attempt(
  p_actor_id uuid,
  p_booking_id uuid,
  p_attempt_id uuid,
  p_payment_id text,
  p_provider_status text,
  p_outcome text,
  p_reason text,
  p_request_key text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_request_key text := btrim(coalesce(p_request_key, ''));
  v_payment text := nullif(left(btrim(coalesce(p_payment_id, '')), 200), '');
  v_provider_status text := coalesce(p_provider_status, '');
  v_outcome text := upper(btrim(coalesce(p_outcome, '')));
  v_op text;
  v_hash text;
  v_idem public.work_idempotency%rowtype;
  v_result jsonb;
begin
  if p_actor_id is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  if p_booking_id is null or p_attempt_id is null then
    raise exception 'Payment attempt not found.' using errcode = 'WH404';
  end if;
  if char_length(v_request_key) not between 8 and 128 then
    raise exception 'A valid request key is required.' using errcode = 'WH422';
  end if;
  if v_outcome not in (
    'CAPTURED', 'AUTHORIZED', 'PENDING', 'FAILED', 'RECONCILIATION_REQUIRED'
  ) then
    raise exception 'Choose a valid payment outcome.' using errcode = 'WH422';
  end if;

  if not exists (
    select 1 from public.work_bookings b
    where b.id = p_booking_id
      and (b.customer_id = p_actor_id or b.worker_user_id = p_actor_id
           or public.is_admin())
  ) then
    if not exists (select 1 from public.work_bookings where id = p_booking_id) then
      raise exception 'Booking not found.' using errcode = 'WH404';
    end if;
    raise exception 'You do not have access to this booking.'
      using errcode = 'WH403';
  end if;

  v_op := 'reconcile_gateway_payment:' || p_booking_id::text || ':' || p_attempt_id::text;
  v_hash := md5(concat_ws('|', p_booking_id::text, p_attempt_id::text,
                          coalesce(v_payment, ''), v_provider_status, v_outcome,
                          coalesce(p_reason, '')));

  insert into public.work_idempotency (
    actor_id, operation, request_key, request_hash
  ) values (
    p_actor_id, v_op, v_request_key, v_hash
  )
  on conflict (actor_id, operation, request_key) do nothing;

  select * into v_idem
  from public.work_idempotency
  where actor_id = p_actor_id and operation = v_op
    and request_key = v_request_key
  for update;
  if v_idem.request_hash <> v_hash then
    raise exception 'This request key was already used with different payment details.'
      using errcode = 'WH409';
  end if;
  if v_idem.status = 'COMPLETED' and v_idem.response is not null then
    return v_idem.response;
  end if;

  v_result := public._work_hire_apply_provider_payment(
    p_booking_id, p_attempt_id, v_payment, v_outcome,
    v_provider_status, p_reason, 'system', p_actor_id, v_request_key
  );

  update public.work_idempotency
  set response = v_result, status = 'COMPLETED'
  where actor_id = p_actor_id and operation = v_op
    and request_key = v_request_key;

  return v_result;
end;
$$;

create or replace function public.work_hire_reconcile_internal(
  p_booking_id uuid,
  p_attempt_id uuid,
  p_payment_id text,
  p_provider_status text,
  p_outcome text,
  p_reason text,
  p_request_id text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return public._work_hire_apply_provider_payment(
    p_booking_id, p_attempt_id, p_payment_id, p_outcome,
    p_provider_status, p_reason, 'system', null, p_request_id
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 8. Webhook inbox / processing / dead-letter RPCs (service_role only)
-- ----------------------------------------------------------------------------
create or replace function public.work_hire_ingest_gateway_event(
  p_provider text,
  p_event_id text,
  p_event_type text,
  p_payload_hash text,
  p_redacted_payload jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_events public.work_gateway_events%rowtype;
begin
  if lower(btrim(coalesce(p_provider, ''))) <> 'razorpay' then
    raise exception 'Unsupported gateway event provider.' using errcode = 'WH422';
  end if;
  if char_length(btrim(coalesce(p_event_id, ''))) not between 1 and 200
     or char_length(btrim(coalesce(p_event_type, ''))) not between 1 and 120
     or char_length(coalesce(p_payload_hash, '')) <> 64 then
    raise exception 'Invalid gateway event metadata.' using errcode = 'WH422';
  end if;

  insert into public.work_gateway_events (
    provider, event_id, event_type, payload_hash, redacted_payload
  ) values (
    'razorpay', btrim(p_event_id), btrim(p_event_type), p_payload_hash,
    coalesce(p_redacted_payload, '{}'::jsonb)
  )
  on conflict (provider, event_id) do nothing;

  select * into v_events
  from public.work_gateway_events
  where provider = 'razorpay' and event_id = btrim(p_event_id)
  for update;

  return jsonb_build_object(
    'event_row_id', v_events.id,
    'status', v_events.status,
    'attempts', v_events.attempts,
    'event_id', v_events.event_id,
    'payload_hash', v_events.payload_hash
  );
end;
$$;

create or replace function public.work_hire_process_gateway_event(
  p_event_row_id uuid,
  p_event_type text,
  p_order_id text default null,
  p_payment_id text default null,
  p_payment_status text default null,
  p_payment_amount_paise bigint default null,
  p_currency text default null,
  p_refund_id text default null,
  p_refund_amount_paise bigint default null,
  p_refund_payment_id text default null,
  p_refund_status text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_event public.work_gateway_events%rowtype;
  v_attempt public.work_payment_attempts%rowtype;
  v_ref public.work_refund_obligations%rowtype;
  v_result jsonb;
  v_outcome text;
  v_refund_outcome text;
  v_refund_ref text := nullif(left(btrim(coalesce(p_refund_id, '')), 200), '');
  v_payment text := nullif(left(btrim(coalesce(p_payment_id, '')), 200), '');
  v_order text := nullif(left(btrim(coalesce(p_order_id, '')), 200), '');
  v_event_type text := lower(btrim(coalesce(p_event_type, '')));
  v_status text := lower(btrim(coalesce(p_refund_status, '')));
  v_matched_refund uuid;
begin
  select * into v_event
  from public.work_gateway_events
  where id = p_event_row_id
  for update;
  if not found then
    raise exception 'Gateway event not found.' using errcode = 'WH404';
  end if;
  if v_event.status in ('PROCESSED', 'IGNORED') then
    return jsonb_build_object(
      'event_row_id', v_event.id, 'status', v_event.status,
      'duplicate', true
    );
  end if;

  update public.work_gateway_events
  set status = 'PROCESSING', attempts = attempts + 1, error_code = null
  where id = v_event.id;

  if v_event_type like 'payment.%' or v_event_type = 'order.paid' then
    if v_payment is null then
      update public.work_gateway_events
      set status = 'IGNORED', processed_at = now(), error_code = 'NO_PAYMENT_ID'
      where id = v_event.id;
      return jsonb_build_object(
        'event_row_id', v_event.id, 'status', 'IGNORED', 'reason', 'NO_PAYMENT_ID'
      );
    end if;

    select * into v_attempt
    from public.work_payment_attempts
    where provider = 'razorpay'
      and (provider_payment_id = v_payment
           or (provider_payment_id is null
               and provider_order_id = v_order))
    order by case when provider_payment_id = v_payment then 0 else 1 end,
             created_at desc
    limit 1
    for update;
    if not found then
      update public.work_gateway_events
      set status = 'IGNORED', processed_at = now(), error_code = 'UNKNOWN_ORDER_PAYMENT'
      where id = v_event.id;
      return jsonb_build_object(
        'event_row_id', v_event.id, 'status', 'IGNORED',
        'reason', 'UNKNOWN_ORDER_PAYMENT'
      );
    end if;

    if v_attempt.provider_order_id is not null and v_order is not null
       and v_attempt.provider_order_id <> v_order then
      update public.work_gateway_events
      set status = 'IGNORED', processed_at = now(), error_code = 'ORDER_MISMATCH'
      where id = v_event.id;
      return jsonb_build_object(
        'event_row_id', v_event.id, 'status', 'IGNORED', 'reason', 'ORDER_MISMATCH'
      );
    end if;

    if p_payment_amount_paise is null
       or p_payment_amount_paise <> v_attempt.amount_paise
       or upper(coalesce(p_currency, '')) <> v_attempt.currency then
      update public.work_payment_attempts
      set status = 'RECONCILIATION_REQUIRED',
          reconciliation_reason = 'Webhook payment amount/currency mismatch.',
          last_verified_at = now(), updated_at = now()
      where id = v_attempt.id
        and status not in ('CAPTURED', 'LATE_UNRECONCILED');
      perform public._work_hire_reconciliation_case(
        v_attempt.booking_id, v_attempt.id, null, v_event.id, 'razorpay',
        'AMOUNT_MISMATCH', v_payment, null, p_payment_amount_paise,
        'Webhook payment amount/currency did not match the stored attempt.'
      );
      update public.work_gateway_events
      set status = 'PROCESSED', processed_at = now(), error_code = 'AMOUNT_MISMATCH'
      where id = v_event.id;
      return jsonb_build_object(
        'event_row_id', v_event.id, 'status', 'PROCESSED',
        'reason', 'AMOUNT_MISMATCH', 'reconciliation_required', true
      );
    end if;

    v_outcome := case
      when v_event_type = 'payment.captured' or v_event_type = 'order.paid'
        then 'CAPTURED'
      when v_event_type = 'payment.authorized' then 'AUTHORIZED'
      when v_event_type = 'payment.failed' then 'FAILED'
      when lower(coalesce(p_payment_status, '')) = 'captured' then 'CAPTURED'
      when lower(coalesce(p_payment_status, '')) = 'authorized' then 'AUTHORIZED'
      when lower(coalesce(p_payment_status, '')) = 'failed' then 'FAILED'
      else 'RECONCILIATION_REQUIRED'
    end;

    v_result := public._work_hire_apply_provider_payment(
      v_attempt.booking_id, v_attempt.id, v_payment, v_outcome,
      coalesce(p_payment_status, v_event_type),
      'Verified Razorpay webhook ' || v_event_type,
      'gateway', null, v_event.event_id
    );

    update public.work_gateway_events
    set status = 'PROCESSED', processed_at = now(),
        error_code = case when (v_result->>'reconciliation_required')::boolean
                          then 'RECONCILIATION_REQUIRED' else null end,
        redacted_payload = jsonb_set(
          coalesce(redacted_payload, '{}'::jsonb),
          '{outcome}', to_jsonb(v_result->>'attempt_status'), true
        )
    where id = v_event.id;
    return jsonb_build_object(
      'event_row_id', v_event.id, 'status', 'PROCESSED',
      'payment_result', v_result,
      'duplicate', false
    );

  elsif v_event_type like 'refund.%' then
    if v_refund_ref is null then
      update public.work_gateway_events
      set status = 'IGNORED', processed_at = now(), error_code = 'NO_REFUND_ID'
      where id = v_event.id;
      return jsonb_build_object(
        'event_row_id', v_event.id, 'status', 'IGNORED', 'reason', 'NO_REFUND_ID'
      );
    end if;

    select * into v_ref
    from public.work_refund_obligations
    where provider = 'razorpay' and provider_refund_id = v_refund_ref
    for update;
    if not found then
      select r.id into v_matched_refund
      from public.work_refund_obligations r
      join public.work_payment_attempts a on a.id = r.payment_attempt_id
      where r.provider = 'razorpay'
        and r.status not in ('PROCESSED', 'REFUNDED')
        and a.provider_payment_id = coalesce(v_refund_payment_id, a.provider_payment_id)
        and p_refund_payment_id is not null
        and r.amount_paise = coalesce(p_refund_amount_paise, r.amount_paise)
        and (r.provider_payment_id is null or r.provider_payment_id = p_refund_payment_id)
      order by r.created_at
      limit 1
      for update of r;
      if v_matched_refund is not null then
        select * into v_ref
        from public.work_refund_obligations where id = v_matched_refund;
      end if;
    end if;

    if v_ref.id is null then
      -- If the payment belongs to us but the refund obligation is unknown,
      -- record an exception rather than silently dropping provider money.
      select * into v_attempt
      from public.work_payment_attempts
      where provider = 'razorpay' and provider_payment_id = p_refund_payment_id
      limit 1;
      if v_attempt.id is not null then
        perform public._work_hire_reconciliation_case(
          v_attempt.booking_id, v_attempt.id, null, v_event.id, 'razorpay',
          'REFUND_UNKNOWN', p_refund_payment_id, v_refund_ref,
          p_refund_amount_paise,
          'Provider refund event does not match a local refund obligation.'
        );
        update public.work_gateway_events
        set status = 'PROCESSED', processed_at = now(), error_code = 'REFUND_UNKNOWN'
        where id = v_event.id;
        return jsonb_build_object(
          'event_row_id', v_event.id, 'status', 'PROCESSED',
          'reason', 'REFUND_UNKNOWN', 'reconciliation_required', true
        );
      end if;
      update public.work_gateway_events
      set status = 'IGNORED', processed_at = now(), error_code = 'UNKNOWN_REFUND'
      where id = v_event.id;
      return jsonb_build_object(
        'event_row_id', v_event.id, 'status', 'IGNORED', 'reason', 'UNKNOWN_REFUND'
      );
    end if;

    if p_refund_amount_paise is not null
       and p_refund_amount_paise <> v_ref.amount_paise then
      perform public._work_hire_reconciliation_case(
        v_ref.booking_id, v_ref.payment_attempt_id, v_ref.id, v_event.id,
        'razorpay', 'PROVIDER_AMOUNT_MISMATCH', p_refund_payment_id,
        v_refund_ref, p_refund_amount_paise,
        'Refund webhook amount did not match the local refund obligation.'
      );
      update public.work_gateway_events
      set status = 'PROCESSED', processed_at = now(), error_code = 'AMOUNT_MISMATCH'
      where id = v_event.id;
      return jsonb_build_object(
        'event_row_id', v_event.id, 'status', 'PROCESSED',
        'reason', 'AMOUNT_MISMATCH', 'reconciliation_required', true
      );
    end if;

    v_refund_outcome := case
      when v_event_type = 'refund.processed' or v_status = 'processed'
        then 'PROCESSED'
      when v_event_type = 'refund.failed' or v_status = 'failed'
        then 'FAILED'
      when v_event_type = 'refund.created' or v_status in ('created', 'pending', 'processed')
        then 'PROCESSING'
      else 'RECONCILIATION_REQUIRED'
    end;
    if v_event_type = 'refund.processed' then
      v_refund_outcome := 'PROCESSED';
    elsif v_event_type = 'refund.failed' then
      v_refund_outcome := 'FAILED';
    elsif v_event_type = 'refund.created' then
      v_refund_outcome := case when v_status = 'processed' then 'PROCESSED'
                               when v_status = 'failed' then 'FAILED'
                               else 'PROCESSING' end;
    end if;

    v_result := public._work_hire_record_refund_result(
      v_ref.id, v_refund_ref, coalesce(p_refund_status, v_event_type),
      v_refund_outcome,
      case when v_refund_outcome = 'FAILED'
           then 'Provider refund webhook reported failure.' end
    );

    update public.work_gateway_events
    set status = 'PROCESSED', processed_at = now(),
        error_code = case when (v_result->>'reconciliation_required')::boolean
                          then v_result->>'status' else null end
    where id = v_event.id;
    return jsonb_build_object(
      'event_row_id', v_event.id, 'status', 'PROCESSED',
      'refund_result', v_result, 'duplicate', false
    );

  else
    update public.work_gateway_events
    set status = 'IGNORED', processed_at = now(), error_code = 'UNSUPPORTED_EVENT'
    where id = v_event.id;
    return jsonb_build_object(
      'event_row_id', v_event.id, 'status', 'IGNORED',
      'reason', 'UNSUPPORTED_EVENT'
    );
  end if;
end;
$$;

create or replace function public.work_hire_mark_gateway_event_failed(
  p_event_row_id uuid,
  p_error_code text,
  p_permanent boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_event public.work_gateway_events%rowtype;
  v_dead boolean := false;
begin
  select * into v_event
  from public.work_gateway_events
  where id = p_event_row_id
  for update;
  if not found then
    raise exception 'Gateway event not found.' using errcode = 'WH404';
  end if;
  if v_event.status in ('PROCESSED', 'IGNORED') then
    return jsonb_build_object('status', v_event.status);
  end if;
  v_dead := coalesce(p_permanent, false) or v_event.attempts >= 5;
  update public.work_gateway_events
  set status = case when v_dead then 'DEAD_LETTER' else 'FAILED' end,
      error_code = left(coalesce(nullif(btrim(p_error_code), ''),
                                 'PROCESSING_FAILED'), 120),
      processed_at = case when v_dead then now() else processed_at end
  where id = v_event.id;

  if v_dead then
    perform public._work_hire_reconciliation_case(
      null, null, null, v_event.id, v_event.provider, 'WEBHOOK_DEAD_LETTER',
      null, null, null,
      'Webhook event ' || v_event.event_id || ' moved to dead letter.'
    );
    insert into public.work_booking_notifications (
      user_id, booking_id, template_key, dedup_key, safe_payload
    )
    select p.id, null, 'gateway_dead_letter',
           'notify:gateway_dead_letter:' || v_event.id::text,
           jsonb_build_object('event_id', v_event.event_id,
                              'event_type', v_event.event_type)
    from public.profiles p
    where p.role = 'admin'
    on conflict (dedup_key) do nothing;
  end if;
  return jsonb_build_object(
    'status', case when v_dead then 'DEAD_LETTER' else 'FAILED' end,
    'attempts', v_event.attempts
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 9. Refund workflow RPCs (service_role only)
-- ----------------------------------------------------------------------------
create or replace function public.work_hire_admin_request_refund(
  p_actor_id uuid,
  p_booking_id uuid,
  p_amount_paise bigint,
  p_reason text,
  p_request_key text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_amount bigint := coalesce(p_amount_paise, 0);
  v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 500), '');
  v_request_key text := btrim(coalesce(p_request_key, ''));
  v_op text;
  v_hash text;
  v_idem public.work_idempotency%rowtype;
  v_booking public.work_bookings%rowtype;
  v_ob public.work_payment_obligations%rowtype;
  v_attempt public.work_payment_attempts%rowtype;
  v_reserved bigint := 0;
  v_refund_id uuid;
  v_response jsonb;
begin
  if p_actor_id is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.profiles
    where id = p_actor_id and role = 'admin'
  ) then
    raise exception 'Only an administrator can request an adjustment refund.'
      using errcode = 'WH403';
  end if;
  if p_booking_id is null then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;
  if v_amount <= 0 then
    raise exception 'Enter a refund amount greater than zero.' using errcode = 'WH422';
  end if;
  if v_reason is null or char_length(v_reason) < 3 then
    raise exception 'Enter a refund reason (at least 3 characters).'
      using errcode = 'WH422';
  end if;
  if char_length(v_request_key) not between 8 and 128 then
    raise exception 'A valid request key is required.' using errcode = 'WH422';
  end if;

  v_op := 'admin_refund:' || p_booking_id::text;
  v_hash := md5(concat_ws('|', p_booking_id::text, v_amount::text, v_reason));

  insert into public.work_idempotency (
    actor_id, operation, request_key, request_hash
  ) values (
    p_actor_id, v_op, v_request_key, v_hash
  )
  on conflict (actor_id, operation, request_key) do nothing;

  select * into v_idem
  from public.work_idempotency
  where actor_id = p_actor_id and operation = v_op
    and request_key = v_request_key
  for update;
  if v_idem.request_hash <> v_hash then
    raise exception 'This request key was already used with different refund details.'
      using errcode = 'WH409';
  end if;
  if v_idem.status = 'COMPLETED' and v_idem.response is not null then
    return v_idem.response;
  end if;

  select * into v_booking
  from public.work_bookings
  where id = p_booking_id
  for update;
  if not found then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;

  select * into v_ob
  from public.work_payment_obligations
  where booking_id = p_booking_id
    and captured_paise > 0
    and captured_payment_attempt_id is not null
  order by case when purpose = 'BALANCE' then 1 else 2 end
  limit 1
  for update;
  if not found then
    raise exception 'No captured payment is available to refund.'
      using errcode = 'WH409';
  end if;

  select * into v_attempt
  from public.work_payment_attempts
  where id = v_ob.captured_payment_attempt_id
  for update;
  if not found or v_attempt.provider_payment_id is null then
    raise exception 'The captured payment has no provider reference to refund.'
      using errcode = 'WH409';
  end if;

  -- Pending/ambiguous/processed refunds reserve amount; a definitive provider
  -- failure (FAILED) does not, so an admin can request a fresh refund later.
  select coalesce(sum(r.amount_paise), 0) into v_reserved
  from public.work_refund_obligations r
  where r.booking_id = p_booking_id
    and r.payment_attempt_id = v_attempt.id
    and r.status in (
      'REQUESTED', 'PROCESSING', 'PROCESSED', 'RECONCILIATION_REQUIRED',
      'REFUNDED', 'NEEDS_ASSISTANCE'
    );

  if v_reserved + v_amount > v_ob.captured_paise then
    raise exception 'Refunds cannot exceed the captured amount.'
      using errcode = 'WH422';
  end if;

  insert into public.work_refund_obligations (
    booking_id, payment_attempt_id, amount_paise, reason, policy_version,
    status, dedup_key, provider, provider_payment_id, operation_key
  ) values (
    p_booking_id, v_attempt.id, v_amount, v_reason, v_booking.policy_version,
    'REQUESTED',
    'refund:' || p_booking_id::text || ':ADMIN:' ||
      replace(gen_random_uuid()::text, '-', ''),
    v_attempt.provider, v_attempt.provider_payment_id,
    'admin_refund:' || p_booking_id::text || ':' ||
      replace(gen_random_uuid()::text, '-', '')
  )
  returning id into v_refund_id;

  update public.work_payment_obligations
  set status = 'REFUND_PENDING', updated_at = now()
  where id = v_ob.id and status = 'CAPTURED';

  v_response := jsonb_build_object(
    'refund_id', v_refund_id,
    'booking_id', p_booking_id,
    'amount_paise', v_amount,
    'status', 'REQUESTED',
    'provider', v_attempt.provider
  );
  update public.work_idempotency
  set response = v_response, status = 'COMPLETED'
  where actor_id = p_actor_id and operation = v_op
    and request_key = v_request_key;
  return v_response;
end;
$$;

create or replace function public.work_hire_claim_refunds_for_processing(
  p_limit integer default 10
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 10), 1), 50);
  v_ref public.work_refund_obligations%rowtype;
  v_attempt public.work_payment_attempts%rowtype;
  v_rows jsonb := '[]'::jsonb;
begin
  for v_ref in
    select r.*
    from public.work_refund_obligations r
    where r.status = 'REQUESTED'
      and r.provider = 'razorpay'
    order by r.created_at
    limit v_limit
    for update skip locked
  loop
    select * into v_attempt
    from public.work_payment_attempts
    where id = v_ref.payment_attempt_id;
    if v_attempt.id is null or v_attempt.provider_payment_id is null then
      update public.work_refund_obligations
      set status = 'RECONCILIATION_REQUIRED',
          failure_reason = 'Captured provider payment id is missing.',
          last_checked_at = now(), updated_at = now()
      where id = v_ref.id;
      perform public._work_hire_reconciliation_case(
        v_ref.booking_id, v_ref.payment_attempt_id, v_ref.id, null,
        'razorpay', 'REFUND_STATE_UNKNOWN', null, null,
        v_ref.amount_paise, 'Refund has no provider payment id.'
      );
    else
      update public.work_refund_obligations
      set status = 'PROCESSING',
          provider_payment_id = coalesce(provider_payment_id, v_attempt.provider_payment_id),
          attempt_count = attempt_count + 1,
          last_checked_at = now(), updated_at = now()
      where id = v_ref.id
      returning * into v_ref;
      v_rows := v_rows || jsonb_build_array(jsonb_build_object(
        'refund_id', v_ref.id,
        'booking_id', v_ref.booking_id,
        'payment_attempt_id', v_ref.payment_attempt_id,
        'payment_id', v_ref.provider_payment_id,
        'amount_paise', v_ref.amount_paise,
        'operation_key', v_ref.operation_key,
        'provider', v_ref.provider
      ));
    end if;
  end loop;
  return v_rows;
end;
$$;

create or replace function public.work_hire_list_refunds_for_reconciliation(
  p_limit integer default 20
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 20), 1), 50);
  v_rows jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object(
    'refund_id', r.id,
    'booking_id', r.booking_id,
    'payment_attempt_id', r.payment_attempt_id,
    'payment_id', coalesce(r.provider_payment_id, a.provider_payment_id),
    'provider_refund_id', r.provider_refund_id,
    'amount_paise', r.amount_paise,
    'operation_key', r.operation_key,
    'status', r.status,
    'attempt_count', r.attempt_count
  ) order by r.created_at), '[]'::jsonb)
  into v_rows
  from (
    select * from public.work_refund_obligations
    where provider = 'razorpay'
      and status in ('PROCESSING', 'RECONCILIATION_REQUIRED')
    order by updated_at
    limit v_limit
  ) r
  left join public.work_payment_attempts a on a.id = r.payment_attempt_id;
  return v_rows;
end;
$$;

create or replace function public.work_hire_record_gateway_refund_result(
  p_refund_id uuid,
  p_provider_refund_id text,
  p_provider_status text,
  p_outcome text,
  p_failure_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return public._work_hire_record_refund_result(
    p_refund_id, p_provider_refund_id, p_provider_status, p_outcome,
    p_failure_reason
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 10. Permissions: new objects are backend-only; no direct client grants
-- ----------------------------------------------------------------------------
alter table public.work_hire_payment_settings enable row level security;
alter table public.work_gateway_events enable row level security;
alter table public.work_payment_reconciliation_cases enable row level security;

revoke all on table public.work_hire_payment_settings from public, anon, authenticated;
revoke all on table public.work_gateway_events from public, anon, authenticated;
revoke all on table public.work_payment_reconciliation_cases from public, anon, authenticated;
revoke all on table public.work_payment_attempts from public, anon, authenticated;
revoke all on table public.work_refund_obligations from public, anon, authenticated;

grant select, insert, update on table public.work_hire_payment_settings to service_role;
grant select, insert, update on table public.work_gateway_events to service_role;
grant select, insert, update on table public.work_payment_reconciliation_cases to service_role;
grant select, insert, update on table public.work_payment_attempts to service_role;
grant select, insert, update on table public.work_refund_obligations to service_role;
grant select, insert, update on table public.work_payment_obligations to service_role;
grant select, insert, update on table public.work_bookings to service_role;
grant select, insert, update on table public.work_idempotency to service_role;
grant select, insert, update on table public.work_active_reservations to service_role;
grant select, insert, update on table public.work_booking_status_history to service_role;
grant select, insert on table public.work_booking_notifications to service_role;
grant select on table public.profiles to service_role;

revoke all on function public._work_hire_obligate_refund(uuid, uuid, bigint, text, text)
  from public, anon, authenticated;
revoke all on function public._work_hire_payment_settings()
  from public, anon, authenticated;
revoke all on function public._work_hire_reconciliation_case(uuid, uuid, uuid, uuid, text, text, text, text, bigint, text)
  from public, anon, authenticated;
revoke all on function public._work_hire_apply_provider_payment(uuid, uuid, text, text, text, text, text, uuid, text)
  from public, anon, authenticated;
revoke all on function public._work_hire_record_refund_result(uuid, text, text, text, text)
  from public, anon, authenticated;

revoke all on function public.work_hire_get_payment_settings()
  from public, anon, authenticated;
revoke all on function public.work_hire_begin_gateway_order(uuid, uuid, text, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_attach_gateway_order(uuid, uuid, uuid, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_mark_gateway_order_ambiguous(uuid, uuid, uuid, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_mark_gateway_order_failed(uuid, uuid, uuid, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_list_attempts_for_reconciliation(integer)
  from public, anon, authenticated;
revoke all on function public.work_hire_get_attempt_for_verification(uuid, uuid, uuid)
  from public, anon, authenticated;
revoke all on function public.work_hire_verify_gateway_payment(uuid, uuid, uuid, text, text, text, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_reconcile_gateway_attempt(uuid, uuid, uuid, text, text, text, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_reconcile_internal(uuid, uuid, text, text, text, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_ingest_gateway_event(text, text, text, text, jsonb)
  from public, anon, authenticated;
revoke all on function public.work_hire_process_gateway_event(uuid, text, text, text, text, bigint, text, text, bigint, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_mark_gateway_event_failed(uuid, text, boolean)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_request_refund(uuid, uuid, bigint, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_claim_refunds_for_processing(integer)
  from public, anon, authenticated;
revoke all on function public.work_hire_list_refunds_for_reconciliation(integer)
  from public, anon, authenticated;
revoke all on function public.work_hire_record_gateway_refund_result(uuid, text, text, text, text)
  from public, anon, authenticated;

grant execute on function public._work_hire_payment_settings() to service_role;
grant execute on function public._work_hire_reconciliation_case(uuid, uuid, uuid, uuid, text, text, text, text, bigint, text) to service_role;
grant execute on function public._work_hire_apply_provider_payment(uuid, uuid, text, text, text, text, text, uuid, text) to service_role;
grant execute on function public._work_hire_record_refund_result(uuid, text, text, text, text) to service_role;
grant execute on function public.work_hire_get_payment_settings() to service_role;
grant execute on function public.work_hire_begin_gateway_order(uuid, uuid, text, text, text) to service_role;
grant execute on function public.work_hire_attach_gateway_order(uuid, uuid, uuid, text, text) to service_role;
grant execute on function public.work_hire_mark_gateway_order_ambiguous(uuid, uuid, uuid, text, text) to service_role;
grant execute on function public.work_hire_mark_gateway_order_failed(uuid, uuid, uuid, text, text) to service_role;
grant execute on function public.work_hire_list_attempts_for_reconciliation(integer) to service_role;
grant execute on function public.work_hire_get_attempt_for_verification(uuid, uuid, uuid) to service_role;
grant execute on function public.work_hire_verify_gateway_payment(uuid, uuid, uuid, text, text, text, text, text) to service_role;
grant execute on function public.work_hire_reconcile_gateway_attempt(uuid, uuid, uuid, text, text, text, text, text) to service_role;
grant execute on function public.work_hire_reconcile_internal(uuid, uuid, text, text, text, text, text) to service_role;
grant execute on function public.work_hire_ingest_gateway_event(text, text, text, text, jsonb) to service_role;
grant execute on function public.work_hire_process_gateway_event(uuid, text, text, text, text, bigint, text, text, bigint, text, text) to service_role;
grant execute on function public.work_hire_mark_gateway_event_failed(uuid, text, boolean) to service_role;
grant execute on function public.work_hire_admin_request_refund(uuid, uuid, bigint, text, text) to service_role;
grant execute on function public.work_hire_claim_refunds_for_processing(integer) to service_role;
grant execute on function public.work_hire_list_refunds_for_reconciliation(integer) to service_role;
grant execute on function public.work_hire_record_gateway_refund_result(uuid, text, text, text, text) to service_role;

-- Existing Phase 3 fake RPC grants remain unchanged (fake test gateway only).

commit;

-- ============================================================================
-- READ-ONLY POST-CHECK (optional; run manually after applying)
-- ============================================================================
-- select table_name from information_schema.tables
--  where table_schema = 'public'
--    and table_name in (
--      'work_hire_payment_settings', 'work_gateway_events',
--      'work_payment_reconciliation_cases');
-- select conname, pg_get_constraintdef(oid)
--  from pg_constraint
--  where conrelid in ('public.work_payment_attempts'::regclass,
--                     'public.work_refund_obligations'::regclass)
--  order by conname;
-- select proname, proacl from pg_proc
--  where pronamespace = 'public'::regnamespace
--    and (proname like 'work_hire_%gateway%' or proname like 'work_hire_%refund%')
--  order by proname;
-- ============================================================================

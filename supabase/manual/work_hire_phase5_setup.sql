-- ============================================================================
-- Lee_shop - Work Hire Phase 5 (Admin operations, permissions, audit,
-- notifications delivery, privacy/security hardening)
--
-- PREREQUISITE: run work_hire_setup.sql, work_hire_phase2_setup.sql,
-- work_hire_phase3_setup.sql and work_hire_phase4_setup.sql first.
-- THIS SCRIPT IS WRITTEN BUT NOT APPLIED. Do not run against production
-- without owner approval and a backup.
--
-- WHAT THIS SCRIPT ADDS (additive; legacy and Phase 2/3/4 paths preserved)
--   * public.work_admin_permissions: per-admin least-privilege permissions
--       (verification.review, booking.support, refund.request,
--        refund.approve, payment.reconcile, category.manage, audit.read).
--     Existing profiles.role = 'admin' users are bootstrapped with all
--     permissions; permissions can be revoked later via service_role RPC.
--   * public.work_admin_audit_log: append-only, redacted admin action history
--     (actor, action, target, reason, correlation id, safe metadata).
--   * public.work_rate_limit_events + helper: simple server-side rate limits
--     for sensitive admin actions (refund, verification, category, disputes,
--     reconciliation).
--   * Permission-checked, audited SECURITY DEFINER admin RPCs for:
--       worker verification, category management, booking list/detail,
--       payments list, refunds list/approve (two-person approval for
--       admin-requested provider refunds), reconciliation cases list/resolve,
--       disputes list/assign/resolve, payout readiness (estimate only,
--       payouts disabled, no identity/bank documents collected), audit log.
--   * Replaced Phase 4 work_hire_admin_request_refund and
--     work_hire_claim_refunds_for_processing to enforce refund.request,
--     record requested_by, and only claim admin-requested refunds after a
--     different admin with refund.approve has approved them. Automatic
--     cancellation/late-capture refunds have requested_by IS NULL and keep
--     their Phase 3/4 behavior.
--   * Notifications: own-inbox RLS fixed (auth.uid() = user_id, no admin
--     requirement), Work Hire notification dedupe index, outbox delivery
--     consumer that maps safe templates into public.notifications with
--     dedupe/retry and optional pg_cron schedule when available.
--     Supports scoped admin/support notifications for disputes and
--     reconciliation exceptions. No FCM deployment in this phase.
--   * Privacy: exact address/contact is only returned by the support-gated
--     booking detail RPC; audit metadata is explicitly whitelisted; payout
--     readiness never reads or stores identity/bank documents (D8 deferred).
--   * No provider secrets, no live payments, no payout execution.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1. Admin permissions, rate limits, audit log
-- ----------------------------------------------------------------------------

create table if not exists public.work_admin_permissions (
  user_id uuid not null
    references public.profiles(id) on delete cascade,
  permission text not null
    check (permission in (
      'verification.review', 'booking.support', 'refund.request',
      'refund.approve', 'payment.reconcile', 'category.manage', 'audit.read'
    )),
  granted_by uuid references public.profiles(id) on delete set null,
  granted_at timestamptz not null default now(),
  primary key (user_id, permission)
);

alter table public.work_admin_permissions enable row level security;

-- Bootstrap all permissions to existing admins once. Revocation is a later
-- explicit service_role action; the primary key keeps this idempotent.
insert into public.work_admin_permissions (user_id, permission)
select p.id, perms.permission
from public.profiles p
cross join (
  values
    ('verification.review'),
    ('booking.support'),
    ('refund.request'),
    ('refund.approve'),
    ('payment.reconcile'),
    ('category.manage'),
    ('audit.read')
) as perms(permission)
where p.role = 'admin'
on conflict (user_id, permission) do nothing;

create table if not exists public.work_rate_limit_events (
  id bigint generated always as identity primary key,
  bucket text not null
    check (char_length(bucket) between 1 and 80),
  actor_id uuid not null
    references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now()
);

create index if not exists idx_work_rate_limit_events_lookup
  on public.work_rate_limit_events (bucket, actor_id, created_at desc);

alter table public.work_rate_limit_events enable row level security;

create table if not exists public.work_admin_audit_log (
  id bigint generated always as identity primary key,
  actor_id uuid references public.profiles(id) on delete set null,
  action text not null
    check (char_length(action) between 2 and 80),
  target_type text not null
    check (char_length(target_type) between 2 and 60),
  target_id text
    check (target_id is null or char_length(target_id) <= 120),
  reason text
    check (reason is null or char_length(reason) <= 500),
  correlation_id text not null
    check (char_length(correlation_id) between 8 and 80),
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_work_admin_audit_log_created
  on public.work_admin_audit_log (created_at desc, id desc);
create index if not exists idx_work_admin_audit_log_actor
  on public.work_admin_audit_log (actor_id, created_at desc);
create index if not exists idx_work_admin_audit_log_target
  on public.work_admin_audit_log (target_type, target_id);

alter table public.work_admin_audit_log enable row level security;

drop trigger if exists trg_work_admin_audit_log_immutable
  on public.work_admin_audit_log;
create trigger trg_work_admin_audit_log_immutable
  before update or delete on public.work_admin_audit_log
  for each row execute function public._work_hire_forbid_mutation();

-- ----------------------------------------------------------------------------
-- 2. Additive security columns for two-person refund approval, dispute
--    assignment and reconciliation case resolution
-- ----------------------------------------------------------------------------

alter table public.work_refund_obligations
  add column if not exists requested_by uuid
    references public.profiles(id) on delete set null,
  add column if not exists approved_by uuid
    references public.profiles(id) on delete set null,
  add column if not exists approved_at timestamptz,
  add column if not exists approval_note text
    check (approval_note is null or char_length(approval_note) <= 500);

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'work_refund_obligations_two_person_check'
      and conrelid = 'public.work_refund_obligations'::regclass
  ) then
    alter table public.work_refund_obligations
      add constraint work_refund_obligations_two_person_check
      check (
        approved_by is null
        or requested_by is null
        or approved_by <> requested_by
      );
  end if;
end;
$$;

alter table public.work_booking_disputes
  add column if not exists assigned_to uuid
    references public.profiles(id) on delete set null;

alter table public.work_payment_reconciliation_cases
  add column if not exists resolution_note text
    check (resolution_note is null or char_length(resolution_note) <= 500),
  add column if not exists resolved_by uuid
    references public.profiles(id) on delete set null;

-- ----------------------------------------------------------------------------
-- 3. Internal helpers (not granted to API roles)
-- ----------------------------------------------------------------------------

create or replace function public.work_hire_admin_has_permission(
  p_user_id uuid,
  p_permission text
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    p_user_id is not null
    and exists (
      select 1
      from public.profiles p
      join public.work_admin_permissions ap on ap.user_id = p.id
      where p.id = p_user_id
        and p.role = 'admin'
        and ap.permission = p_permission
    );
$$;

-- RLS/guard-callable wrapper: checks only the current caller, never another
-- user. Granted to authenticated so policies and guard triggers can enforce
-- the same permission table as the admin RPCs.
create or replace function public.work_hire_has_permission(
  p_permission text
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.work_hire_admin_has_permission(auth.uid(), p_permission);
$$;

create or replace function public._work_hire_has_any_permission(
  p_user_id uuid,
  p_permissions text[]
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    p_user_id is not null
    and exists (
      select 1
      from public.profiles p
      join public.work_admin_permissions ap on ap.user_id = p.id
      where p.id = p_user_id
        and p.role = 'admin'
        and ap.permission = any(p_permissions)
    );
$$;

create or replace function public._work_hire_require_permission(
  p_permission text,
  p_message text default 'You do not have permission to do that.'
)
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  if not public.work_hire_admin_has_permission(v_uid, p_permission) then
    raise exception '%', p_message using errcode = 'WH403';
  end if;
  return v_uid;
end;
$$;

create or replace function public._work_hire_require_any_permission(
  p_permissions text[],
  p_message text default 'You do not have permission to do that.'
)
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  if not public._work_hire_has_any_permission(v_uid, p_permissions) then
    raise exception '%', p_message using errcode = 'WH403';
  end if;
  return v_uid;
end;
$$;

create or replace function public._work_hire_rate_limit(
  p_bucket text,
  p_actor uuid,
  p_limit integer,
  p_window_seconds integer
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_limit integer := greatest(coalesce(p_limit, 1), 1);
  v_window integer := greatest(coalesce(p_window_seconds, 60), 1);
  v_count integer;
begin
  if p_actor is null then
    return;
  end if;

  delete from public.work_rate_limit_events
  where bucket = p_bucket
    and actor_id = p_actor
    and created_at < now() - make_interval(secs => v_window * 2);

  select count(*) into v_count
  from public.work_rate_limit_events
  where bucket = p_bucket
    and actor_id = p_actor
    and created_at > now() - make_interval(secs => v_window);

  if v_count >= v_limit then
    raise exception 'Too many requests. Please wait a moment and try again.'
      using errcode = 'WH429';
  end if;

  insert into public.work_rate_limit_events (bucket, actor_id)
  values (left(p_bucket, 80), p_actor);
end;
$$;

-- Append-only, redacted admin audit writer. Metadata is re-filtered here
-- (defense in depth, never trusting callers): only whitelisted non-sensitive
-- keys and scalar values with bounded lengths are stored. Address, contact,
-- notes, tokens, secrets, identity/document/bank data and raw provider
-- payloads are always dropped.
create or replace function public._work_hire_admin_audit(
  p_actor_id uuid,
  p_action text,
  p_target_type text,
  p_target_id text,
  p_reason text,
  p_correlation_id text,
  p_metadata jsonb default '{}'::jsonb
)
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id bigint;
  v_correlation text;
  v_metadata jsonb := '{}'::jsonb;
  v_key text;
  v_val jsonb;
  v_clean jsonb;
  v_count integer := 0;
begin
  v_correlation := coalesce(
    nullif(left(btrim(coalesce(p_correlation_id, '')), 80), ''),
    'corr-' || replace(gen_random_uuid()::text, '-', '')
  );

  if p_metadata is not null and jsonb_typeof(p_metadata) = 'object' then
    for v_key, v_val in
      select key, value from jsonb_each(p_metadata)
    loop
      exit when v_count >= 20;
      if v_key not in (
        'booking_id', 'payment_attempt_id', 'dispute_id', 'case_id',
        'refund_id', 'worker_id', 'worker_profile_id', 'user_id',
        'category_id', 'permission', 'granted', 'slug', 'active',
        'was_active', 'status', 'from_status', 'to_status', 'amount_paise',
        'provider', 'approval_required', 'outcome',
        'provider_financial_action', 'requested_by', 'assigned_to',
        'assigned_name', 'previous_assignee', 'kind', 'role',
        'captured_paise', 'refunded_paise', 'commission_paise',
        'estimated_worker_share_paise', 'resolved_by',
        'private_details_included', 'support_scope'
      ) then
        continue;
      end if;
      if v_key ~* '(address|contact|phone|mobile|token|secret|document|bank|identity|notes|password|signature|sample|raw|reason)' then
        continue;
      end if;
      if jsonb_typeof(v_val) = 'string' then
        v_clean := to_jsonb(left(v_val #>> '{}', 120));
      elsif jsonb_typeof(v_val) in ('number', 'boolean') then
        v_clean := v_val;
      elsif jsonb_typeof(v_val) = 'null' then
        v_clean := 'null'::jsonb;
      else
        continue;
      end if;
      v_metadata := v_metadata || jsonb_build_object(v_key, v_clean);
      v_count := v_count + 1;
    end loop;
  end if;

  insert into public.work_admin_audit_log (
    actor_id, action, target_type, target_id, reason, correlation_id, metadata
  ) values (
    p_actor_id,
    left(btrim(coalesce(p_action, 'unknown')), 80),
    left(btrim(coalesce(p_target_type, 'unknown')), 60),
    nullif(left(btrim(coalesce(p_target_id, '')), 120), ''),
    nullif(left(btrim(coalesce(p_reason, '')), 500), ''),
    left(v_correlation, 80),
    v_metadata
  )
  returning id into v_id;
  return v_id;
end;
$$;

-- ----------------------------------------------------------------------------
-- 4. Permission context + permission administration (service_role only)
-- ----------------------------------------------------------------------------

create or replace function public.work_hire_admin_context()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_is_admin boolean := false;
  v_permissions jsonb := '[]'::jsonb;
begin
  if v_uid is null then
    return jsonb_build_object('is_admin', false, 'permissions', '[]'::jsonb);
  end if;

  select exists (
    select 1 from public.profiles where id = v_uid and role = 'admin'
  ) into v_is_admin;

  if v_is_admin then
    select coalesce(jsonb_agg(ap.permission order by ap.permission), '[]'::jsonb)
    into v_permissions
    from public.work_admin_permissions ap
    where ap.user_id = v_uid;
  end if;

  return jsonb_build_object(
    'is_admin', v_is_admin,
    'permissions', v_permissions
  );
end;
$$;

create or replace function public.work_hire_admin_set_permission(
  p_actor_id uuid,
  p_user_id uuid,
  p_permission text,
  p_granted boolean,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_permission text := btrim(coalesce(p_permission, ''));
  v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 500), '');
  v_actor_is_admin boolean := false;
  v_is_admin boolean;
begin
  if p_actor_id is null then
    raise exception 'You must be signed in.' using errcode = '42501';
  end if;
  select exists (
    select 1 from public.profiles
    where id = p_actor_id and role = 'admin'
  ) into v_actor_is_admin;
  if not v_actor_is_admin then
    raise exception 'An administrator account is required for this action.'
      using errcode = 'WH403';
  end if;
  if p_user_id is null then
    raise exception 'Choose a user.' using errcode = 'WH422';
  end if;
  if v_permission not in (
    'verification.review', 'booking.support', 'refund.request',
    'refund.approve', 'payment.reconcile', 'category.manage', 'audit.read'
  ) then
    raise exception 'Choose a valid admin permission.' using errcode = 'WH422';
  end if;
  if p_granted is null then
    raise exception 'Choose whether to grant or revoke the permission.'
      using errcode = 'WH422';
  end if;

  select exists (
    select 1 from public.profiles
    where id = p_user_id and role = 'admin'
  ) into v_is_admin;
  if not v_is_admin then
    raise exception 'Permissions can only be assigned to an admin account.'
      using errcode = 'WH422';
  end if;

  if p_granted then
    insert into public.work_admin_permissions (user_id, permission, granted_by)
    values (p_user_id, v_permission, p_actor_id)
    on conflict (user_id, permission) do update
      set granted_by = excluded.granted_by;
  else
    delete from public.work_admin_permissions
    where user_id = p_user_id and permission = v_permission;
  end if;

  perform public._work_hire_admin_audit(
    p_actor_id,
    case when p_granted then 'permission.grant' else 'permission.revoke' end,
    'admin_user',
    p_user_id::text,
    v_reason,
    null,
    jsonb_build_object('permission', v_permission, 'granted', p_granted)
  );

  return jsonb_build_object(
    'user_id', p_user_id,
    'permission', v_permission,
    'granted', p_granted
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 5. Worker verification and category management (permission-checked,
--    audited equivalents of the existing direct writes)
-- ----------------------------------------------------------------------------

create or replace function public.work_hire_admin_set_worker_status(
  p_worker_id uuid,
  p_action text,
  p_reason text default null,
  p_correlation_id text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_action text := lower(btrim(coalesce(p_action, '')));
  v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 500), '');
  v_worker public.worker_profiles%rowtype;
  v_old_status text;
  v_next_status text;
  v_next_reason text;
begin
  v_uid := public._work_hire_require_permission(
    'verification.review',
    'You do not have permission to review worker verification.'
  );
  if p_worker_id is null then
    raise exception 'Worker profile not found.' using errcode = 'WH404';
  end if;
  perform public._work_hire_rate_limit(
    'admin_worker_status', v_uid, 60, 600
  );

  select * into v_worker
  from public.worker_profiles
  where id = p_worker_id
  for update;
  if not found then
    raise exception 'Worker profile not found.' using errcode = 'WH404';
  end if;
  v_old_status := v_worker.verification_status;

  if v_action = 'approve' then
    if v_old_status not in ('PENDING', 'REJECTED') then
      raise exception 'Only pending or resubmitted profiles can be approved.'
        using errcode = 'WH409';
    end if;
    v_next_status := 'APPROVED';
    v_next_reason := null;
  elsif v_action = 'reject' then
    if v_old_status not in ('PENDING', 'APPROVED') then
      raise exception 'This profile cannot be rejected in its current state.'
        using errcode = 'WH409';
    end if;
    if v_reason is null or char_length(v_reason) < 3 then
      raise exception 'Add a short reason for the worker.'
        using errcode = 'WH422';
    end if;
    v_next_status := 'REJECTED';
    v_next_reason := v_reason;
  elsif v_action = 'suspend' then
    if v_old_status <> 'APPROVED' then
      raise exception 'Only an approved worker can be suspended.'
        using errcode = 'WH409';
    end if;
    if v_reason is null or char_length(v_reason) < 3 then
      raise exception 'Add a short reason for the worker.'
        using errcode = 'WH422';
    end if;
    v_next_status := 'SUSPENDED';
    v_next_reason := v_reason;
  else
    raise exception 'Choose a valid verification action.'
      using errcode = 'WH422';
  end if;

  -- The Phase 1 guard trigger stamps reviewed_at/reviewed_by and updated_at.
  update public.worker_profiles
  set verification_status = v_next_status,
      status_reason = v_next_reason
  where id = p_worker_id
  returning * into v_worker;

  perform public._work_hire_admin_audit(
    v_uid,
    'worker.verification.' || v_action,
    'worker_profile',
    p_worker_id::text,
    v_reason,
    p_correlation_id,
    jsonb_build_object(
      'from_status', v_old_status,
      'to_status', v_next_status
    )
  );

  return to_jsonb(v_worker);
end;
$$;

create or replace function public.work_hire_admin_upsert_work_category(
  p_category_id uuid,
  p_slug text,
  p_display_name text,
  p_description text default null,
  p_ordering integer default 100,
  p_active boolean default true,
  p_correlation_id text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_slug text := lower(btrim(coalesce(p_slug, '')));
  v_name text := btrim(coalesce(p_display_name, ''));
  v_description text := nullif(btrim(coalesce(p_description, '')), '');
  v_ordering integer := coalesce(p_ordering, 100);
  v_active boolean := coalesce(p_active, true);
  v_row public.work_categories%rowtype;
  v_old_active boolean;
begin
  v_uid := public._work_hire_require_permission(
    'category.manage',
    'You do not have permission to manage Work Hire categories.'
  );
  perform public._work_hire_rate_limit(
    'admin_work_category', v_uid, 60, 600
  );

  if v_slug !~ '^[a-z0-9]+(-[a-z0-9]+)*$' or char_length(v_slug) not between 2 and 60 then
    raise exception 'Slug must use lowercase letters, numbers and hyphens (2-60 characters).'
      using errcode = 'WH422';
  end if;
  if char_length(v_name) not between 2 and 80 then
    raise exception 'Display name must be 2-80 characters.'
      using errcode = 'WH422';
  end if;
  if v_description is not null and char_length(v_description) > 500 then
    raise exception 'Description must be 500 characters or fewer.'
      using errcode = 'WH422';
  end if;
  if v_ordering not between 0 and 10000 then
    raise exception 'Ordering must be between 0 and 10000.'
      using errcode = 'WH422';
  end if;

  begin
    if p_category_id is null then
      insert into public.work_categories (
        slug, display_name, description, active, ordering
      ) values (
        v_slug, v_name, v_description, v_active, v_ordering
      )
      returning * into v_row;

      perform public._work_hire_admin_audit(
        v_uid,
        'category.create',
        'work_category',
        v_row.id::text,
        v_name,
        p_correlation_id,
        jsonb_build_object(
          'slug', v_row.slug,
          'active', v_row.active
        )
      );
    else
      select * into v_row
      from public.work_categories
      where id = p_category_id
      for update;
      if not found then
        raise exception 'That category could not be found.'
          using errcode = 'WH404';
      end if;
      v_old_active := v_row.active;

      update public.work_categories
      set slug = v_slug,
          display_name = v_name,
          description = v_description,
          ordering = v_ordering,
          active = v_active
      where id = p_category_id
      returning * into v_row;

      perform public._work_hire_admin_audit(
        v_uid,
        'category.update',
        'work_category',
        v_row.id::text,
        v_name,
        p_correlation_id,
        jsonb_build_object(
          'slug', v_row.slug,
          'was_active', v_old_active,
          'active', v_row.active
        )
      );
    end if;
  exception when unique_violation then
    raise exception 'A category with this slug already exists.'
      using errcode = 'WH409';
  end;

  return to_jsonb(v_row);
end;
$$;

-- ----------------------------------------------------------------------------
-- 5b. Direct-write hardening: revoked admin-role users cannot bypass the new
--     permission table through table writes on worker verification or Work
--     Hire categories. (Existing Phase 1/2 trigger behavior is preserved,
--     only the admin check now requires the matching permission.)
-- ----------------------------------------------------------------------------

drop policy if exists "work_hire_worker_profiles_admin_all" on public.worker_profiles;
create policy "work_hire_worker_profiles_admin_all"
  on public.worker_profiles
  for all
  to authenticated
  using (public.work_hire_has_permission('verification.review'))
  with check (public.work_hire_has_permission('verification.review'));

drop policy if exists "work_hire_work_categories_admin_all" on public.work_categories;
create policy "work_hire_work_categories_admin_all"
  on public.work_categories
  for all
  to authenticated
  using (public.work_hire_has_permission('category.manage'))
  with check (public.work_hire_has_permission('category.manage'));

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
    if new.verification_status is distinct from old.verification_status
       or new.status_reason is distinct from old.status_reason
       or new.reviewed_at is distinct from old.reviewed_at
       or new.reviewed_by is distinct from old.reviewed_by then
      if not public.work_hire_has_permission('verification.review') then
        raise exception 'You do not have permission to review worker verification.'
          using errcode = '42501';
      end if;
    end if;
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

create or replace function public.work_hire_work_categories_guard()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- RLS enforces permission-gated writes for API callers; direct SQL editor
  -- runs (auth.uid() is null) are allowed so setup scripts can seed.
  if auth.uid() is not null
     and not public.work_hire_has_permission('category.manage') then
    raise exception 'You do not have permission to manage Work Hire categories.'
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

-- ----------------------------------------------------------------------------
-- 6. Booking support: list and permission-gated detail with safe timeline
-- ----------------------------------------------------------------------------

create or replace function public.work_hire_admin_list_bookings(
  p_status text default null,
  p_query text default null,
  p_from timestamptz default null,
  p_to timestamptz default null,
  p_limit integer default 50,
  p_offset integer default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_offset integer := least(greatest(coalesce(p_offset, 0), 0), 5000);
  v_status text := nullif(upper(btrim(coalesce(p_status, ''))), '');
  v_query text := nullif(btrim(coalesce(p_query, '')), '');
  v_like text;
  v_all jsonb;
  v_items jsonb;
begin
  v_uid := public._work_hire_require_permission(
    'booking.support',
    'You do not have permission to view support bookings.'
  );
  perform public._work_hire_rate_limit(
    'admin_list_bookings', v_uid, 120, 60
  );

  if v_status is not null and v_status not in (
    'PENDING', 'ACCEPTED', 'REJECTED', 'IN_PROGRESS', 'COMPLETED',
    'CANCELLED', 'PENDING_ADVANCE', 'AWAITING_WORKER', 'CONFIRMED',
    'WORK_DONE', 'BALANCE_DUE', 'EXPIRED', 'DISPUTED'
  ) then
    raise exception 'Choose a valid booking status.' using errcode = 'WH422';
  end if;
  if char_length(v_query) > 80 then
    raise exception 'Search text is too long.' using errcode = 'WH422';
  end if;
  if p_from is not null and p_to is not null and p_from > p_to then
    raise exception 'Choose a valid date range.' using errcode = 'WH422';
  end if;

  if v_query is not null then
    v_like := '%' || replace(
      replace(replace(v_query, '\', '\\'), '%', '\%'), '_', '\_'
    ) || '%';
  end if;

  select coalesce(
    jsonb_agg(to_jsonb(t) order by t.created_at desc, t.id desc),
    '[]'::jsonb
  )
  into v_all
  from (
    select
      b.id,
      b.status,
      b.engine_version,
      b.customer_name,
      b.worker_name,
      b.worker_primary_skill,
      b.work_date,
      b.number_of_days,
      coalesce(b.total_paise, b.estimated_total_paise) as total_paise,
      'INR'::text as currency,
      coalesce(q.service_title, b.worker_primary_skill) as service_title,
      b.version,
      b.created_at,
      b.updated_at,
      exists (
        select 1 from public.work_booking_disputes d
        where d.booking_id = b.id
          and d.status in ('OPEN', 'UNDER_REVIEW')
      ) as disputed,
      exists (
        select 1 from public.work_payment_reconciliation_cases c
        where c.booking_id = b.id and c.status = 'OPEN'
      ) as reconciliation_required,
      (
        b.status = 'BALANCE_DUE'
        or exists (
          select 1 from public.work_refund_obligations r
          where r.booking_id = b.id
            and r.status in (
              'REQUESTED', 'PROCESSING', 'RECONCILIATION_REQUIRED',
              'NEEDS_ASSISTANCE'
            )
        )
        or exists (
          select 1 from public.work_payment_obligations o
          where o.booking_id = b.id and o.status = 'REFUND_PENDING'
        )
      ) as refund_pending
    from public.work_bookings b
    left join public.work_booking_quotes q on q.booking_id = b.id
    where (v_status is null or b.status = v_status)
      and (p_from is null or b.created_at >= p_from)
      and (p_to is null or b.created_at <= p_to)
      and (
        v_like is null
        or b.id::text ilike v_like
        or b.customer_name ilike v_like
        or b.worker_name ilike v_like
        or b.work_location ilike v_like
        or coalesce(q.service_title, '') ilike v_like
      )
    order by b.created_at desc, b.id desc
    limit v_limit + 1 offset v_offset
  ) t;

  select coalesce(jsonb_agg(e order by ord), '[]'::jsonb)
  into v_items
  from jsonb_array_elements(v_all) with ordinality as x(e, ord)
  where ord <= v_limit;

  return jsonb_build_object(
    'items', v_items,
    'has_more', jsonb_array_length(v_all) > v_limit
  );
end;
$$;

create or replace function public.work_hire_admin_get_booking_detail(
  p_booking_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_has_support boolean := false;
  v_response jsonb;
  v_booking public.work_bookings%rowtype;
  v_private public.work_booking_private_details%rowtype;
  v_has_private boolean := false;
  v_quote public.work_booking_quotes%rowtype;
  v_is_customer boolean := false;
  v_is_worker boolean := false;
begin
  v_uid := public._work_hire_require_any_permission(
    array[
      'booking.support', 'refund.request', 'refund.approve',
      'payment.reconcile'
    ],
    'You do not have permission to view booking support details.'
  );
  v_has_support := public.work_hire_admin_has_permission(v_uid, 'booking.support');
  if p_booking_id is null then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;
  perform public._work_hire_rate_limit(
    'admin_get_booking', v_uid, 120, 60
  );

  select * into v_booking
  from public.work_bookings
  where id = p_booking_id;
  if not found then
    raise exception 'Booking not found.' using errcode = 'WH404';
  end if;

  if v_booking.engine_version = 'phase3' then
    select * into v_private
    from public.work_booking_private_details
    where booking_id = p_booking_id;
    v_has_private := found;
    select * into v_quote
    from public.work_booking_quotes
    where booking_id = p_booking_id;
  end if;

  v_is_customer := v_booking.customer_id = v_uid;
  v_is_worker := v_booking.worker_user_id = v_uid;

  v_response := jsonb_build_object(
    'booking', jsonb_build_object(
      'id', v_booking.id,
      'customer_id', v_booking.customer_id,
      'customer_name', v_booking.customer_name,
      'worker_profile_id', v_booking.worker_profile_id,
      'worker_user_id', v_booking.worker_user_id,
      'worker_name', v_booking.worker_name,
      'worker_primary_skill', v_booking.worker_primary_skill,
      'work_description', case when v_has_support then v_booking.work_description else '' end,
      'work_date', v_booking.work_date,
      'number_of_days', v_booking.number_of_days,
      'payment_method', v_booking.payment_method,
      'daily_salary_paise', v_booking.daily_salary_paise,
      'estimated_total_paise', v_booking.estimated_total_paise,
      'status', v_booking.status,
      'status_reason', case when v_has_support then v_booking.status_reason else null end,
      'created_at', v_booking.created_at,
      'updated_at', v_booking.updated_at,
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
      -- Exact location/contact/notes/scope are returned only to scoped
      -- support personnel (booking.support). Other admin permissions
      -- (refund.request, refund.approve, payment.reconcile) receive safe
      -- operational fields only.
      'work_location', case when v_has_support then v_booking.work_location else null end,
      'contact_number', case when v_has_support then v_booking.contact_number else null end,
      'additional_instructions', case when v_has_support then v_booking.additional_instructions else null end,
      'service_title', coalesce(v_quote.service_title, ''),
      'service_scope', case when v_has_support then coalesce(v_quote.service_scope, '') else '' end,
      'duration_minutes', v_quote.duration_minutes,
      'cancellation_terms', case when v_has_support then coalesce(v_quote.cancellation_terms, '') else '' end,
      'currency', 'INR',
      'exact_details_visible', v_has_support,
      'private_details', case when v_has_support and v_has_private then jsonb_build_object(
        'locality', v_private.locality,
        'service_address', v_private.service_address,
        'contact_number', v_private.contact_number,
        'task_notes', v_private.task_notes
      ) else null end,
      'flags', jsonb_build_object(
        'disputed', exists (
          select 1 from public.work_booking_disputes d
          where d.booking_id = p_booking_id
            and d.status in ('OPEN', 'UNDER_REVIEW')
        ),
        'reconciliation_required', exists (
          select 1 from public.work_payment_reconciliation_cases c
          where c.booking_id = p_booking_id and c.status = 'OPEN'
        ),
        'refund_pending', exists (
          select 1 from public.work_refund_obligations r
          where r.booking_id = p_booking_id
            and r.status in (
              'REQUESTED', 'PROCESSING', 'RECONCILIATION_REQUIRED',
              'NEEDS_ASSISTANCE'
            )
        ),
        'is_own_booking', (v_is_customer or v_is_worker)
      )
    ),
    'timeline', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', h.id,
        'from_status', h.from_status,
        'to_status', h.to_status,
        'actor_type', h.actor_type,
        'actor_id', h.actor_id,
        'reason_code', h.reason_code,
        'reason', case when v_has_support then h.reason else null end,
        'created_at', h.created_at
      ) order by h.created_at, h.id), '[]'::jsonb)
      from public.work_booking_status_history h
      where h.booking_id = p_booking_id
    ),
    'obligations', (
      select coalesce(jsonb_agg(to_jsonb(o) order by o.purpose), '[]'::jsonb)
      from public.work_payment_obligations o
      where o.booking_id = p_booking_id
    ),
    'attempts', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', a.id,
        'booking_id', a.booking_id,
        'purpose', a.purpose,
        'amount_paise', a.amount_paise,
        'currency', a.currency,
        'provider', a.provider,
        'provider_order_id', a.provider_order_id,
        'provider_payment_id', a.provider_payment_id,
        'provider_status', a.provider_status,
        'status', a.status,
        'failure_code', a.failure_code,
        'failure_reason', a.failure_reason,
        'reconciliation_reason', a.reconciliation_reason,
        'authorized_at', a.authorized_at,
        'captured_at', a.captured_at,
        'last_verified_at', a.last_verified_at,
        'created_at', a.created_at,
        'updated_at', a.updated_at
      ) order by a.created_at desc), '[]'::jsonb)
      from public.work_payment_attempts a
      where a.booking_id = p_booking_id
    ),
    'refunds', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', r.id,
        'booking_id', r.booking_id,
        'payment_attempt_id', r.payment_attempt_id,
        'amount_paise', r.amount_paise,
        'reason', r.reason,
        'status', r.status,
        'provider', r.provider,
        'provider_payment_id', r.provider_payment_id,
        'provider_refund_id', r.provider_refund_id,
        'provider_status', r.provider_status,
        'operation_key', r.operation_key,
        'failure_reason', r.failure_reason,
        'attempt_count', r.attempt_count,
        'requested_by', r.requested_by,
        'approved_by', r.approved_by,
        'approved_at', r.approved_at,
        'approval_note', r.approval_note,
        'created_at', r.created_at,
        'updated_at', r.updated_at,
        'processed_at', r.processed_at
      ) order by r.created_at desc), '[]'::jsonb)
      from public.work_refund_obligations r
      where r.booking_id = p_booking_id
    ),
    'disputes', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', d.id,
        'booking_id', d.booking_id,
        'opened_by', d.opened_by,
        'category', d.category,
        'details', case when v_has_support then d.details else null end,
        'status', d.status,
        'previous_status', d.previous_status,
        'resolution', case when v_has_support then d.resolution else null end,
        'assigned_to', d.assigned_to,
        'resolved_by', d.resolved_by,
        'resolved_at', d.resolved_at,
        'created_at', d.created_at,
        'updated_at', d.updated_at
      ) order by d.created_at desc), '[]'::jsonb)
      from public.work_booking_disputes d
      where d.booking_id = p_booking_id
    ),
    'notifications', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'id', n.id,
        'user_id', n.user_id,
        'template_key', n.template_key,
        'status', n.status,
        'attempts', n.attempts,
        'created_at', n.created_at,
        'processed_at', n.processed_at
      ) order by n.created_at desc), '[]'::jsonb)
      from public.work_booking_notifications n
      where n.booking_id = p_booking_id
    ),
    'permissions', public.work_hire_admin_context()
  );

  perform public._work_hire_admin_audit(
    v_uid,
    'booking.detail.view',
    'booking',
    p_booking_id::text,
    null,
    null,
    jsonb_build_object(
      'private_details_included', v_has_support and v_has_private,
      'support_scope', v_has_support
    )
  );

  return v_response;
end;
$$;

-- ----------------------------------------------------------------------------
-- 7. Payments, reconciliation cases and refunds
-- ----------------------------------------------------------------------------

create or replace function public.work_hire_admin_list_payments(
  p_status text default null,
  p_limit integer default 50,
  p_offset integer default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_offset integer := least(greatest(coalesce(p_offset, 0), 0), 5000);
  v_status text := nullif(upper(btrim(coalesce(p_status, ''))), '');
  v_all jsonb;
  v_items jsonb;
begin
  v_uid := public._work_hire_require_permission(
    'payment.reconcile',
    'You do not have permission to view payment operations.'
  );
  perform public._work_hire_rate_limit(
    'admin_list_payments', v_uid, 120, 60
  );
  if v_status is not null and v_status not in (
    'CREATED', 'ORDER_READY', 'PENDING', 'PENDING_VERIFICATION',
    'AUTHORIZED', 'CAPTURED', 'FAILED', 'CANCELLED',
    'RECONCILIATION_REQUIRED', 'LATE_UNRECONCILED'
  ) then
    raise exception 'Choose a valid payment status.' using errcode = 'WH422';
  end if;

  select coalesce(
    jsonb_agg(to_jsonb(t) order by t.created_at desc, t.id desc),
    '[]'::jsonb
  )
  into v_all
  from (
    select
      a.id,
      a.booking_id,
      a.purpose,
      a.amount_paise,
      a.currency,
      a.provider,
      a.provider_order_id,
      a.provider_payment_id,
      a.provider_status,
      a.status,
      a.failure_code,
      a.failure_reason,
      a.reconciliation_reason,
      a.authorized_at,
      a.captured_at,
      a.last_verified_at,
      a.created_at,
      a.updated_at,
      b.status as booking_status,
      b.customer_name,
      b.worker_name,
      exists (
        select 1 from public.work_payment_reconciliation_cases c
        where c.payment_attempt_id = a.id and c.status = 'OPEN'
      ) as has_open_case
    from public.work_payment_attempts a
    join public.work_bookings b on b.id = a.booking_id
    where (v_status is null or a.status = v_status)
    order by a.created_at desc, a.id desc
    limit v_limit + 1 offset v_offset
  ) t;

  select coalesce(jsonb_agg(e order by ord), '[]'::jsonb)
  into v_items
  from jsonb_array_elements(v_all) with ordinality as x(e, ord)
  where ord <= v_limit;

  return jsonb_build_object(
    'items', v_items,
    'has_more', jsonb_array_length(v_all) > v_limit,
    'payment_mode', 'test',
    'payouts_enabled', false
  );
end;
$$;

create or replace function public.work_hire_admin_list_reconciliation_cases(
  p_status text default 'OPEN',
  p_limit integer default 50
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_status text := upper(btrim(coalesce(p_status, 'OPEN')));
  v_all jsonb;
  v_items jsonb;
begin
  v_uid := public._work_hire_require_permission(
    'payment.reconcile',
    'You do not have permission to view payment reconciliation.'
  );
  perform public._work_hire_rate_limit(
    'admin_list_recon', v_uid, 120, 60
  );
  if v_status not in ('OPEN', 'RESOLVED', 'ALL') then
    raise exception 'Choose a valid case status.' using errcode = 'WH422';
  end if;

  select coalesce(
    jsonb_agg(to_jsonb(t) order by t.created_at desc, t.id desc),
    '[]'::jsonb
  )
  into v_all
  from (
    select
      c.id,
      c.booking_id,
      c.payment_attempt_id,
      c.refund_obligation_id,
      c.gateway_event_id,
      c.provider,
      c.kind,
      c.provider_payment_id,
      c.provider_refund_id,
      c.amount_paise,
      c.details,
      c.status,
      c.resolution_note,
      c.resolved_by,
      c.resolved_at,
      c.created_at,
      c.updated_at,
      b.status as booking_status,
      b.customer_name,
      b.worker_name
    from public.work_payment_reconciliation_cases c
    left join public.work_bookings b on b.id = c.booking_id
    where (v_status = 'ALL' or c.status = v_status)
    order by c.created_at desc, c.id desc
    limit v_limit + 1
  ) t;

  select coalesce(jsonb_agg(e order by ord), '[]'::jsonb)
  into v_items
  from jsonb_array_elements(v_all) with ordinality as x(e, ord)
  where ord <= v_limit;

  return jsonb_build_object(
    'items', v_items,
    'has_more', jsonb_array_length(v_all) > v_limit
  );
end;
$$;

create or replace function public.work_hire_admin_resolve_reconciliation_case(
  p_case_id uuid,
  p_note text,
  p_correlation_id text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_note text := nullif(left(btrim(coalesce(p_note, '')), 500), '');
  v_case public.work_payment_reconciliation_cases%rowtype;
begin
  v_uid := public._work_hire_require_permission(
    'payment.reconcile',
    'You do not have permission to resolve reconciliation cases.'
  );
  perform public._work_hire_rate_limit(
    'admin_resolve_recon', v_uid, 30, 600
  );
  if p_case_id is null then
    raise exception 'Reconciliation case not found.' using errcode = 'WH404';
  end if;
  if v_note is null or char_length(v_note) < 3 then
    raise exception 'Enter a note explaining how this case was checked (at least 3 characters).'
      using errcode = 'WH422';
  end if;

  select * into v_case
  from public.work_payment_reconciliation_cases
  where id = p_case_id
  for update;
  if not found then
    raise exception 'Reconciliation case not found.' using errcode = 'WH404';
  end if;
  if v_case.status = 'RESOLVED' then
    return to_jsonb(v_case);
  end if;

  update public.work_payment_reconciliation_cases
  set status = 'RESOLVED',
      resolution_note = v_note,
      resolved_by = v_uid,
      resolved_at = now(),
      updated_at = now()
  where id = p_case_id
  returning * into v_case;

  perform public._work_hire_admin_audit(
    v_uid,
    'payment.reconciliation.resolve',
    'reconciliation_case',
    p_case_id::text,
    v_note,
    p_correlation_id,
    jsonb_build_object(
      'booking_id', v_case.booking_id,
      'kind', v_case.kind,
      'provider', v_case.provider
    )
  );

  return to_jsonb(v_case);
end;
$$;

create or replace function public.work_hire_admin_list_refunds(
  p_status text default null,
  p_limit integer default 50,
  p_offset integer default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_offset integer := least(greatest(coalesce(p_offset, 0), 0), 5000);
  v_status text := nullif(upper(btrim(coalesce(p_status, ''))), '');
  v_can_approve boolean;
  v_all jsonb;
  v_items jsonb;
begin
  v_uid := public._work_hire_require_any_permission(
    array['refund.request', 'refund.approve', 'payment.reconcile'],
    'You do not have permission to view refunds.'
  );
  perform public._work_hire_rate_limit(
    'admin_list_refunds', v_uid, 120, 60
  );
  if v_status is not null and v_status not in (
    'REQUESTED', 'PROCESSING', 'PROCESSED', 'FAILED',
    'RECONCILIATION_REQUIRED', 'REFUNDED', 'NEEDS_ASSISTANCE'
  ) then
    raise exception 'Choose a valid refund status.' using errcode = 'WH422';
  end if;
  v_can_approve := public.work_hire_admin_has_permission(v_uid, 'refund.approve');

  select coalesce(
    jsonb_agg(to_jsonb(t) order by t.created_at desc, t.id desc),
    '[]'::jsonb
  )
  into v_all
  from (
    select
      r.id,
      r.booking_id,
      r.payment_attempt_id,
      r.amount_paise,
      r.reason,
      r.status,
      r.provider,
      r.provider_payment_id,
      r.provider_refund_id,
      r.provider_status,
      r.operation_key,
      r.failure_reason,
      r.attempt_count,
      r.requested_by,
      r.approved_by,
      r.approved_at,
      r.approval_note,
      r.created_at,
      r.updated_at,
      r.processed_at,
      b.status as booking_status,
      b.customer_name,
      b.worker_name,
      (
        r.provider = 'razorpay'
        and r.status = 'REQUESTED'
        and r.requested_by is not null
        and r.approved_by is null
      ) as needs_approval,
      (
        v_can_approve
        and r.provider = 'razorpay'
        and r.status = 'REQUESTED'
        and r.requested_by is not null
        and r.approved_by is null
        and r.requested_by <> v_uid
      ) as can_approve
    from public.work_refund_obligations r
    join public.work_bookings b on b.id = r.booking_id
    where (v_status is null or r.status = v_status)
    order by r.created_at desc, r.id desc
    limit v_limit + 1 offset v_offset
  ) t;

  select coalesce(jsonb_agg(e order by ord), '[]'::jsonb)
  into v_items
  from jsonb_array_elements(v_all) with ordinality as x(e, ord)
  where ord <= v_limit;

  return jsonb_build_object(
    'items', v_items,
    'has_more', jsonb_array_length(v_all) > v_limit
  );
end;
$$;

-- Replace Phase 4 request refund: adds refund.request permission, rate
-- limiting, requested_by and audit. Signature and idempotent response shape
-- are preserved for Edge `admin_refund` (service_role only).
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
  if not public.work_hire_admin_has_permission(p_actor_id, 'refund.request') then
    raise exception 'You do not have permission to request refunds.'
      using errcode = 'WH403';
  end if;
  perform public._work_hire_rate_limit(
    'admin_request_refund', p_actor_id, 10, 600
  );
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
    status, dedup_key, provider, provider_payment_id, operation_key,
    requested_by
  ) values (
    p_booking_id, v_attempt.id, v_amount, v_reason, v_booking.policy_version,
    'REQUESTED',
    'refund:' || p_booking_id::text || ':ADMIN:' ||
      replace(gen_random_uuid()::text, '-', ''),
    v_attempt.provider, v_attempt.provider_payment_id,
    'admin_refund:' || p_booking_id::text || ':' ||
      replace(gen_random_uuid()::text, '-', ''),
    p_actor_id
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
    'provider', v_attempt.provider,
    'requested_by', p_actor_id,
    'approval_required', v_attempt.provider = 'razorpay'
  );

  perform public._work_hire_admin_audit(
    p_actor_id,
    'refund.request',
    'refund_obligation',
    v_refund_id::text,
    v_reason,
    null,
    jsonb_build_object(
      'booking_id', p_booking_id,
      'payment_attempt_id', v_attempt.id,
      'amount_paise', v_amount,
      'provider', v_attempt.provider,
      'approval_required', v_attempt.provider = 'razorpay'
    )
  );

  update public.work_idempotency
  set response = v_response, status = 'COMPLETED'
  where actor_id = p_actor_id and operation = v_op
    and request_key = v_request_key;
  return v_response;
end;
$$;

create or replace function public.work_hire_admin_approve_refund(
  p_refund_id uuid,
  p_note text default null,
  p_correlation_id text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_note text := nullif(left(btrim(coalesce(p_note, '')), 500), '');
  v_ref public.work_refund_obligations%rowtype;
begin
  v_uid := public._work_hire_require_permission(
    'refund.approve',
    'You do not have permission to approve refunds.'
  );
  perform public._work_hire_rate_limit(
    'admin_approve_refund', v_uid, 20, 600
  );
  if p_refund_id is null then
    raise exception 'Refund not found.' using errcode = 'WH404';
  end if;

  select * into v_ref
  from public.work_refund_obligations
  where id = p_refund_id
  for update;
  if not found then
    raise exception 'Refund not found.' using errcode = 'WH404';
  end if;
  if v_ref.status <> 'REQUESTED' then
    raise exception 'Only a requested refund can be approved.'
      using errcode = 'WH409';
  end if;
  if v_ref.provider <> 'razorpay' then
    raise exception 'Only provider refunds need approval.'
      using errcode = 'WH422';
  end if;
  if v_ref.requested_by is null then
    raise exception 'This refund is automatic and does not need approval.'
      using errcode = 'WH409';
  end if;
  if v_ref.approved_by is not null then
    if v_ref.approved_by = v_uid then
      return jsonb_build_object(
        'id', v_ref.id,
        'booking_id', v_ref.booking_id,
        'status', v_ref.status,
        'requested_by', v_ref.requested_by,
        'approved_by', v_ref.approved_by,
        'approved_at', v_ref.approved_at,
        'approval_note', v_ref.approval_note
      );
    end if;
    raise exception 'This refund has already been approved by another administrator.'
      using errcode = 'WH409';
  end if;
  if v_ref.requested_by = v_uid then
    raise exception 'A different administrator must approve this refund.'
      using errcode = 'WH403';
  end if;

  update public.work_refund_obligations
  set approved_by = v_uid,
      approved_at = now(),
      approval_note = v_note,
      updated_at = now()
  where id = p_refund_id
  returning * into v_ref;

  perform public._work_hire_admin_audit(
    v_uid,
    'refund.approve',
    'refund_obligation',
    v_ref.id::text,
    v_note,
    p_correlation_id,
    jsonb_build_object(
      'booking_id', v_ref.booking_id,
      'amount_paise', v_ref.amount_paise,
      'requested_by', v_ref.requested_by,
      'provider', v_ref.provider
    )
  );

  return jsonb_build_object(
    'id', v_ref.id,
    'booking_id', v_ref.booking_id,
    'status', v_ref.status,
    'requested_by', v_ref.requested_by,
    'approved_by', v_ref.approved_by,
    'approved_at', v_ref.approved_at,
    'approval_note', v_ref.approval_note
  );
end;
$$;

-- Replace Phase 4 refund claim: admin-requested provider refunds are claimed
-- only after two-person approval; automatic obligation refunds (requested_by
-- IS NULL) keep their existing behavior.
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
      and (
        r.requested_by is null
        or (r.approved_by is not null and r.approved_by <> r.requested_by)
      )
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

-- ----------------------------------------------------------------------------
-- 8. Disputes: list, assign, resolve (permission-checked, audited)
-- ----------------------------------------------------------------------------

create or replace function public.work_hire_admin_list_disputes(
  p_status text default null,
  p_limit integer default 50,
  p_offset integer default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_offset integer := least(greatest(coalesce(p_offset, 0), 0), 5000);
  v_status text := nullif(upper(btrim(coalesce(p_status, ''))), '');
  v_all jsonb;
  v_items jsonb;
begin
  v_uid := public._work_hire_require_permission(
    'booking.support',
    'You do not have permission to view dispute cases.'
  );
  perform public._work_hire_rate_limit(
    'admin_list_disputes', v_uid, 120, 60
  );
  if v_status is not null and v_status not in (
    'OPEN', 'UNDER_REVIEW', 'RESOLVED'
  ) then
    raise exception 'Choose a valid dispute status.' using errcode = 'WH422';
  end if;

  select coalesce(
    jsonb_agg(to_jsonb(t) order by t.created_at desc, t.id desc),
    '[]'::jsonb
  )
  into v_all
  from (
    select
      d.id,
      d.booking_id,
      d.opened_by,
      d.category,
      d.details,
      d.status,
      d.previous_status,
      d.resolution,
      d.assigned_to,
      d.resolved_by,
      d.resolved_at,
      d.created_at,
      d.updated_at,
      b.status as booking_status,
      b.customer_name,
      b.worker_name,
      b.worker_primary_skill,
      coalesce(b.total_paise, b.estimated_total_paise) as total_paise,
      'INR'::text as currency,
      assignee.full_name as assigned_name
    from public.work_booking_disputes d
    join public.work_bookings b on b.id = d.booking_id
    left join public.profiles assignee on assignee.id = d.assigned_to
    where (v_status is null or d.status = v_status)
    order by d.created_at desc, d.id desc
    limit v_limit + 1 offset v_offset
  ) t;

  select coalesce(jsonb_agg(e order by ord), '[]'::jsonb)
  into v_items
  from jsonb_array_elements(v_all) with ordinality as x(e, ord)
  where ord <= v_limit;

  return jsonb_build_object(
    'items', v_items,
    'has_more', jsonb_array_length(v_all) > v_limit
  );
end;
$$;

create or replace function public.work_hire_admin_assign_dispute(
  p_dispute_id uuid,
  p_assignee_id uuid,
  p_correlation_id text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_dispute public.work_booking_disputes%rowtype;
  v_previous uuid;
  v_assignee_name text;
begin
  v_uid := public._work_hire_require_permission(
    'booking.support',
    'You do not have permission to assign dispute cases.'
  );
  perform public._work_hire_rate_limit(
    'admin_assign_dispute', v_uid, 60, 600
  );
  if p_dispute_id is null then
    raise exception 'Dispute not found.' using errcode = 'WH404';
  end if;

  select * into v_dispute
  from public.work_booking_disputes
  where id = p_dispute_id
  for update;
  if not found then
    raise exception 'Dispute not found.' using errcode = 'WH404';
  end if;
  if v_dispute.status = 'RESOLVED' then
    raise exception 'This dispute has already been resolved.'
      using errcode = 'WH409';
  end if;

  if p_assignee_id is not null then
    if not public.work_hire_admin_has_permission(p_assignee_id, 'booking.support') then
      raise exception 'Choose an administrator with dispute support permission.'
        using errcode = 'WH422';
    end if;
    select full_name into v_assignee_name
    from public.profiles
    where id = p_assignee_id;
  end if;

  v_previous := v_dispute.assigned_to;
  update public.work_booking_disputes
  set assigned_to = p_assignee_id,
      status = case
        when p_assignee_id is not null and status = 'OPEN' then 'UNDER_REVIEW'
        else status
      end,
      updated_at = now()
  where id = p_dispute_id
  returning * into v_dispute;

  perform public._work_hire_admin_audit(
    v_uid,
    'dispute.assign',
    'booking_dispute',
    p_dispute_id::text,
    null,
    p_correlation_id,
    jsonb_build_object(
      'booking_id', v_dispute.booking_id,
      'previous_assignee', v_previous,
      'assigned_to', p_assignee_id
    )
  );

  return to_jsonb(v_dispute) || jsonb_build_object(
    'assigned_name', v_assignee_name
  );
end;
$$;

-- Replace Phase 3 resolve dispute: same signature/behavior plus
-- booking.support permission, rate limiting, assignment stamping and audit.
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
  v_uid uuid;
  v_outcome text := upper(btrim(coalesce(p_outcome, '')));
  v_resolution text := nullif(left(btrim(coalesce(p_resolution, '')), 1000), '');
  v_booking_id uuid;
  v_worker_id uuid;
  v_dispute public.work_booking_disputes%rowtype;
  v_booking public.work_bookings%rowtype;
  v_balance public.work_payment_obligations%rowtype;
  v_response jsonb;
begin
  v_uid := public._work_hire_require_permission(
    'booking.support',
    'Only an administrator can resolve disputes.'
  );
  perform public._work_hire_rate_limit(
    'admin_resolve_dispute', v_uid, 30, 600
  );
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
      assigned_to = coalesce(assigned_to, v_uid),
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

  perform public._work_hire_admin_audit(
    v_uid,
    'dispute.resolve',
    'booking_dispute',
    p_dispute_id::text,
    v_resolution,
    null,
    jsonb_build_object(
      'booking_id', v_booking_id,
      'outcome', v_outcome,
      'provider_financial_action',
      case when v_outcome = 'CANCEL' then 'refund_obligation_recorded' else 'none' end
    )
  );

  v_response := public._work_hire_booking_json(v_booking_id);
  return v_response;
end;
$$;

-- ----------------------------------------------------------------------------
-- 9. Payout readiness (visibility/planning only; payouts disabled; no
--    identity/bank document collection - D8 deferred)
-- ----------------------------------------------------------------------------

create or replace function public.work_hire_admin_list_payout_readiness(
  p_limit integer default 50,
  p_offset integer default 0
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_offset integer := least(greatest(coalesce(p_offset, 0), 0), 5000);
  v_settings public.work_hire_payment_settings%rowtype;
  v_all jsonb;
  v_items jsonb;
begin
  v_uid := public._work_hire_require_permission(
    'payment.reconcile',
    'You do not have permission to view payout readiness.'
  );
  perform public._work_hire_rate_limit(
    'admin_payout_readiness', v_uid, 120, 60
  );

  select * into v_settings
  from public.work_hire_payment_settings
  where singleton = true;
  if not found then
    v_settings.payment_mode := 'test';
    v_settings.live_payments_enabled := false;
    v_settings.payouts_enabled := false;
    v_settings.provider := 'razorpay';
  end if;

  select coalesce(
    jsonb_agg(to_jsonb(t) order by t.completed_at desc nulls last, t.booking_id desc),
    '[]'::jsonb
  )
  into v_all
  from (
    select
      b.id as booking_id,
      b.status as booking_status,
      b.worker_profile_id,
      b.worker_name,
      b.worker_primary_skill,
      b.customer_name,
      b.completed_at,
      b.version,
      coalesce(captured.captured_paise, 0)::bigint as captured_paise,
      coalesce(refunded.refunded_paise, 0)::bigint as refunded_paise,
      coalesce(b.commission_paise, 0)::bigint as commission_paise,
      greatest(
        coalesce(captured.captured_paise, 0)
        - coalesce(refunded.refunded_paise, 0)
        - coalesce(b.commission_paise, 0),
        0
      )::bigint as estimated_worker_share_paise,
      null::text as onboarding_ref,
      'DEFERRED_NO_DOCUMENT_COLLECTION'::text as onboarding_status,
      'NOT_ELIGIBLE'::text as transfer_status,
      'estimate_only'::text as note
    from public.work_bookings b
    left join lateral (
      select sum(o.captured_paise) as captured_paise
      from public.work_payment_obligations o
      where o.booking_id = b.id
    ) captured on true
    left join lateral (
      select sum(o.net_refunded_paise) as refunded_paise
      from public.work_payment_obligations o
      where o.booking_id = b.id
    ) refunded on true
    where b.status = 'COMPLETED'
      and b.engine_version = 'phase3'
    order by b.completed_at desc nulls last, b.id desc
    limit v_limit + 1 offset v_offset
  ) t;

  select coalesce(jsonb_agg(e order by ord), '[]'::jsonb)
  into v_items
  from jsonb_array_elements(v_all) with ordinality as x(e, ord)
  where ord <= v_limit;

  return jsonb_build_object(
    'settings', jsonb_build_object(
      'provider', v_settings.provider,
      'payment_mode', v_settings.payment_mode,
      'live_payments_enabled', false,
      'payouts_enabled', false
    ),
    'privacy_notice', jsonb_build_object(
      'identity_documents_collected', false,
      'bank_documents_collected', false,
      'onboarding_status', 'DEFERRED_NO_DOCUMENT_COLLECTION'
    ),
    'items', v_items,
    'has_more', jsonb_array_length(v_all) > v_limit
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 10. Audit log read (audit.read permission)
-- ----------------------------------------------------------------------------

create or replace function public.work_hire_admin_list_audit_log(
  p_limit integer default 50,
  p_before_id bigint default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid;
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_all jsonb;
  v_items jsonb;
begin
  v_uid := public._work_hire_require_permission(
    'audit.read',
    'You do not have permission to view the admin audit log.'
  );
  perform public._work_hire_rate_limit(
    'admin_list_audit', v_uid, 120, 60
  );

  select coalesce(
    jsonb_agg(to_jsonb(t) order by t.created_at desc, t.id desc),
    '[]'::jsonb
  )
  into v_all
  from (
    select
      a.id,
      a.actor_id,
      actor.full_name as actor_name,
      a.action,
      a.target_type,
      a.target_id,
      a.reason,
      a.correlation_id,
      a.metadata,
      a.created_at
    from public.work_admin_audit_log a
    left join public.profiles actor on actor.id = a.actor_id
    where (p_before_id is null or a.id < p_before_id)
    order by a.created_at desc, a.id desc
    limit v_limit + 1
  ) t;

  select coalesce(jsonb_agg(e order by ord), '[]'::jsonb)
  into v_items
  from jsonb_array_elements(v_all) with ordinality as x(e, ord)
  where ord <= v_limit;

  return jsonb_build_object(
    'items', v_items,
    'has_more', jsonb_array_length(v_all) > v_limit,
    'next_before_id', case
      when jsonb_array_length(v_all) > v_limit
        then (v_items->(v_limit - 1)->>'id')::bigint
      else null
    end
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 11. Notifications: own inbox RLS, Work Hire outbox delivery consumer,
--     dedupe/retry and admin/support exception notifications
-- ----------------------------------------------------------------------------

-- Fix the old admin-only own-inbox policies: every signed-in user can read and
-- update only their own notifications. Insert remains unavailable to clients.
drop policy if exists "notifications_select_own" on public.notifications;
create policy "notifications_select_own" on public.notifications
  for select
  to authenticated
  using (auth.uid() = user_id);

drop policy if exists "notifications_update_own" on public.notifications;
create policy "notifications_update_own" on public.notifications
  for update
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "notifications_delete_own" on public.notifications;
create policy "notifications_delete_own" on public.notifications
  for delete
  to authenticated
  using (auth.uid() = user_id);

-- Work Hire notification dedupe key lives only on Work Hire payloads (the
-- existing order notification unique index keys on payload->>'order_id').
create unique index if not exists notifications_work_hire_dedup
  on public.notifications (user_id, (payload->>'work_hire_dedup_key'))
  where (payload ? 'work_hire_dedup_key');

create or replace function public._work_hire_notification_content(
  p_template_key text
)
returns table (title text, body text, notification_type text)
language sql
immutable
as $$
  select
    case p_template_key
      when 'booking_created' then 'Booking requested'
      when 'new_booking_request' then 'New booking request'
      when 'advance_received' then 'Advance payment received'
      when 'booking_cancelled' then 'Booking cancelled'
      when 'booking_cancelled_worker' then 'Booking cancelled'
      when 'booking_confirmed' then 'Booking confirmed'
      when 'work_started' then 'Work started'
      when 'work_done_confirmation_needed' then 'Work marked done'
      when 'balance_due' then 'Balance payment due'
      when 'work_confirmed' then 'Work confirmed'
      when 'booking_completed' then 'Booking completed'
      when 'booking_completed_worker' then 'Booking completed'
      when 'dispute_opened' then 'Dispute opened'
      when 'dispute_resolved' then 'Dispute updated'
      when 'dispute_resolved_worker' then 'Dispute updated'
      when 'late_capture_refund_requested' then 'Refund update'
      when 'admin_dispute_review' then 'Dispute needs review'
      when 'admin_reconciliation_review' then 'Payment reconciliation needs review'
      else 'Work Hire update'
    end::text as title,
    case p_template_key
      when 'booking_created' then 'Your booking request was created. Open the app for details.'
      when 'new_booking_request' then 'You have a new booking request. Open the app to review it.'
      when 'advance_received' then 'Your advance payment was received. Open the app for booking details.'
      when 'booking_cancelled' then 'A booking was cancelled. Open the app for details.'
      when 'booking_cancelled_worker' then 'A booking was cancelled. Open the app for details.'
      when 'booking_confirmed' then 'Your booking was confirmed. Open the app for details.'
      when 'work_started' then 'Work has started. Open the app for details.'
      when 'work_done_confirmation_needed' then 'Work was marked done. Open the app to review the next step.'
      when 'balance_due' then 'The remaining balance is due. Open the app for details.'
      when 'work_confirmed' then 'The customer confirmed the work. Open the app for details.'
      when 'booking_completed' then 'The booking was completed. Open the app for details.'
      when 'booking_completed_worker' then 'The booking was completed. Open the app for details.'
      when 'dispute_opened' then 'A dispute was opened. Open the app for status updates.'
      when 'dispute_resolved' then 'A dispute was resolved. Open the app for details.'
      when 'dispute_resolved_worker' then 'A dispute was resolved. Open the app for details.'
      when 'late_capture_refund_requested' then 'A refund was requested. Open the app for status updates.'
      when 'admin_dispute_review' then 'A dispute needs support review. Open the support queue.'
      when 'admin_reconciliation_review' then 'A payment reconciliation case needs review. Open the dashboard.'
      else 'There is an update to a Work Hire booking. Open the app for details.'
    end::text as body,
    case
      when p_template_key in ('admin_dispute_review', 'admin_reconciliation_review')
        then 'work_hire_support'
      when p_template_key in (
        'advance_received', 'balance_due', 'late_capture_refund_requested'
      ) then 'work_hire_payment'
      when p_template_key in (
        'dispute_opened', 'dispute_resolved', 'dispute_resolved_worker'
      ) then 'work_hire_dispute'
      else 'work_hire_booking'
    end::text as notification_type;
$$;

create or replace function public._work_hire_deliver_outbox_row(
  p_notification_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.work_booking_notifications%rowtype;
  v_attempt integer;
  v_content record;
  v_safe jsonb;
begin
  select * into v_row
  from public.work_booking_notifications
  where id = p_notification_id
  for update;
  if not found or v_row.status = 'SENT' then
    return false;
  end if;

  v_attempt := coalesce(v_row.attempts, 0) + 1;

  select * into v_content
  from public._work_hire_notification_content(v_row.template_key);

  -- Whitelisted safe payload only: ids/statuses/template/dedupe. Never
  -- address, contact, task notes, identity samples, bank data or secrets.
  v_safe := jsonb_build_object(
    'work_hire_dedup_key', v_row.dedup_key,
    'template_key', v_row.template_key,
    'work_hire_booking_id', v_row.booking_id
  );
  if v_row.booking_id is not null then
    v_safe := v_safe || jsonb_build_object(
      'booking_reference', v_row.booking_id
    );
  end if;
  if v_row.safe_payload ? 'status' and jsonb_typeof(v_row.safe_payload->'status') = 'string' then
    v_safe := v_safe || jsonb_build_object(
      'status', left(v_row.safe_payload->>'status', 40)
    );
  end if;
  if v_row.safe_payload ? 'reason_code' and jsonb_typeof(v_row.safe_payload->'reason_code') = 'string' then
    v_safe := v_safe || jsonb_build_object(
      'reason_code', left(v_row.safe_payload->>'reason_code', 60)
    );
  end if;
  if v_row.safe_payload ? 'outcome' and jsonb_typeof(v_row.safe_payload->'outcome') = 'string' then
    v_safe := v_safe || jsonb_build_object(
      'outcome', left(v_row.safe_payload->>'outcome', 20)
    );
  end if;
  if v_row.safe_payload ? 'dispute_id' and jsonb_typeof(v_row.safe_payload->'dispute_id') = 'string' then
    v_safe := v_safe || jsonb_build_object(
      'dispute_id', v_row.safe_payload->'dispute_id'
    );
  end if;
  if v_row.safe_payload ? 'refund_status' and jsonb_typeof(v_row.safe_payload->'refund_status') = 'string' then
    v_safe := v_safe || jsonb_build_object(
      'refund_status', left(v_row.safe_payload->>'refund_status', 40)
    );
  end if;

  insert into public.notifications (user_id, title, body, type, payload)
  values (
    v_row.user_id,
    v_content.title,
    v_content.body,
    v_content.notification_type,
    v_safe
  )
  on conflict do nothing;

  update public.work_booking_notifications
  set status = 'SENT',
      attempts = v_attempt,
      processed_at = now()
  where id = v_row.id;
  return true;
exception when others then
  update public.work_booking_notifications
  set attempts = v_attempt,
      status = case when v_attempt >= 5 then 'FAILED' else 'PENDING' end,
      processed_at = case when v_attempt >= 5 then now() else null end
  where id = p_notification_id;
  return false;
end;
$$;

-- In-app delivery happens right after the outbox row is inserted (same
-- transaction). The consumer below retries PENDING/FAILED rows when
-- scheduled or invoked, so no FCM is needed for the in-app inbox.
create or replace function public.work_hire_notification_outbox_after_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._work_hire_deliver_outbox_row(new.id);
  return null;
exception when others then
  return null;
end;
$$;

drop trigger if exists trg_work_hire_notification_outbox_deliver
  on public.work_booking_notifications;
create trigger trg_work_hire_notification_outbox_deliver
  after insert on public.work_booking_notifications
  for each row
  execute function public.work_hire_notification_outbox_after_insert();

create or replace function public.work_hire_deliver_notifications(
  p_limit integer default 50
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_row record;
  v_sent integer := 0;
  v_failed integer := 0;
begin
  for v_row in
    select id
    from public.work_booking_notifications
    where status in ('PENDING', 'FAILED')
      and attempts < 5
    order by created_at
    limit v_limit
    for update skip locked
  loop
    if public._work_hire_deliver_outbox_row(v_row.id) then
      v_sent := v_sent + 1;
    else
      v_failed := v_failed + 1;
    end if;
  end loop;
  return jsonb_build_object(
    'processed', v_sent + v_failed,
    'sent', v_sent,
    'failed', v_failed
  );
end;
$$;

create or replace function public._work_hire_notify_permission_admins(
  p_permission text,
  p_booking_id uuid,
  p_template_key text,
  p_dedup_prefix text,
  p_safe_payload jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin uuid;
begin
  for v_admin in
    select p.id
    from public.profiles p
    join public.work_admin_permissions ap on ap.user_id = p.id
    where p.role = 'admin'
      and ap.permission = p_permission
  loop
    perform public._work_hire_notify(
      v_admin,
      p_booking_id,
      p_template_key,
      p_dedup_prefix || ':' || v_admin::text,
      coalesce(p_safe_payload, '{}'::jsonb)
    );
  end loop;
end;
$$;

-- Dispute opened -> scoped support admins are notified in-app.
create or replace function public.work_hire_dispute_admin_notify()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._work_hire_notify_permission_admins(
    'booking.support',
    new.booking_id,
    'admin_dispute_review',
    'admin_notify:dispute:' || new.id::text,
    jsonb_build_object(
      'booking_reference', new.booking_id,
      'dispute_id', new.id,
      'status', new.status
    )
  );
  return null;
end;
$$;

drop trigger if exists trg_work_hire_dispute_admin_notify
  on public.work_booking_disputes;
create trigger trg_work_hire_dispute_admin_notify
  after insert on public.work_booking_disputes
  for each row
  execute function public.work_hire_dispute_admin_notify();

-- Reconciliation exception -> scoped payment admins are notified in-app.
create or replace function public.work_hire_reconciliation_admin_notify()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._work_hire_notify_permission_admins(
    'payment.reconcile',
    new.booking_id,
    'admin_reconciliation_review',
    'admin_notify:reconciliation:' || new.id::text,
    jsonb_build_object(
      'booking_reference', new.booking_id,
      'case_id', new.id,
      'kind', new.kind
    )
  );
  return null;
end;
$$;

drop trigger if exists trg_work_hire_reconciliation_admin_notify
  on public.work_payment_reconciliation_cases;
create trigger trg_work_hire_reconciliation_admin_notify
  after insert on public.work_payment_reconciliation_cases
  for each row
  execute function public.work_hire_reconciliation_admin_notify();

-- ----------------------------------------------------------------------------
-- 12. Privileges: new tables/helpers are backend-only; admin RPCs are
--     authenticated-only (permission checked inside); service-role RPCs keep
--     service_role only.
-- ----------------------------------------------------------------------------

revoke all on table public.work_admin_permissions
  from public, anon, authenticated;
revoke all on table public.work_rate_limit_events
  from public, anon, authenticated;
revoke all on table public.work_admin_audit_log
  from public, anon, authenticated;

grant select, insert, update, delete on table public.work_admin_permissions
  to service_role;
grant select, insert, update, delete on table public.work_rate_limit_events
  to service_role;
grant select, insert on table public.work_admin_audit_log
  to service_role;

revoke all on function public.work_hire_admin_has_permission(uuid, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_has_permission(text)
  from public, anon;
grant execute on function public.work_hire_has_permission(text)
  to authenticated, service_role;
revoke all on function public._work_hire_has_any_permission(uuid, text[])
  from public, anon, authenticated;
revoke all on function public._work_hire_require_permission(text, text)
  from public, anon, authenticated;
revoke all on function public._work_hire_require_any_permission(text[], text)
  from public, anon, authenticated;
revoke all on function public._work_hire_rate_limit(text, uuid, integer, integer)
  from public, anon, authenticated;
revoke all on function public._work_hire_admin_audit(uuid, text, text, text, text, text, jsonb)
  from public, anon, authenticated;
revoke all on function public._work_hire_notification_content(text)
  from public, anon, authenticated;
revoke all on function public._work_hire_deliver_outbox_row(uuid)
  from public, anon, authenticated;
revoke all on function public.work_hire_notification_outbox_after_insert()
  from public, anon, authenticated;
revoke all on function public._work_hire_notify_permission_admins(text, uuid, text, text, jsonb)
  from public, anon, authenticated;
revoke all on function public.work_hire_dispute_admin_notify()
  from public, anon, authenticated;
revoke all on function public.work_hire_reconciliation_admin_notify()
  from public, anon, authenticated;

grant execute on function public.work_hire_admin_has_permission(uuid, text)
  to service_role;

-- Service-role-only administration/delivery RPCs: explicitly revoke default
-- PUBLIC/API-role execute before granting service_role.
revoke all on function public.work_hire_admin_set_permission(uuid, uuid, text, boolean, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_deliver_notifications(integer)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_request_refund(uuid, uuid, bigint, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_claim_refunds_for_processing(integer)
  from public, anon, authenticated;
revoke all on function public.work_hire_list_refunds_for_reconciliation(integer)
  from public, anon, authenticated;
revoke all on function public.work_hire_record_gateway_refund_result(uuid, text, text, text, text)
  from public, anon, authenticated;

grant execute on function public.work_hire_admin_set_permission(uuid, uuid, text, boolean, text)
  to service_role;
grant execute on function public.work_hire_deliver_notifications(integer)
  to service_role;
grant execute on function public.work_hire_admin_request_refund(uuid, uuid, bigint, text, text)
  to service_role;
grant execute on function public.work_hire_claim_refunds_for_processing(integer)
  to service_role;
grant execute on function public.work_hire_list_refunds_for_reconciliation(integer)
  to service_role;
grant execute on function public.work_hire_record_gateway_refund_result(uuid, text, text, text, text)
  to service_role;

-- Permission-checked admin RPCs called from the Flutter admin screens.
revoke all on function public.work_hire_admin_context()
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_set_worker_status(uuid, text, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_upsert_work_category(uuid, text, text, text, integer, boolean, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_list_bookings(text, text, timestamptz, timestamptz, integer, integer)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_get_booking_detail(uuid)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_list_payments(text, integer, integer)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_list_reconciliation_cases(text, integer)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_resolve_reconciliation_case(uuid, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_list_refunds(text, integer, integer)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_approve_refund(uuid, text, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_list_disputes(text, integer, integer)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_assign_dispute(uuid, uuid, text)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_list_payout_readiness(integer, integer)
  from public, anon, authenticated;
revoke all on function public.work_hire_admin_list_audit_log(integer, bigint)
  from public, anon, authenticated;

grant execute on function public.work_hire_admin_context()
  to authenticated;
grant execute on function public.work_hire_admin_set_worker_status(uuid, text, text, text)
  to authenticated;
grant execute on function public.work_hire_admin_upsert_work_category(uuid, text, text, text, integer, boolean, text)
  to authenticated;
grant execute on function public.work_hire_admin_list_bookings(text, text, timestamptz, timestamptz, integer, integer)
  to authenticated;
grant execute on function public.work_hire_admin_get_booking_detail(uuid)
  to authenticated;
grant execute on function public.work_hire_admin_list_payments(text, integer, integer)
  to authenticated;
grant execute on function public.work_hire_admin_list_reconciliation_cases(text, integer)
  to authenticated;
grant execute on function public.work_hire_admin_resolve_reconciliation_case(uuid, text, text)
  to authenticated;
grant execute on function public.work_hire_admin_list_refunds(text, integer, integer)
  to authenticated;
grant execute on function public.work_hire_admin_approve_refund(uuid, text, text)
  to authenticated;
grant execute on function public.work_hire_admin_list_disputes(text, integer, integer)
  to authenticated;
grant execute on function public.work_hire_admin_assign_dispute(uuid, uuid, text)
  to authenticated;
grant execute on function public.work_hire_admin_list_payout_readiness(integer, integer)
  to authenticated;
grant execute on function public.work_hire_admin_list_audit_log(integer, bigint)
  to authenticated;

-- Ensure existing Phase 3 resolve dispute grant stays authenticated only.
revoke all on function public.work_hire_resolve_dispute(uuid, text, text)
  from public, anon;
grant execute on function public.work_hire_resolve_dispute(uuid, text, text)
  to authenticated;

-- ----------------------------------------------------------------------------
-- 13. Optional pg_cron schedule for outbox retry/reconciliation (when the
--     extension is already enabled on the project). Inline delivery already
--     covers the normal in-app path; cron retries stuck rows.
-- ----------------------------------------------------------------------------

do $$
declare
  v_exists boolean := false;
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    begin
      execute 'select exists (select 1 from cron.job where jobname = ''work-hire-deliver-notifications'')'
        into v_exists;
      if not v_exists then
        execute 'select cron.schedule(''work-hire-deliver-notifications'', ''* * * * *'', ''select public.work_hire_deliver_notifications(100)'')';
      end if;
    exception when others then
      null;
    end;
  end if;
end;
$$;

commit;

-- ============================================================================
-- READ-ONLY POST-CHECK (optional; run manually after applying)
-- ============================================================================
-- select table_name from information_schema.tables
--  where table_schema = 'public'
--    and table_name in (
--      'work_admin_permissions', 'work_admin_audit_log',
--      'work_rate_limit_events');
-- select user_id, permission from public.work_admin_permissions
--  order by user_id, permission;
-- select proname, proacl from pg_proc
--  where pronamespace = 'public'::regnamespace
--    and proname like 'work_hire_admin_%'
--  order by proname;
-- select tablename, policyname, cmd, qual, with_check
--  from pg_policies
--  where schemaname = 'public' and tablename = 'notifications';
-- select jobid, jobname, schedule, command from cron.job
--  where jobname = 'work-hire-deliver-notifications';
-- ============================================================================

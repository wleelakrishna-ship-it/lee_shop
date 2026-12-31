-- ============================================================================
-- Work Hire Phase 3 hotfix: split _work_hire_booking_json return object
-- ============================================================================
-- Apply this once in the Supabase SQL Editor after work_hire_phase3_setup.sql
-- (and after Phase 4/5 if they were applied). It is safe and idempotent: it
-- only replaces the body of public._work_hire_booking_json(uuid).
--
-- Why: the original Phase 3 function returned one jsonb_build_object(...) with
-- 51 key/value pairs (102 arguments). PostgreSQL rejects function calls with
-- more than 100 arguments at runtime, so every call to work_hire_get_booking,
-- work_hire_create_booking, work_hire_booking_action and related RPCs failed
-- with SQLSTATE 54023 and the app showed "Something went wrong."
--
-- No tables, rows, policies, grants or other functions are changed. The return
-- value keeps the same keys and values, built from three smaller objects joined
-- with ||.
-- ============================================================================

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

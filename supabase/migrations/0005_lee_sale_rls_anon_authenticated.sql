-- ============================================================================
-- Lee_sale_monitor: relax RLS to also accept Firebase JWTs WITHOUT the
-- `role: authenticated` custom claim.
--
-- Supabase third-party auth maps a Firebase token to `authenticated` only when
-- the token carries { "role": "authenticated" }. Without that claim the request
-- runs as `anon`. To keep the app working out of the box (no custom-claim
-- script required) we widen every policy to apply to BOTH anon and authenticated,
-- while the `using`/`with check` clauses still compare auth.jwt()->>'sub' (the
-- Firebase UID) against owner_uid. An anon-key-only request has a null sub and
-- therefore matches no rows, so data stays private.
-- ============================================================================

do $$
declare
  t text;
begin
  for t in
    select unnest(array[
      'lee_sale_category_rates',
      'lee_sale_sales',
      'lee_sale_payments',
      'lee_sale_investors',
      'lee_sale_expenses',
      'lee_sale_profit_shares',
      'lee_sale_backups'
    ])
  loop
    execute format('drop policy if exists %I_owner on public.%I', t, t);
    execute format(
      'create policy %I_owner on public.%I for all to anon, authenticated '
      'using ((select auth.jwt()->>''sub'') = owner_uid) '
      'with check ((select auth.jwt()->>''sub'') = owner_uid)',
      t, t
    );
  end loop;
end $$;

-- ============================================================================
-- Lee_sale_monitor: grant table-level access to the anon role.
--
-- Migration 0004 revoked all privileges from anon and granted only to
-- authenticated. Migration 0005 widened the RLS policies to apply to both
-- anon and authenticated (so Firebase JWTs without the role claim still work),
-- but the table-level GRANT was never added for anon. Without it, any request
-- running as anon gets "permission denied for table" (42501) before RLS
-- even runs.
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
    execute format('grant select, insert, update, delete on public.%I to anon', t);
  end loop;
end $$;

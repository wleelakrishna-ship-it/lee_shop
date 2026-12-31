-- ============================================================================
-- Lee_shop Phase 1 — read-only verification (run in Supabase SQL Editor)
-- Paste AFTER supabase/manual/phase1_setup.sql has succeeded.
-- Expected results are noted above each query.
-- ============================================================================

-- 1. Tables should exist: 5 lee_shop_* tables + 14 shop tables = 19 rows
--    (shop tables: profiles, addresses, categories, products, product_images,
--     product_variants, inventory, carts, cart_items, orders, order_items,
--     payment_records, store_settings, notifications)
select table_name
from information_schema.tables
where table_schema = 'public'
  and (table_name like 'lee_shop_%' or table_name in
       ('profiles','addresses','categories','products','product_images',
        'product_variants','inventory','carts','cart_items','orders',
        'order_items','payment_records','store_settings','notifications'))
order by table_name;

-- 2. Seeded data:
--    a) 10 active service categories
select slug, display_name, sort_order, is_active
from public.lee_shop_service_categories
order by sort_order;

--    b) 4 store settings
select key, value
from public.store_settings
order by key;

-- 3. RLS flags: every lee_shop_* table must show rowsecurity = true
select relname, relrowsecurity
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and relname like 'lee_shop_%'
  and relkind = 'r'
order by relname;

-- 4. Policies on marketplace tables (SELECT-owner/admin on workers/skills/etc.;
--    categories active-select + admin all; no INSERT/UPDATE/DELETE policies for
--    authenticated on workers/skills/history)
select tablename, policyname, cmd
from pg_policies
where schemaname = 'public'
  and tablename like 'lee_shop_%'
order by tablename, policyname;

-- 5. RPCs: security_definer = true; authenticated_can_execute = true;
--    anon_can_execute = false
select p.proname,
       p.prosecdef as security_definer,
       has_function_privilege('authenticated', p.oid, 'execute') as authenticated_can_execute,
       has_function_privilege('anon', p.oid, 'execute') as anon_can_execute
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in ('lee_shop_worker_save_draft',
                    'lee_shop_worker_submit_application',
                    'lee_shop_admin_set_worker_status',
                    'lee_shop_owns_worker')
order by p.proname;

-- 6. Storage: one public worker-photos bucket + 4 storage policies
select id, public, file_size_limit, allowed_mime_types
from storage.buckets
where id = 'worker-photos';

select policyname, cmd
from pg_policies
where schemaname = 'storage'
  and tablename = 'objects'
  and policyname like 'worker_photos_%'
order by policyname;

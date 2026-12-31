-- ============================================================================
-- Lee_shop - Phase 1 manual setup (Supabase SQL Editor)
-- Generated 2026-12-18 for owner execution. DO NOT run via `supabase db push`.
--
-- Contents (in order):
--   1. 0001_initial_schema.sql          (shop tables, RLS, triggers, bucket, seed)
--   2. 0002_profile_insert_policy.sql   (profiles self-insert fallback)
--   3. 0003_notifications.sql           (admin notifications + realtime)
--   4. 0007_lee_shop_worker_hiring_foundation.sql (Phase 1 marketplace)
--
-- All statements are idempotent (IF NOT EXISTS / DROP POLICY IF EXISTS /
-- CREATE OR REPLACE / ON CONFLICT DO NOTHING), so it is safe to paste the
-- whole file into Supabase Dashboard -> SQL Editor and run it once.
-- Migrations 0004-0006 (lee_sale_* tables for the separate Lee_sale_monitor
-- Firebase app) are intentionally NOT included here.
--
-- After running, execute the checks in the "VERIFY" section at the bottom.
-- ============================================================================


-- ############################################################################
-- BEGIN: 0001_initial_schema.sql
-- ############################################################################

-- ============================================================================
-- Lee_shop Phase 3A: Initial database schema
-- Migration: 0001_initial_schema
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. profiles
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  full_name TEXT NOT NULL,
  phone TEXT,
  role TEXT NOT NULL DEFAULT 'customer' CHECK (role IN ('customer', 'admin')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- Helper function: is_admin()
-- Securely checks whether the current authenticated user has admin role.
-- Defined after profiles table exists.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id = auth.uid() AND role = 'admin'
  );
$$;

-- ----------------------------------------------------------------------------
-- 2. addresses
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.addresses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  label TEXT NOT NULL,
  line1 TEXT NOT NULL,
  line2 TEXT,
  city TEXT NOT NULL,
  state TEXT NOT NULL,
  pincode TEXT NOT NULL CHECK (pincode ~ '^\d{6}$'),
  phone TEXT,
  is_default BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 3. categories (hierarchical)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.categories (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  parent_id UUID REFERENCES public.categories(id) ON DELETE SET NULL,
  name TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  description TEXT,
  image_url TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 4. products
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.products (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  category_id UUID NOT NULL REFERENCES public.categories(id) ON DELETE RESTRICT,
  name TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  description TEXT,
  pricing_type TEXT NOT NULL CHECK (pricing_type IN ('weight', 'piece')),
  unit TEXT NOT NULL CHECK (unit IN ('kg', 'gram', 'piece')),
  price_paise BIGINT NOT NULL CHECK (price_paise >= 0),
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 5. product_images
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.product_images (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  storage_path TEXT NOT NULL,
  alt_text TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_primary BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 6. product_variants
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.product_variants (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  sku TEXT UNIQUE,
  unit_quantity NUMERIC(10,3) NOT NULL CHECK (unit_quantity > 0),
  price_paise BIGINT NOT NULL CHECK (price_paise >= 0),
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 7. inventory
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.inventory (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  variant_id UUID REFERENCES public.product_variants(id) ON DELETE CASCADE,
  quantity NUMERIC(12,3) NOT NULL DEFAULT 0 CHECK (quantity >= 0),
  low_stock_threshold NUMERIC(12,3) NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (product_id, variant_id)
);

-- ----------------------------------------------------------------------------
-- 8. carts
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.carts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL UNIQUE REFERENCES public.profiles(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 9. cart_items
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.cart_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  cart_id UUID NOT NULL REFERENCES public.carts(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  variant_id UUID REFERENCES public.product_variants(id) ON DELETE SET NULL,
  quantity NUMERIC(12,3) NOT NULL CHECK (quantity > 0),
  unit TEXT NOT NULL CHECK (unit IN ('kg', 'gram', 'piece')),
  added_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (cart_id, product_id, variant_id)
);

-- ----------------------------------------------------------------------------
-- 10. orders
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.orders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  order_number TEXT NOT NULL UNIQUE,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'confirmed', 'preparing', 'out_for_delivery', 'ready_for_pickup', 'delivered', 'picked_up', 'cancelled')),
  fulfillment_type TEXT NOT NULL CHECK (fulfillment_type IN ('delivery', 'pickup')),
  delivery_address_id UUID REFERENCES public.addresses(id) ON DELETE SET NULL,
  pickup_notes TEXT,
  payment_method TEXT NOT NULL CHECK (payment_method IN ('cod', 'upi')),
  payment_status TEXT NOT NULL DEFAULT 'pending' CHECK (payment_status IN ('pending', 'paid', 'failed', 'refunded')),
  subtotal_paise BIGINT NOT NULL CHECK (subtotal_paise >= 0),
  delivery_fee_paise BIGINT NOT NULL DEFAULT 0 CHECK (delivery_fee_paise >= 0),
  total_paise BIGINT NOT NULL CHECK (total_paise >= 0),
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 11. order_items (price snapshots)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.order_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
  variant_id UUID REFERENCES public.product_variants(id) ON DELETE SET NULL,
  product_name TEXT NOT NULL,
  unit TEXT NOT NULL CHECK (unit IN ('kg', 'gram', 'piece')),
  quantity NUMERIC(12,3) NOT NULL CHECK (quantity > 0),
  unit_price_paise BIGINT NOT NULL CHECK (unit_price_paise >= 0),
  line_total_paise BIGINT NOT NULL CHECK (line_total_paise >= 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 12. payment_records
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.payment_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  method TEXT NOT NULL CHECK (method IN ('cod', 'upi')),
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'paid', 'failed', 'refunded')),
  amount_paise BIGINT NOT NULL CHECK (amount_paise >= 0),
  upi_transaction_id TEXT,
  upi_reference TEXT,
  paid_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 13. store_settings
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.store_settings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  key TEXT NOT NULL UNIQUE,
  value JSONB NOT NULL,
  description TEXT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ============================================================================
-- Indexes
-- ============================================================================
CREATE INDEX IF NOT EXISTS idx_categories_parent_id ON public.categories(parent_id);
CREATE INDEX IF NOT EXISTS idx_categories_slug ON public.categories(slug);
CREATE INDEX IF NOT EXISTS idx_products_category_id ON public.products(category_id);
CREATE INDEX IF NOT EXISTS idx_products_slug ON public.products(slug);
CREATE INDEX IF NOT EXISTS idx_products_is_active ON public.products(is_active) WHERE is_active = true;
CREATE INDEX IF NOT EXISTS idx_product_images_product_id ON public.product_images(product_id);
CREATE INDEX IF NOT EXISTS idx_product_variants_product_id ON public.product_variants(product_id);
CREATE INDEX IF NOT EXISTS idx_inventory_product_id ON public.inventory(product_id);
CREATE INDEX IF NOT EXISTS idx_cart_items_cart_id ON public.cart_items(cart_id);
CREATE INDEX IF NOT EXISTS idx_orders_user_id ON public.orders(user_id);
CREATE INDEX IF NOT EXISTS idx_orders_status ON public.orders(status);
CREATE INDEX IF NOT EXISTS idx_order_items_order_id ON public.order_items(order_id);
CREATE INDEX IF NOT EXISTS idx_addresses_user_id ON public.addresses(user_id);

-- ============================================================================
-- Row Level Security
-- ============================================================================
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.addresses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_images ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_variants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.carts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cart_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.store_settings ENABLE ROW LEVEL SECURITY;

-- profiles
DROP POLICY IF EXISTS "profiles_select_own" ON public.profiles;
CREATE POLICY "profiles_select_own" ON public.profiles
  FOR SELECT USING (auth.uid() = id);

DROP POLICY IF EXISTS "profiles_update_own" ON public.profiles;
CREATE POLICY "profiles_update_own" ON public.profiles
  FOR UPDATE USING (auth.uid() = id)
  WITH CHECK (auth.uid() = id AND role = (SELECT role FROM public.profiles WHERE id = auth.uid()));

DROP POLICY IF EXISTS "profiles_select_admin" ON public.profiles;
CREATE POLICY "profiles_select_admin" ON public.profiles
  FOR SELECT USING (public.is_admin());

DROP POLICY IF EXISTS "profiles_update_admin" ON public.profiles;
CREATE POLICY "profiles_update_admin" ON public.profiles
  FOR UPDATE USING (public.is_admin());

DROP POLICY IF EXISTS "profiles_insert_admin" ON public.profiles;
CREATE POLICY "profiles_insert_admin" ON public.profiles
  FOR INSERT WITH CHECK (public.is_admin());

-- addresses
DROP POLICY IF EXISTS "addresses_all_own" ON public.addresses;
CREATE POLICY "addresses_all_own" ON public.addresses
  FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "addresses_all_admin" ON public.addresses;
CREATE POLICY "addresses_all_admin" ON public.addresses
  FOR ALL USING (public.is_admin());

-- categories
DROP POLICY IF EXISTS "categories_select_active" ON public.categories;
CREATE POLICY "categories_select_active" ON public.categories
  FOR SELECT USING (is_active = true);

DROP POLICY IF EXISTS "categories_all_admin" ON public.categories;
CREATE POLICY "categories_all_admin" ON public.categories
  FOR ALL USING (public.is_admin());

-- products
DROP POLICY IF EXISTS "products_select_active" ON public.products;
CREATE POLICY "products_select_active" ON public.products
  FOR SELECT USING (is_active = true);

DROP POLICY IF EXISTS "products_all_admin" ON public.products;
CREATE POLICY "products_all_admin" ON public.products
  FOR ALL USING (public.is_admin());

-- product_images
DROP POLICY IF EXISTS "product_images_select" ON public.product_images;
CREATE POLICY "product_images_select" ON public.product_images
  FOR SELECT USING (true);

DROP POLICY IF EXISTS "product_images_all_admin" ON public.product_images;
CREATE POLICY "product_images_all_admin" ON public.product_images
  FOR ALL USING (public.is_admin());

-- product_variants
DROP POLICY IF EXISTS "product_variants_select_active" ON public.product_variants;
CREATE POLICY "product_variants_select_active" ON public.product_variants
  FOR SELECT USING (is_active = true);

DROP POLICY IF EXISTS "product_variants_all_admin" ON public.product_variants;
CREATE POLICY "product_variants_all_admin" ON public.product_variants
  FOR ALL USING (public.is_admin());

-- inventory
DROP POLICY IF EXISTS "inventory_select" ON public.inventory;
CREATE POLICY "inventory_select" ON public.inventory
  FOR SELECT USING (true);

DROP POLICY IF EXISTS "inventory_all_admin" ON public.inventory;
CREATE POLICY "inventory_all_admin" ON public.inventory
  FOR ALL USING (public.is_admin());

-- carts
DROP POLICY IF EXISTS "carts_all_own" ON public.carts;
CREATE POLICY "carts_all_own" ON public.carts
  FOR ALL USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

-- cart_items (via cart ownership)
DROP POLICY IF EXISTS "cart_items_all_own" ON public.cart_items;
CREATE POLICY "cart_items_all_own" ON public.cart_items
  FOR ALL USING (
    EXISTS (SELECT 1 FROM public.carts WHERE id = cart_id AND user_id = auth.uid())
  ) WITH CHECK (
    EXISTS (SELECT 1 FROM public.carts WHERE id = cart_id AND user_id = auth.uid())
  );

-- orders
DROP POLICY IF EXISTS "orders_select_own" ON public.orders;
CREATE POLICY "orders_select_own" ON public.orders
  FOR SELECT USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "orders_insert_own" ON public.orders;
CREATE POLICY "orders_insert_own" ON public.orders
  FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "orders_all_admin" ON public.orders;
CREATE POLICY "orders_all_admin" ON public.orders
  FOR ALL USING (public.is_admin());

-- order_items (via order ownership)
DROP POLICY IF EXISTS "order_items_select_own" ON public.order_items;
CREATE POLICY "order_items_select_own" ON public.order_items
  FOR SELECT USING (
    EXISTS (SELECT 1 FROM public.orders WHERE id = order_id AND user_id = auth.uid())
  );

DROP POLICY IF EXISTS "order_items_insert_own" ON public.order_items;
CREATE POLICY "order_items_insert_own" ON public.order_items
  FOR INSERT WITH CHECK (
    EXISTS (SELECT 1 FROM public.orders WHERE id = order_id AND user_id = auth.uid())
  );

DROP POLICY IF EXISTS "order_items_all_admin" ON public.order_items;
CREATE POLICY "order_items_all_admin" ON public.order_items
  FOR ALL USING (public.is_admin());

-- payment_records (via order ownership)
DROP POLICY IF EXISTS "payment_records_select_own" ON public.payment_records;
CREATE POLICY "payment_records_select_own" ON public.payment_records
  FOR SELECT USING (
    EXISTS (SELECT 1 FROM public.orders WHERE id = order_id AND user_id = auth.uid())
  );

DROP POLICY IF EXISTS "payment_records_all_admin" ON public.payment_records;
CREATE POLICY "payment_records_all_admin" ON public.payment_records
  FOR ALL USING (public.is_admin());

-- store_settings
DROP POLICY IF EXISTS "store_settings_select" ON public.store_settings;
CREATE POLICY "store_settings_select" ON public.store_settings
  FOR SELECT USING (true);

DROP POLICY IF EXISTS "store_settings_all_admin" ON public.store_settings;
CREATE POLICY "store_settings_all_admin" ON public.store_settings
  FOR ALL USING (public.is_admin());

-- ============================================================================
-- Trigger: auto-create profile on signup
-- ============================================================================
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, full_name, role)
  VALUES (NEW.id, COALESCE(NEW.raw_user_meta_data->>'full_name', ''), 'customer');
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user();

-- ============================================================================
-- Storage bucket: product-images
-- ============================================================================
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('product-images', 'product-images', true, 5242880, ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/gif'])
ON CONFLICT (id) DO NOTHING;

-- Storage policies
DROP POLICY IF EXISTS "product_images_public_read" ON storage.objects;
CREATE POLICY "product_images_public_read" ON storage.objects
  FOR SELECT USING (bucket_id = 'product-images');

DROP POLICY IF EXISTS "product_images_admin_insert" ON storage.objects;
CREATE POLICY "product_images_admin_insert" ON storage.objects
  FOR INSERT WITH CHECK (bucket_id = 'product-images' AND public.is_admin());

DROP POLICY IF EXISTS "product_images_admin_update" ON storage.objects;
CREATE POLICY "product_images_admin_update" ON storage.objects
  FOR UPDATE USING (bucket_id = 'product-images' AND public.is_admin());

DROP POLICY IF EXISTS "product_images_admin_delete" ON storage.objects;
CREATE POLICY "product_images_admin_delete" ON storage.objects
  FOR DELETE USING (bucket_id = 'product-images' AND public.is_admin());

-- ============================================================================
-- Seed: default store settings
-- ============================================================================
INSERT INTO public.store_settings (key, value, description)
VALUES
  ('delivery_fee_paise', '0'::jsonb, 'Default delivery fee in paise'),
  ('free_delivery_threshold_paise', '0'::jsonb, 'Minimum order amount for free delivery in paise'),
  ('store_name', '"Lee_shop"'::jsonb, 'Store display name'),
  ('currency_code', '"INR"'::jsonb, 'Currency code')
ON CONFLICT (key) DO NOTHING;

-- ############################################################################
-- BEGIN: 0002_profile_insert_policy.sql
-- ############################################################################

-- ============================================================================
-- Lee_shop Phase 3B: Allow users to insert their own profile (fallback)
-- Migration: 0002_profile_insert_policy
-- ============================================================================

-- Allow authenticated users to insert their own profile with role 'customer'.
-- This is a fallback for when the auth trigger doesn't fire.
-- The CHECK constraint ensures users cannot self-promote to admin.
DROP POLICY IF EXISTS "profiles_insert_own" ON public.profiles;
CREATE POLICY "profiles_insert_own" ON public.profiles
  FOR INSERT
  WITH CHECK (auth.uid() = id AND role = 'customer');


-- ############################################################################
-- BEGIN: 0003_notifications.sql
-- ############################################################################

-- ============================================================================
-- Lee_shop Phase A: In-app order notifications
-- Migration: 0003_notifications
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. notifications table
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  type TEXT NOT NULL DEFAULT 'order_placed',
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  is_read BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_notifications_user_created
  ON public.notifications(user_id, created_at DESC);

-- One notification per admin per order (idempotent trigger upserts).
CREATE UNIQUE INDEX IF NOT EXISTS notifications_user_order_unique
  ON public.notifications (user_id, ((payload->>'order_id')));

-- ----------------------------------------------------------------------------
-- 2. Row Level Security
-- ----------------------------------------------------------------------------
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "notifications_select_own" ON public.notifications;
CREATE POLICY "notifications_select_own" ON public.notifications
  FOR SELECT USING (auth.uid() = user_id AND public.is_admin());

DROP POLICY IF EXISTS "notifications_update_own" ON public.notifications;
CREATE POLICY "notifications_update_own" ON public.notifications
  FOR UPDATE USING (auth.uid() = user_id AND public.is_admin())
  WITH CHECK (auth.uid() = user_id AND public.is_admin());

DROP POLICY IF EXISTS "notifications_delete_own" ON public.notifications;
CREATE POLICY "notifications_delete_own" ON public.notifications
  FOR DELETE USING (auth.uid() = user_id AND public.is_admin());

-- No INSERT policy: only SECURITY DEFINER functions / service role can insert.

-- ----------------------------------------------------------------------------
-- 3. Trigger: fan out a notification to every admin after order items exist
--
-- Order items are inserted AFTER the order row, so an orders INSERT trigger
-- cannot see the products. A statement-level trigger on order_items fires once
-- after the bulk insert completes, when every item is available.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.notify_admins_on_order_items()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order_id UUID;
  v_order public.orders%ROWTYPE;
  v_customer_name TEXT;
  v_customer_email TEXT;
  v_items JSONB;
BEGIN
  FOR v_order_id IN SELECT DISTINCT order_id FROM inserted LOOP
    SELECT * INTO v_order FROM public.orders WHERE id = v_order_id;
    IF NOT FOUND THEN
      CONTINUE;
    END IF;

    SELECT full_name INTO v_customer_name
    FROM public.profiles
    WHERE id = v_order.user_id;

    SELECT email INTO v_customer_email
    FROM auth.users
    WHERE id = v_order.user_id;

    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'product_name', product_name,
          'quantity', quantity,
          'unit', unit,
          'line_total_paise', line_total_paise
        )
        ORDER BY created_at
      ),
      '[]'::jsonb
    )
    INTO v_items
    FROM public.order_items
    WHERE order_id = v_order_id;

    INSERT INTO public.notifications (user_id, title, body, type, payload)
    SELECT
      p.id,
      'New order ' || v_order.order_number,
      'From ' || COALESCE(v_customer_name, 'Customer') || ' · ' ||
        CASE
          WHEN v_order.fulfillment_type = 'delivery' THEN 'Delivery'
          ELSE 'Pickup'
        END ||
        ' · ₹' || (v_order.total_paise / 100.0)::numeric(12, 2)::text,
      'order_placed',
      jsonb_build_object(
        'order_id', v_order.id,
        'order_number', v_order.order_number,
        'customer_name', COALESCE(v_customer_name, ''),
        'customer_email', COALESCE(v_customer_email, ''),
        'items', v_items,
        'total_paise', v_order.total_paise,
        'fulfillment', v_order.fulfillment_type,
        'payment_method', v_order.payment_method
      )
    FROM public.profiles p
    WHERE p.role = 'admin'
    ON CONFLICT (user_id, (payload->>'order_id')) DO UPDATE SET
      payload = EXCLUDED.payload,
      body = EXCLUDED.body,
      title = EXCLUDED.title;
  END LOOP;

  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS on_order_items_inserted ON public.order_items;
CREATE TRIGGER on_order_items_inserted
AFTER INSERT ON public.order_items
REFERENCING NEW TABLE AS inserted
FOR EACH STATEMENT
EXECUTE FUNCTION public.notify_admins_on_order_items();

-- ----------------------------------------------------------------------------
-- 4. Realtime: let admins receive inserts without polling
-- ----------------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'notifications'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;
  END IF;
END;
$$;


-- ############################################################################
-- BEGIN: 0007_lee_shop_worker_hiring_foundation.sql
-- ############################################################################

-- ============================================================================
-- Worker Hiring — Phase 1: Foundation and worker registration
-- Migration: 0007_lee_shop_worker_hiring_foundation
--
-- Additive only. Nothing here touches the existing shop tables (profiles,
-- products, orders, payment_records, notifications) except reading
-- profiles.role / profiles.id. All marketplace tables are prefixed
-- `lee_shop_` to avoid collisions.
--
-- Security model (mirrors 0003_notifications.sql):
--   * SELECT is allowed through RLS for the owning user and admins only.
--   * There are NO INSERT/UPDATE/DELETE policies. Every write goes through a
--     SECURITY DEFINER function that re-checks identity, ownership and the
--     allowed status transition. The Flutter app can never set
--     verification_status, profile_active or version directly.
--   * Public worker browsing is NOT exposed in Phase 1. Phase 2 adds a safe
--     public projection (view/RPC) instead of widening this table.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Service category catalogue (owner-editable via admin RPCs in Phase 2)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.lee_shop_service_categories (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  slug TEXT NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9-]{2,60}$'),
  display_name TEXT NOT NULL CHECK (char_length(display_name) BETWEEN 2 AND 80),
  description TEXT CHECK (description IS NULL OR char_length(description) <= 400),
  is_active BOOLEAN NOT NULL DEFAULT true,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 2. Worker marketplace profile (one per authenticated user)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.lee_shop_workers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL UNIQUE REFERENCES public.profiles(id) ON DELETE CASCADE,
  display_name TEXT NOT NULL CHECK (char_length(display_name) BETWEEN 2 AND 80),
  -- Public profile photo only (own storage folder). Never identity documents.
  photo_url TEXT CHECK (photo_url IS NULL OR char_length(photo_url) <= 500),
  experience_years INTEGER NOT NULL DEFAULT 0
    CHECK (experience_years BETWEEN 0 AND 60),
  bio TEXT CHECK (bio IS NULL OR char_length(bio) <= 1000),
  service_city TEXT NOT NULL DEFAULT 'Chennai'
    CHECK (char_length(service_city) BETWEEN 2 AND 80),
  locality TEXT CHECK (locality IS NULL OR char_length(locality) <= 80),
  verification_status TEXT NOT NULL DEFAULT 'DRAFT'
    CHECK (verification_status IN (
      'DRAFT', 'SUBMITTED', 'UNDER_REVIEW', 'APPROVED', 'REJECTED', 'SUSPENDED'
    )),
  -- Applicant-visible reason for the latest rejection/suspension. Internal
  -- security notes never live in this column. Cleared on approval.
  status_reason TEXT CHECK (status_reason IS NULL OR char_length(status_reason) <= 400),
  profile_active BOOLEAN NOT NULL DEFAULT false,
  version INTEGER NOT NULL DEFAULT 1 CHECK (version > 0),
  submitted_at TIMESTAMPTZ,
  reviewed_at TIMESTAMPTZ,
  reviewed_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- 3. Worker <-> category (a worker offers one or more categories)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.lee_shop_worker_categories (
  worker_id UUID NOT NULL
    REFERENCES public.lee_shop_workers(id) ON DELETE CASCADE,
  category_id UUID NOT NULL
    REFERENCES public.lee_shop_service_categories(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (worker_id, category_id)
);

-- ----------------------------------------------------------------------------
-- 4. Worker skills
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.lee_shop_worker_skills (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  worker_id UUID NOT NULL
    REFERENCES public.lee_shop_workers(id) ON DELETE CASCADE,
  skill_name TEXT NOT NULL CHECK (char_length(skill_name) BETWEEN 1 AND 60),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (worker_id, skill_name)
);

-- ----------------------------------------------------------------------------
-- 5. Append-only verification status history
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.lee_shop_worker_status_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  worker_id UUID NOT NULL
    REFERENCES public.lee_shop_workers(id) ON DELETE CASCADE,
  from_status TEXT CHECK (from_status IS NULL OR from_status IN (
    'DRAFT', 'SUBMITTED', 'UNDER_REVIEW', 'APPROVED', 'REJECTED', 'SUSPENDED'
  )),
  to_status TEXT NOT NULL CHECK (to_status IN (
    'DRAFT', 'SUBMITTED', 'UNDER_REVIEW', 'APPROVED', 'REJECTED', 'SUSPENDED'
  )),
  actor_type TEXT NOT NULL CHECK (actor_type IN ('WORKER', 'ADMIN', 'SYSTEM')),
  actor_id UUID,
  reason TEXT CHECK (reason IS NULL OR char_length(reason) <= 400),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ----------------------------------------------------------------------------
-- Indexes
-- ----------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_lee_shop_service_categories_active
  ON public.lee_shop_service_categories(sort_order) WHERE is_active = true;
CREATE INDEX IF NOT EXISTS idx_lee_shop_workers_status
  ON public.lee_shop_workers(verification_status, profile_active);
CREATE INDEX IF NOT EXISTS idx_lee_shop_workers_city
  ON public.lee_shop_workers(service_city, locality);
CREATE INDEX IF NOT EXISTS idx_lee_shop_worker_categories_category
  ON public.lee_shop_worker_categories(category_id);
CREATE INDEX IF NOT EXISTS idx_lee_shop_worker_skills_worker
  ON public.lee_shop_worker_skills(worker_id);
CREATE INDEX IF NOT EXISTS idx_lee_shop_worker_status_history_worker
  ON public.lee_shop_worker_status_history(worker_id, created_at DESC);

-- ============================================================================
-- Row Level Security
-- ============================================================================
ALTER TABLE public.lee_shop_service_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lee_shop_workers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lee_shop_worker_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lee_shop_worker_skills ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.lee_shop_worker_status_history ENABLE ROW LEVEL SECURITY;

-- Helper: does the signed-in user own this worker row?
CREATE OR REPLACE FUNCTION public.lee_shop_owns_worker(p_worker_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.lee_shop_workers
    WHERE id = p_worker_id AND user_id = auth.uid()
  );
$$;

REVOKE ALL ON FUNCTION public.lee_shop_owns_worker(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.lee_shop_owns_worker(UUID) TO authenticated;

-- categories: active catalogue for any signed-in user; admins see everything.
DROP POLICY IF EXISTS "lee_shop_service_categories_select_active"
  ON public.lee_shop_service_categories;
CREATE POLICY "lee_shop_service_categories_select_active"
  ON public.lee_shop_service_categories
  FOR SELECT USING (is_active = true AND auth.uid() IS NOT NULL);

DROP POLICY IF EXISTS "lee_shop_service_categories_all_admin"
  ON public.lee_shop_service_categories;
CREATE POLICY "lee_shop_service_categories_all_admin"
  ON public.lee_shop_service_categories
  FOR ALL USING (public.is_admin()) WITH CHECK (public.is_admin());

-- workers: owner or admin only (no public listing in Phase 1).
DROP POLICY IF EXISTS "lee_shop_workers_select_own" ON public.lee_shop_workers;
CREATE POLICY "lee_shop_workers_select_own" ON public.lee_shop_workers
  FOR SELECT USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "lee_shop_workers_select_admin" ON public.lee_shop_workers;
CREATE POLICY "lee_shop_workers_select_admin" ON public.lee_shop_workers
  FOR SELECT USING (public.is_admin());

-- worker categories: owner or admin.
DROP POLICY IF EXISTS "lee_shop_worker_categories_select" ON public.lee_shop_worker_categories;
CREATE POLICY "lee_shop_worker_categories_select" ON public.lee_shop_worker_categories
  FOR SELECT USING (
    public.lee_shop_owns_worker(worker_id) OR public.is_admin()
  );

-- worker skills: owner or admin.
DROP POLICY IF EXISTS "lee_shop_worker_skills_select" ON public.lee_shop_worker_skills;
CREATE POLICY "lee_shop_worker_skills_select" ON public.lee_shop_worker_skills
  FOR SELECT USING (
    public.lee_shop_owns_worker(worker_id) OR public.is_admin()
  );

-- status history: owner or admin. Append-only (no UPDATE/DELETE policies).
DROP POLICY IF EXISTS "lee_shop_worker_status_history_select" ON public.lee_shop_worker_status_history;
CREATE POLICY "lee_shop_worker_status_history_select"
  ON public.lee_shop_worker_status_history
  FOR SELECT USING (
    public.lee_shop_owns_worker(worker_id) OR public.is_admin()
  );

-- ============================================================================
-- Server-side writes
-- ============================================================================

-- ----------------------------------------------------------------------------
-- Save (create or update) the caller's own draft application.
-- Only DRAFT and REJECTED applications may be edited. Status, profile_active
-- and reviewed_* are never taken from the client.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.lee_shop_worker_save_draft(
  p_display_name TEXT,
  p_experience_years INTEGER,
  p_bio TEXT,
  p_service_city TEXT,
  p_locality TEXT,
  p_photo_url TEXT,
  p_category_ids UUID[],
  p_skills TEXT[]
)
RETURNS public.lee_shop_workers
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_worker public.lee_shop_workers%ROWTYPE;
  v_category_id UUID;
  v_skill TEXT;
  v_skills TEXT[] := ARRAY[]::TEXT[];
  v_display_name TEXT := btrim(COALESCE(p_display_name, ''));
  v_city TEXT := btrim(COALESCE(p_service_city, ''));
  v_locality TEXT := NULLIF(btrim(COALESCE(p_locality, '')), '');
  v_bio TEXT := NULLIF(btrim(COALESCE(p_bio, '')), '');
  v_photo TEXT := NULLIF(btrim(COALESCE(p_photo_url, '')), '');
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'You must be signed in to apply.'
      USING ERRCODE = '42501';
  END IF;

  IF char_length(v_display_name) < 2 OR char_length(v_display_name) > 80 THEN
    RAISE EXCEPTION 'Display name must be 2-80 characters.'
      USING ERRCODE = '22023';
  END IF;

  IF p_experience_years IS NULL
     OR p_experience_years < 0
     OR p_experience_years > 60 THEN
    RAISE EXCEPTION 'Experience must be between 0 and 60 years.'
      USING ERRCODE = '22023';
  END IF;

  IF v_bio IS NOT NULL AND char_length(v_bio) > 1000 THEN
    RAISE EXCEPTION 'Bio must be 1000 characters or fewer.'
      USING ERRCODE = '22023';
  END IF;

  IF char_length(v_city) < 2 OR char_length(v_city) > 80 THEN
    RAISE EXCEPTION 'Service city must be 2-80 characters.'
      USING ERRCODE = '22023';
  END IF;

  IF v_locality IS NOT NULL AND char_length(v_locality) > 80 THEN
    RAISE EXCEPTION 'Locality must be 80 characters or fewer.'
      USING ERRCODE = '22023';
  END IF;

  IF v_photo IS NOT NULL AND char_length(v_photo) > 500 THEN
    RAISE EXCEPTION 'Photo reference is too long.'
      USING ERRCODE = '22023';
  END IF;

  IF p_category_ids IS NULL OR array_length(p_category_ids, 1) IS NULL THEN
    RAISE EXCEPTION 'Select at least one service category.'
      USING ERRCODE = '22023';
  END IF;

  IF array_length(p_category_ids, 1) > 5 THEN
    RAISE EXCEPTION 'Select at most 5 service categories.'
      USING ERRCODE = '22023';
  END IF;

  FOREACH v_category_id IN ARRAY p_category_ids LOOP
    IF NOT EXISTS (
      SELECT 1 FROM public.lee_shop_service_categories
      WHERE id = v_category_id AND is_active = true
    ) THEN
      RAISE EXCEPTION 'One of the selected categories is not available.'
        USING ERRCODE = '22023';
    END IF;
  END LOOP;

  IF p_skills IS NOT NULL THEN
    FOREACH v_skill IN ARRAY p_skills LOOP
      v_skill := btrim(COALESCE(v_skill, ''));
      CONTINUE WHEN v_skill = '';
      IF char_length(v_skill) > 60 THEN
        RAISE EXCEPTION 'Each skill must be 60 characters or fewer.'
          USING ERRCODE = '22023';
      END IF;
      IF NOT (v_skill = ANY (v_skills)) THEN
        v_skills := array_append(v_skills, v_skill);
      END IF;
    END LOOP;
  END IF;

  IF array_length(v_skills, 1) > 10 THEN
    RAISE EXCEPTION 'Add at most 10 skills.'
      USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_worker
  FROM public.lee_shop_workers
  WHERE user_id = v_uid
  FOR UPDATE;

  IF FOUND THEN
    IF v_worker.verification_status NOT IN ('DRAFT', 'REJECTED') THEN
      RAISE EXCEPTION 'This application can no longer be edited.'
        USING ERRCODE = '55000';
    END IF;

    UPDATE public.lee_shop_workers
    SET display_name = v_display_name,
        experience_years = p_experience_years,
        bio = v_bio,
        service_city = v_city,
        locality = v_locality,
        photo_url = v_photo,
        version = version + 1,
        updated_at = now()
    WHERE id = v_worker.id
    RETURNING * INTO v_worker;
  ELSE
    INSERT INTO public.lee_shop_workers (
      user_id, display_name, experience_years, bio,
      service_city, locality, photo_url
    )
    VALUES (
      v_uid, v_display_name, p_experience_years, v_bio,
      v_city, v_locality, v_photo
    )
    RETURNING * INTO v_worker;
  END IF;

  DELETE FROM public.lee_shop_worker_categories
  WHERE worker_id = v_worker.id;

  INSERT INTO public.lee_shop_worker_categories (worker_id, category_id)
  SELECT v_worker.id, cid
  FROM (SELECT DISTINCT unnest(p_category_ids) AS cid) AS selected;

  DELETE FROM public.lee_shop_worker_skills
  WHERE worker_id = v_worker.id;

  IF array_length(v_skills, 1) IS NOT NULL THEN
    INSERT INTO public.lee_shop_worker_skills (worker_id, skill_name)
    SELECT v_worker.id, s.skill_name
    FROM unnest(v_skills) AS s(skill_name);
  END IF;

  RETURN v_worker;
END;
$$;

REVOKE ALL ON FUNCTION public.lee_shop_worker_save_draft(
  TEXT, INTEGER, TEXT, TEXT, TEXT, TEXT, UUID[], TEXT[]
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.lee_shop_worker_save_draft(
  TEXT, INTEGER, TEXT, TEXT, TEXT, TEXT, UUID[], TEXT[]
) TO authenticated;

-- ----------------------------------------------------------------------------
-- Submit the caller's application for admin review.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.lee_shop_worker_submit_application()
RETURNS public.lee_shop_workers
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_worker public.lee_shop_workers%ROWTYPE;
  v_from TEXT;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'You must be signed in to apply.'
      USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_worker
  FROM public.lee_shop_workers
  WHERE user_id = v_uid
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Save your profile before submitting.'
      USING ERRCODE = '55000';
  END IF;

  IF v_worker.verification_status NOT IN ('DRAFT', 'REJECTED') THEN
    RAISE EXCEPTION 'This application has already been submitted.'
      USING ERRCODE = '55000';
  END IF;

  IF char_length(btrim(v_worker.display_name)) < 2 THEN
    RAISE EXCEPTION 'Add your display name before submitting.'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.lee_shop_worker_categories
    WHERE worker_id = v_worker.id
  ) THEN
    RAISE EXCEPTION 'Select at least one service category before submitting.'
      USING ERRCODE = '22023';
  END IF;

  v_from := v_worker.verification_status;

  UPDATE public.lee_shop_workers
  SET verification_status = 'SUBMITTED',
      status_reason = NULL,
      submitted_at = now(),
      updated_at = now(),
      version = version + 1
  WHERE id = v_worker.id
  RETURNING * INTO v_worker;

  INSERT INTO public.lee_shop_worker_status_history (
    worker_id, from_status, to_status, actor_type, actor_id
  )
  VALUES (v_worker.id, v_from, 'SUBMITTED', 'WORKER', v_uid);

  -- Reuses the existing admin inbox (notifications select is admin-only).
  INSERT INTO public.notifications (user_id, title, body, type, payload)
  SELECT
    p.id,
    'New worker application',
    COALESCE(v_worker.display_name, 'A worker') || ' applied to join the marketplace'
      || COALESCE(' · ' || v_worker.locality, ''),
    'worker_application',
    jsonb_build_object(
      'worker_id', v_worker.id,
      'worker_user_id', v_worker.user_id,
      'service_city', v_worker.service_city
    )
  FROM public.profiles p
  WHERE p.role = 'admin';

  RETURN v_worker;
END;
$$;

REVOKE ALL ON FUNCTION public.lee_shop_worker_submit_application() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.lee_shop_worker_submit_application() TO authenticated;

-- ----------------------------------------------------------------------------
-- Admin moderation: claim for review, approve, reject or suspend.
-- Reasons are mandatory for REJECT and SUSPEND and are applicant-visible.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.lee_shop_admin_set_worker_status(
  p_worker_id UUID,
  p_action TEXT,
  p_reason TEXT DEFAULT NULL
)
RETURNS public.lee_shop_workers
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor UUID := auth.uid();
  v_action TEXT := upper(btrim(COALESCE(p_action, '')));
  v_reason TEXT := NULLIF(btrim(COALESCE(p_reason, '')), '');
  v_worker public.lee_shop_workers%ROWTYPE;
  v_from TEXT;
  v_to TEXT;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Only an administrator can review applications.'
      USING ERRCODE = '42501';
  END IF;

  IF v_reason IS NOT NULL AND char_length(v_reason) > 400 THEN
    RAISE EXCEPTION 'Reason must be 400 characters or fewer.'
      USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_worker
  FROM public.lee_shop_workers
  WHERE id = p_worker_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Worker application not found.'
      USING ERRCODE = 'P0002';
  END IF;

  v_from := v_worker.verification_status;

  IF v_action = 'CLAIM' THEN
    IF v_from <> 'SUBMITTED' THEN
      RAISE EXCEPTION 'Only a submitted application can be claimed for review.'
        USING ERRCODE = '55000';
    END IF;
    v_to := 'UNDER_REVIEW';
  ELSIF v_action = 'APPROVE' THEN
    IF v_from NOT IN ('SUBMITTED', 'UNDER_REVIEW', 'SUSPENDED') THEN
      RAISE EXCEPTION 'This application cannot be approved from its current state.'
        USING ERRCODE = '55000';
    END IF;
    v_to := 'APPROVED';
  ELSIF v_action = 'REJECT' THEN
    IF v_from NOT IN ('SUBMITTED', 'UNDER_REVIEW') THEN
      RAISE EXCEPTION 'Only a pending application can be rejected.'
        USING ERRCODE = '55000';
    END IF;
    IF v_reason IS NULL THEN
      RAISE EXCEPTION 'A reason is required when rejecting an application.'
        USING ERRCODE = '22023';
    END IF;
    v_to := 'REJECTED';
  ELSIF v_action = 'SUSPEND' THEN
    IF v_from <> 'APPROVED' THEN
      RAISE EXCEPTION 'Only an approved worker can be suspended.'
        USING ERRCODE = '55000';
    END IF;
    IF v_reason IS NULL THEN
      RAISE EXCEPTION 'A reason is required when suspending a worker.'
        USING ERRCODE = '22023';
    END IF;
    v_to := 'SUSPENDED';
  ELSE
    RAISE EXCEPTION 'Unsupported action: %', COALESCE(p_action, '')
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.lee_shop_workers
  SET verification_status = v_to,
      profile_active = (v_to = 'APPROVED'),
      status_reason = CASE WHEN v_to = 'APPROVED' THEN NULL ELSE v_reason END,
      reviewed_at = now(),
      reviewed_by = v_actor,
      updated_at = now(),
      version = version + 1
  WHERE id = v_worker.id
  RETURNING * INTO v_worker;

  INSERT INTO public.lee_shop_worker_status_history (
    worker_id, from_status, to_status, actor_type, actor_id, reason
  )
  VALUES (v_worker.id, v_from, v_to, 'ADMIN', v_actor, v_reason);

  RETURN v_worker;
END;
$$;

REVOKE ALL ON FUNCTION public.lee_shop_admin_set_worker_status(UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.lee_shop_admin_set_worker_status(UUID, TEXT, TEXT)
  TO authenticated;

-- ============================================================================
-- Storage: public profile photos, writable only inside the caller's own folder
-- (path convention: `<auth.uid()>/<filename>`). No identity documents.
-- ============================================================================
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'worker-photos',
  'worker-photos',
  true,
  5242880,
  ARRAY['image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "worker_photos_public_read" ON storage.objects;
CREATE POLICY "worker_photos_public_read" ON storage.objects
  FOR SELECT USING (bucket_id = 'worker-photos');

DROP POLICY IF EXISTS "worker_photos_owner_insert" ON storage.objects;
CREATE POLICY "worker_photos_owner_insert" ON storage.objects
  FOR INSERT WITH CHECK (
    bucket_id = 'worker-photos'
    AND auth.uid() IS NOT NULL
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

DROP POLICY IF EXISTS "worker_photos_owner_update" ON storage.objects;
CREATE POLICY "worker_photos_owner_update" ON storage.objects
  FOR UPDATE USING (
    bucket_id = 'worker-photos'
    AND auth.uid() IS NOT NULL
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

DROP POLICY IF EXISTS "worker_photos_owner_delete" ON storage.objects;
CREATE POLICY "worker_photos_owner_delete" ON storage.objects
  FOR DELETE USING (
    bucket_id = 'worker-photos'
    AND auth.uid() IS NOT NULL
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

-- ============================================================================
-- Seed: launch category catalogue (synthetic defaults; owner selects final
-- set and definitions — decision D2 in the tracker).
-- ============================================================================
INSERT INTO public.lee_shop_service_categories (slug, display_name, description, sort_order)
VALUES
  ('electrician', 'Electrician', 'Wiring, fittings, switches and electrical repairs', 10),
  ('plumber', 'Plumber', 'Leaks, taps, pipelines and sanitary fittings', 20),
  ('carpenter', 'Carpenter', 'Furniture assembly, doors and woodwork repairs', 30),
  ('painter', 'Painter', 'Interior and exterior painting and touch-ups', 40),
  ('ac-technician', 'AC Technician', 'Air-conditioner installation, service and repair', 50),
  ('house-cleaning', 'House Cleaning', 'Deep cleaning and regular home cleaning', 60),
  ('driver', 'Driver', 'Local driving assignments by the hour or trip', 70),
  ('construction-worker', 'Construction Worker', 'Masonry, tiling and general site labour', 80),
  ('mechanic', 'Mechanic', 'Two-wheeler and car servicing and repairs', 90),
  ('gardener', 'Gardener', 'Garden upkeep, pruning and landscaping', 100)
ON CONFLICT (slug) DO NOTHING;


-- ############################################################################
-- VERIFY (read-only): copy the lines inside the comment into a new query
-- ############################################################################
/*
-- 1. Tables should exist:
select table_name
from information_schema.tables
where table_schema = 'public'
  and (table_name like 'lee_shop_%' or table_name in
       ('profiles','addresses','categories','products','product_images',
        'product_variants','inventory','carts','cart_items','orders',
        'order_items','payment_records','store_settings','notifications'))
order by table_name;

-- 2. 10 seeded service categories + 4 store settings:
select slug, display_name, sort_order, is_active
from public.lee_shop_service_categories order by sort_order;
select key, value from public.store_settings order by key;

-- 3. RLS flags: every lee_shop_* table should show rowsecurity = true:
select relname, relrowsecurity
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and relname like 'lee_shop_%' and relkind = 'r'
order by relname;

-- 4. Policies on marketplace tables:
select tablename, policyname, cmd
from pg_policies where schemaname = 'public' and tablename like 'lee_shop_%'
order by tablename, policyname;

-- 5. RPCs exist with EXECUTE granted only to authenticated (+ owner):
select p.proname, p.prosecdef as security_definer,
       has_function_privilege('authenticated', p.oid, 'execute') as authenticated_can_execute,
       has_function_privilege('anon', p.oid, 'execute') as anon_can_execute
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in ('lee_shop_worker_save_draft',
                    'lee_shop_worker_submit_application',
                    'lee_shop_admin_set_worker_status',
                    'lee_shop_owns_worker')
order by p.proname;

-- 6. worker-photos bucket + storage policies:
select id, public, file_size_limit, allowed_mime_types
from storage.buckets where id = 'worker-photos';
select policyname, cmd from pg_policies
where schemaname = 'storage' and tablename = 'objects'
  and policyname like 'worker_photos_%'
order by policyname;
*/
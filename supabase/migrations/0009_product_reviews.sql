-- ============================================================================
-- Lee_shop: product reviews
-- Migration: 0009_product_reviews
-- ============================================================================
-- Customers can leave one review per product per completed order (delivered or
-- picked_up). Reviews are public-readable for product display.

CREATE TABLE IF NOT EXISTS public.product_reviews (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  rating INTEGER NOT NULL CHECK (rating >= 1 AND rating <= 5),
  comment TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT product_reviews_order_product_user_key
    UNIQUE (order_id, product_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_product_reviews_product_id
  ON public.product_reviews(product_id);

CREATE INDEX IF NOT EXISTS idx_product_reviews_user_id
  ON public.product_reviews(user_id);

CREATE INDEX IF NOT EXISTS idx_product_reviews_order_id
  ON public.product_reviews(order_id);

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------
ALTER TABLE public.product_reviews ENABLE ROW LEVEL SECURITY;

-- Public read (matches product_images public visibility; change to
-- auth.uid() IS NOT NULL if reviews should be authenticated-only).
DROP POLICY IF EXISTS "product_reviews_select" ON public.product_reviews;
CREATE POLICY "product_reviews_select" ON public.product_reviews
  FOR SELECT
  USING (true);

-- Buyer can insert a review only for their own completed order that contains
-- the product.
DROP POLICY IF EXISTS "product_reviews_insert_own" ON public.product_reviews;
CREATE POLICY "product_reviews_insert_own" ON public.product_reviews
  FOR INSERT
  TO authenticated
  WITH CHECK (
    auth.uid() = user_id
    AND EXISTS (
      SELECT 1
      FROM public.orders o
      WHERE o.id = order_id
        AND o.user_id = auth.uid()
        AND o.status IN ('delivered', 'picked_up')
    )
    AND EXISTS (
      SELECT 1
      FROM public.order_items oi
WHERE oi.order_id = product_reviews.order_id
        AND oi.product_id = product_reviews.product_id
    )
  );

-- Buyer can edit their own review.
DROP POLICY IF EXISTS "product_reviews_update_own" ON public.product_reviews;
CREATE POLICY "product_reviews_update_own" ON public.product_reviews
  FOR UPDATE
  TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- Buyer can delete their own review.
DROP POLICY IF EXISTS "product_reviews_delete_own" ON public.product_reviews;
CREATE POLICY "product_reviews_delete_own" ON public.product_reviews
  FOR DELETE
  TO authenticated
  USING (auth.uid() = user_id);

-- Admin full access.
DROP POLICY IF EXISTS "product_reviews_all_admin" ON public.product_reviews;
CREATE POLICY "product_reviews_all_admin" ON public.product_reviews
  FOR ALL
  TO authenticated
  USING (public.is_admin())
  WITH CHECK (public.is_admin());

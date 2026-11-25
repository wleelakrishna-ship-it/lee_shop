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

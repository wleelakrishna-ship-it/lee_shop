-- Allow a user to cancel (set status to 'cancelled') their own order
-- while it is still pending, confirmed, or preparing.
-- Terminal orders (delivered, picked_up, cancelled) and every other
-- status transition remain restricted to admins.

DROP POLICY IF EXISTS "orders_update_own" ON public.orders;
CREATE POLICY "orders_update_own" ON public.orders
    FOR UPDATE
    USING (
        auth.uid() = user_id
        AND status IN ('pending', 'confirmed', 'preparing')
    )
    WITH CHECK (
        auth.uid() = user_id
        AND status = 'cancelled'
    );

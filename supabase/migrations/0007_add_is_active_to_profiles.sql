-- ============================================================================
-- Lee_shop Phase 3B: Add is_active to profiles
-- Migration: 0007_add_is_active_to_profiles
-- ============================================================================

-- Add is_active column to profiles (soft delete instead of hard delete)
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT true;

-- Add index for efficient queries on active users
CREATE INDEX IF NOT EXISTS idx_profiles_is_active ON public.profiles(is_active);

-- Update RLS: block inactive users from selecting their own profile
DROP POLICY IF EXISTS "profiles_select_own" ON public.profiles;
CREATE POLICY "profiles_select_own" ON public.profiles
  FOR SELECT USING (auth.uid() = id AND is_active = true);

-- Update RLS: block inactive users from updating their own profile
DROP POLICY IF EXISTS "profiles_update_own" ON public.profiles;
CREATE POLICY "profiles_update_own" ON public.profiles
  FOR UPDATE USING (auth.uid() = id AND is_active = true)
  WITH CHECK (auth.uid() = id AND is_active = true AND role = (SELECT role FROM public.profiles WHERE id = auth.uid()));

-- Allow inactive users to be selected by admins (already covered by profiles_select_admin)

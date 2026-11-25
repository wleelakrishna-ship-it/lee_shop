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

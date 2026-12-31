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

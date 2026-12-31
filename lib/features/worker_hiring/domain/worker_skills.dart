/// Allowed primary skills, mirroring the CHECK constraint on
/// `public.worker_profiles.primary_skill` in `supabase/manual/work_hire_setup.sql`.
const List<String> kWorkerPrimarySkills = <String>[
  'Electrician',
  'Plumber',
  'Carpenter',
  'Painter',
  'Mason',
  'Construction Worker',
  'Cleaning',
  'Gardening',
  'Agricultural Worker',
  'Driver',
  'Housekeeping',
  'Other',
];

/// Maximum number of optional additional skills stored per worker profile.
const int kMaxAdditionalSkills = 10;

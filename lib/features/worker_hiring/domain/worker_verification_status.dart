/// Worker verification lifecycle for `public.worker_profiles`.
///
/// Mirrors the `verification_status` CHECK constraint in
/// `supabase/manual/work_hire_setup.sql`.
///
/// [unknown] is the safe fallback for any status this build does not recognise:
/// it is never public and never editable, so a newer server value can never be
/// mistaken for an approved or pending profile.
enum WorkerVerificationStatus {
  pending('PENDING'),
  approved('APPROVED'),
  rejected('REJECTED'),
  suspended('SUSPENDED'),
  unknown('UNKNOWN');

  const WorkerVerificationStatus(this.dbValue);

  /// Exact value stored in the database.
  final String dbValue;

  /// Parses a database value, returning [unknown] for null/unrecognised input.
  static WorkerVerificationStatus fromDb(String? value) {
    if (value == null) return WorkerVerificationStatus.unknown;
    for (final WorkerVerificationStatus status in values) {
      if (status.dbValue == value) return status;
    }
    return WorkerVerificationStatus.unknown;
  }

  /// Whether the profile may be shown in the public marketplace.
  bool get isPublic => this == WorkerVerificationStatus.approved;

  /// Whether the worker may edit their own profile.
  ///
  /// Suspended and unknown profiles are read-only. Editing an approved or
  /// rejected profile resets it to pending in the database trigger.
  bool get canEdit =>
      this == WorkerVerificationStatus.pending ||
      this == WorkerVerificationStatus.approved ||
      this == WorkerVerificationStatus.rejected;

  /// Whether the profile is waiting for admin action.
  bool get isPendingReview => this == WorkerVerificationStatus.pending;

  /// Short label for badges and status rows.
  String get label => switch (this) {
    WorkerVerificationStatus.pending => 'Pending',
    WorkerVerificationStatus.approved => 'Approved',
    WorkerVerificationStatus.rejected => 'Rejected',
    WorkerVerificationStatus.suspended => 'Suspended',
    WorkerVerificationStatus.unknown => 'Unknown',
  };

  /// Plain-language explanation shown on the worker profile screen.
  String get description => switch (this) {
    WorkerVerificationStatus.pending =>
      'Your profile is waiting for administrator verification. It will not '
          'appear in Find Workers until it is approved.',
    WorkerVerificationStatus.approved =>
      'Your profile is approved. Customers can find and book you while you '
          'are available.',
    WorkerVerificationStatus.rejected =>
      'Your profile was not approved. Update the details below and save to '
          'send it for verification again.',
    WorkerVerificationStatus.suspended =>
      'Your profile is suspended and is not shown to customers. Contact '
          'support for help.',
    WorkerVerificationStatus.unknown =>
      'We could not read your profile status. Refresh to try again.',
  };
}

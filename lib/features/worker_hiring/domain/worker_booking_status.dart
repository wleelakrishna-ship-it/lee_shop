/// Booking lifecycle for `public.work_bookings`.
///
/// Mirrors the `status` CHECK constraint and the transition guard triggers in
/// `supabase/manual/work_hire_setup.sql` (legacy date/days flow) and
/// `supabase/manual/work_hire_phase3_setup.sql` (Phase 3 booking engine).
/// [unknown] is the safe fallback for any value this build does not recognise,
/// so a newer server value can never be mistaken for an actionable booking.
enum WorkerBookingStatus {
  pending('PENDING', 'Pending'),
  accepted('ACCEPTED', 'Accepted'),
  rejected('REJECTED', 'Rejected'),
  inProgress('IN_PROGRESS', 'In progress'),
  completed('COMPLETED', 'Completed'),
  cancelled('CANCELLED', 'Cancelled'),

  // Phase 3 booking engine states (engine_version = 'phase3').
  pendingAdvance('PENDING_ADVANCE', 'Advance due'),
  awaitingWorker('AWAITING_WORKER', 'Awaiting worker'),
  confirmed('CONFIRMED', 'Confirmed'),
  workDone('WORK_DONE', 'Work done'),
  balanceDue('BALANCE_DUE', 'Balance due'),
  expired('EXPIRED', 'Expired'),
  disputed('DISPUTED', 'Disputed'),

  unknown('UNKNOWN', 'Unknown');

  const WorkerBookingStatus(this.dbValue, this.label);

  /// Exact value stored in the database.
  final String dbValue;

  /// Short label for badges and status rows.
  final String label;

  /// Parses a database value, returning [unknown] for null/unrecognised input.
  static WorkerBookingStatus fromDb(String? value) {
    if (value == null) return WorkerBookingStatus.unknown;
    for (final WorkerBookingStatus status in values) {
      if (status.dbValue == value) return status;
    }
    return WorkerBookingStatus.unknown;
  }

  /// Whether no further normal user lifecycle action is expected.
  bool get isTerminal =>
      this == WorkerBookingStatus.rejected ||
      this == WorkerBookingStatus.completed ||
      this == WorkerBookingStatus.cancelled ||
      this == WorkerBookingStatus.expired ||
      this == WorkerBookingStatus.unknown;

  /// Whether this status only exists in the Phase 3 booking engine.
  bool get isPhase3Only => switch (this) {
    WorkerBookingStatus.pendingAdvance ||
    WorkerBookingStatus.awaitingWorker ||
    WorkerBookingStatus.confirmed ||
    WorkerBookingStatus.workDone ||
    WorkerBookingStatus.balanceDue ||
    WorkerBookingStatus.expired ||
    WorkerBookingStatus.disputed => true,
    _ => false,
  };

  /// Plain-language explanation shown on the booking detail screen.
  String get description => switch (this) {
    WorkerBookingStatus.pending =>
      'Waiting for the worker to accept or reject this request.',
    WorkerBookingStatus.accepted =>
      'The worker accepted this request. Work has not started yet.',
    WorkerBookingStatus.rejected => 'The worker rejected this request.',
    WorkerBookingStatus.inProgress => 'Work is currently in progress.',
    WorkerBookingStatus.completed => 'Work has been completed.',
    WorkerBookingStatus.cancelled => 'This booking was cancelled.',
    WorkerBookingStatus.pendingAdvance =>
      'Pay the booking advance to send your request.',
    WorkerBookingStatus.awaitingWorker =>
      'Advance received. Waiting for the worker to accept.',
    WorkerBookingStatus.confirmed => 'Booking confirmed.',
    WorkerBookingStatus.workDone => 'Has the work been completed?',
    WorkerBookingStatus.balanceDue => 'Pay the remaining balance.',
    WorkerBookingStatus.expired =>
      'The booking hold expired before payment was confirmed.',
    WorkerBookingStatus.disputed => 'Support is reviewing your booking.',
    WorkerBookingStatus.unknown =>
      'We could not read this booking status. Refresh to try again.',
  };
}

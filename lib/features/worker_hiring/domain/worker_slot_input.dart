/// Validated future availability slot for a worker.
///
/// Times are converted to UTC before persistence. Ownership, reservation state
/// and version are assigned or checked by database triggers/RLS on
/// `public.worker_slots`.
class WorkerSlotInput {
  const WorkerSlotInput({required this.startsAt, required this.endsAt});

  final DateTime startsAt;
  final DateTime endsAt;

  static const Duration minDuration = Duration(minutes: 15);
  static const Duration maxDuration = Duration(hours: 12);

  static String? validateFuture(DateTime? startsAt, {DateTime? now}) {
    if (startsAt == null || !startsAt.isAfter(now ?? DateTime.now())) {
      return 'Choose a future start time for this slot.';
    }
    return null;
  }

  static String? validateRange(DateTime? startsAt, DateTime? endsAt) {
    if (startsAt == null || endsAt == null) {
      return 'Choose a date, start time and end time.';
    }
    if (!endsAt.isAfter(startsAt)) {
      return 'Slot end time must be after the start time.';
    }
    final Duration length = endsAt.difference(startsAt);
    if (length < minDuration || length > maxDuration) {
      return 'Slots must be between 15 minutes and 12 hours long.';
    }
    return null;
  }

  /// Column map for `public.worker_slots` insert.
  Map<String, dynamic> toRow(String workerId) => <String, dynamic>{
    'worker_id': workerId,
    'starts_at': startsAt.toUtc().toIso8601String(),
    'ends_at': endsAt.toUtc().toIso8601String(),
  };
}

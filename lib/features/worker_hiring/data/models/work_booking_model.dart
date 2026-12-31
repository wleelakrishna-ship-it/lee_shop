import '../../domain/booking_engine_action.dart';
import '../../domain/worker_booking_status.dart';
import '../../domain/worker_payment_method.dart';
import 'work_booking_engine_models.dart';

/// A booking row from `public.work_bookings` or the role-safe Phase 3
/// projection returned by `public.work_hire_get_booking` /
/// `public.work_hire_*` RPCs.
///
/// Parsing is defensive: missing optional fields never throw and an
/// unrecognised status becomes [WorkerBookingStatus.unknown]. Legacy rows have
/// `engine_version = 'legacy'` (the default) and keep their original fields;
/// Phase 3 rows add the booking-engine snapshot, server-computed next actions,
/// timeline, money obligations, attempts, refunds and dispute summary.
class WorkBookingModel {
  const WorkBookingModel({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.workerProfileId,
    required this.workerUserId,
    required this.workerName,
    required this.workerPrimarySkill,
    required this.workDescription,
    required this.workLocation,
    required this.workDate,
    required this.numberOfDays,
    required this.contactNumber,
    this.additionalInstructions,
    required this.paymentMethod,
    required this.dailySalaryPaise,
    required this.estimatedTotalPaise,
    required this.status,
    this.statusReason,
    required this.createdAt,
    required this.updatedAt,
    // Phase 3 booking-engine fields (all optional with safe defaults).
    this.engineVersion = 'legacy',
    this.serviceId,
    this.slotId,
    this.startsAt,
    this.endsAt,
    this.totalPaise,
    this.advancePaise,
    this.balancePaise,
    this.commissionBasisPoints,
    this.commissionPaise,
    this.policyVersion,
    this.quoteId,
    this.holdExpiresAt,
    this.acceptanceExpiresAt,
    this.completedAt,
    this.version = 1,
    this.currency = 'INR',
    this.serviceTitle = '',
    this.serviceScope = '',
    this.durationMinutes,
    this.cancellationTerms = '',
    this.locality = '',
    this.serviceAddress,
    this.taskNotes,
    this.privateDetailsVisible = false,
    this.nextActions = const <BookingNextAction>[],
    this.timeline = const <BookingTimelineEntry>[],
    this.obligations = const <BookingObligationModel>[],
    this.refunds = const <BookingRefundModel>[],
    this.attempts = const <BookingAttemptModel>[],
    this.dispute,
  });

  static const Object _unset = Object();

  final String id;
  final String customerId;
  final String customerName;
  final String workerProfileId;
  final String workerUserId;
  final String workerName;
  final String workerPrimarySkill;
  final String workDescription;
  final String workLocation;

  /// Date-only work date (local midnight).
  final DateTime workDate;
  final int numberOfDays;
  final String contactNumber;
  final String? additionalInstructions;
  final WorkerPaymentMethod paymentMethod;

  /// Integer paise; snapshot of the worker's daily rate at hire time.
  final int dailySalaryPaise;

  /// Integer paise; `dailySalaryPaise * numberOfDays`, fixed at hire time.
  final int estimatedTotalPaise;
  final WorkerBookingStatus status;
  final String? statusReason;
  final DateTime createdAt;
  final DateTime updatedAt;

  // ---------------------------------------------------------------------------
  // Phase 3 booking-engine snapshot
  // ---------------------------------------------------------------------------

  /// `'legacy'` for date/days bookings, `'phase3'` for the booking engine.
  final String engineVersion;
  final String? serviceId;
  final String? slotId;
  final DateTime? startsAt;
  final DateTime? endsAt;

  /// Integer paise; snapshotted total from the immutable quote.
  final int? totalPaise;

  /// Integer paise; snapshotted advance from the immutable quote.
  final int? advancePaise;

  /// Integer paise; total minus advance.
  final int? balancePaise;

  /// Commission basis points (1000 = 10%) snapshotted for transparency only.
  final int? commissionBasisPoints;

  /// Integer paise; commission snapshot (payouts are disabled in Phase 3).
  final int? commissionPaise;
  final String? policyVersion;
  final String? quoteId;
  final DateTime? holdExpiresAt;
  final DateTime? acceptanceExpiresAt;
  final DateTime? completedAt;

  /// Optimistic concurrency version incremented by server transitions.
  final int version;
  final String currency;
  final String serviceTitle;
  final String serviceScope;
  final int? durationMinutes;
  final String cancellationTerms;

  /// Approximate locality always visible to both participants.
  final String locality;

  /// Exact service address; null when hidden from a worker before acceptance.
  final String? serviceAddress;

  /// Task notes supplied by the customer.
  final String? taskNotes;

  /// Whether exact address/contact were revealed in this projection.
  final bool privateDetailsVisible;

  /// Server-computed actions allowed for the signed-in actor.
  final List<BookingNextAction> nextActions;
  final List<BookingTimelineEntry> timeline;
  final List<BookingObligationModel> obligations;
  final List<BookingRefundModel> refunds;
  final List<BookingAttemptModel> attempts;
  final BookingDisputeModel? dispute;

  bool get isPhase3 => engineVersion == 'phase3';

  /// Effective total: Phase 3 snapshot total, or legacy estimated total.
  int get totalAmountPaise => totalPaise ?? estimatedTotalPaise;
  int get advanceAmountPaise => advancePaise ?? 0;
  int get balanceAmountPaise => balancePaise ?? 0;

  /// Whether this booking is a legacy date/days booking.
  bool get isLegacy => !isPhase3;

  bool hasNextAction(BookingNextAction action) => nextActions.contains(action);

  /// Most recently created payment attempt, or null when none exists.
  BookingAttemptModel? get latestAttempt {
    BookingAttemptModel? latest;
    for (final BookingAttemptModel attempt in attempts) {
      if (latest == null ||
          attempt.createdAt.isAfter(latest.createdAt) ||
          (attempt.createdAt == latest.createdAt &&
              attempt.updatedAt.isAfter(latest.updatedAt))) {
        latest = attempt;
      }
    }
    return latest;
  }

  /// Most recently created refund obligation, or null when none exists.
  BookingRefundModel? get latestRefund {
    BookingRefundModel? latest;
    for (final BookingRefundModel refund in refunds) {
      if (latest == null ||
          refund.createdAt.isAfter(latest.createdAt) ||
          (refund.createdAt == latest.createdAt &&
              refund.updatedAt.isAfter(latest.updatedAt))) {
        latest = refund;
      }
    }
    return latest;
  }

  /// Payment action the signed-in role may take next, if any.
  BookingNextAction? get pendingPaymentAction {
    if (hasNextAction(BookingNextAction.payAdvance)) {
      return BookingNextAction.payAdvance;
    }
    if (hasNextAction(BookingNextAction.payBalance)) {
      return BookingNextAction.payBalance;
    }
    return null;
  }

  BookingObligationModel? obligationFor(String purpose) {
    for (final BookingObligationModel obligation in obligations) {
      if (obligation.purpose == purpose) return obligation;
    }
    return null;
  }

  BookingAttemptModel? attemptById(String attemptId) {
    for (final BookingAttemptModel attempt in attempts) {
      if (attempt.id == attemptId) return attempt;
    }
    return null;
  }

  bool isCustomer(String? userId) => userId != null && userId == customerId;

  bool isWorker(String? userId) => userId != null && userId == workerUserId;

  bool isParticipant(String? userId) => isCustomer(userId) || isWorker(userId);

  /// A customer may cancel only while the legacy request is still pending.
  bool canCustomerCancel(String? userId) =>
      isCustomer(userId) && status == WorkerBookingStatus.pending;

  /// The assigned worker may accept a pending legacy request.
  bool canWorkerAccept(String? userId) =>
      isWorker(userId) && status == WorkerBookingStatus.pending;

  /// The assigned worker may reject a pending legacy request with a reason.
  bool canWorkerReject(String? userId) =>
      isWorker(userId) && status == WorkerBookingStatus.pending;

  /// The assigned worker may start accepted legacy work.
  bool canWorkerStart(String? userId) =>
      isWorker(userId) && status == WorkerBookingStatus.accepted;

  /// The assigned worker may complete legacy work that is in progress.
  bool canWorkerComplete(String? userId) =>
      isWorker(userId) && status == WorkerBookingStatus.inProgress;

  factory WorkBookingModel.fromJson(Map<String, dynamic> json) {
    final String? engine = json['engine_version'] as String?;
    final BookingDisputeModel? dispute = json['dispute'] is Map
        ? BookingDisputeModel.fromJson(
            Map<String, dynamic>.from(json['dispute'] as Map),
          )
        : null;
    return WorkBookingModel(
      id: json['id'] as String? ?? '',
      customerId: json['customer_id'] as String? ?? '',
      customerName: json['customer_name'] as String? ?? '',
      workerProfileId: json['worker_profile_id'] as String? ?? '',
      workerUserId: json['worker_user_id'] as String? ?? '',
      workerName: json['worker_name'] as String? ?? '',
      workerPrimarySkill: json['worker_primary_skill'] as String? ?? '',
      workDescription: json['work_description'] as String? ?? '',
      workLocation: json['work_location'] as String? ?? '',
      workDate: _parseDateOnly(json['work_date']) ?? _todayUtc(),
      numberOfDays: (json['number_of_days'] as num?)?.toInt() ?? 0,
      contactNumber: json['contact_number'] as String? ?? '',
      additionalInstructions: json['additional_instructions'] as String?,
      paymentMethod: WorkerPaymentMethod.fromDb(
        json['payment_method'] as String?,
      ),
      dailySalaryPaise: (json['daily_salary_paise'] as num?)?.toInt() ?? 0,
      estimatedTotalPaise:
          (json['estimated_total_paise'] as num?)?.toInt() ?? 0,
      status: WorkerBookingStatus.fromDb(json['status'] as String?),
      statusReason: json['status_reason'] as String?,
      createdAt: _parseTimestamp(json['created_at']) ?? _nowUtc(),
      updatedAt: _parseTimestamp(json['updated_at']) ?? _nowUtc(),
      engineVersion: engine == null || engine.isEmpty ? 'legacy' : engine,
      serviceId: json['service_id'] as String?,
      slotId: json['slot_id'] as String?,
      startsAt: _parseTimestamp(json['starts_at']),
      endsAt: _parseTimestamp(json['ends_at']),
      totalPaise: (json['total_paise'] as num?)?.toInt(),
      advancePaise: (json['advance_paise'] as num?)?.toInt(),
      balancePaise: (json['balance_paise'] as num?)?.toInt(),
      commissionBasisPoints: (json['commission_basis_points'] as num?)?.toInt(),
      commissionPaise: (json['commission_paise'] as num?)?.toInt(),
      policyVersion: json['policy_version'] as String?,
      quoteId: json['quote_id'] as String?,
      holdExpiresAt: _parseTimestamp(json['hold_expires_at']),
      acceptanceExpiresAt: _parseTimestamp(json['acceptance_expires_at']),
      completedAt: _parseTimestamp(json['completed_at']),
      version: (json['version'] as num?)?.toInt() ?? 1,
      currency: json['currency'] as String? ?? 'INR',
      serviceTitle: json['service_title'] as String? ?? '',
      serviceScope: json['service_scope'] as String? ?? '',
      durationMinutes: (json['duration_minutes'] as num?)?.toInt(),
      cancellationTerms: json['cancellation_terms'] as String? ?? '',
      locality: json['locality'] as String? ?? '',
      serviceAddress: json['service_address'] as String?,
      taskNotes: json['task_notes'] as String?,
      privateDetailsVisible: json['private_details_visible'] as bool? ?? false,
      nextActions: _parseNextActions(json['next_actions']),
      timeline: _parseList(
        json['timeline'],
        (Map<String, dynamic> row) => BookingTimelineEntry.fromJson(row),
      ),
      obligations: _parseList(
        json['obligations'],
        (Map<String, dynamic> row) => BookingObligationModel.fromJson(row),
      ),
      refunds: _parseList(
        json['refunds'],
        (Map<String, dynamic> row) => BookingRefundModel.fromJson(row),
      ),
      attempts: _parseList(
        json['attempts'],
        (Map<String, dynamic> row) => BookingAttemptModel.fromJson(row),
      ),
      dispute: dispute,
    );
  }

  WorkBookingModel copyWith({
    WorkerBookingStatus? status,
    Object? statusReason = _unset,
    DateTime? updatedAt,
    int? version,
    List<BookingNextAction>? nextActions,
    List<BookingTimelineEntry>? timeline,
    List<BookingObligationModel>? obligations,
    List<BookingRefundModel>? refunds,
    List<BookingAttemptModel>? attempts,
    Object? dispute = _unset,
    Object? holdExpiresAt = _unset,
    Object? acceptanceExpiresAt = _unset,
    Object? completedAt = _unset,
    Object? additionalInstructions = _unset,
    Object? contactNumber = _unset,
    Object? serviceAddress = _unset,
    bool? privateDetailsVisible,
    String? workDescription,
    String? workLocation,
    Object? locality = _unset,
    String? serviceTitle,
    String? serviceScope,
    String? cancellationTerms,
    int? totalPaise,
    int? advancePaise,
    int? balancePaise,
    int? estimatedTotalPaise,
    String? policyVersion,
    Object? quoteId = _unset,
    Object? taskNotes = _unset,
  }) {
    return WorkBookingModel(
      id: id,
      customerId: customerId,
      customerName: customerName,
      workerProfileId: workerProfileId,
      workerUserId: workerUserId,
      workerName: workerName,
      workerPrimarySkill: workerPrimarySkill,
      workDescription: workDescription ?? this.workDescription,
      workLocation: workLocation ?? this.workLocation,
      workDate: workDate,
      numberOfDays: numberOfDays,
      contactNumber: identical(contactNumber, _unset)
          ? this.contactNumber
          : (contactNumber as String? ?? ''),
      additionalInstructions: identical(additionalInstructions, _unset)
          ? this.additionalInstructions
          : additionalInstructions as String?,
      paymentMethod: paymentMethod,
      dailySalaryPaise: dailySalaryPaise,
      estimatedTotalPaise: estimatedTotalPaise ?? this.estimatedTotalPaise,
      status: status ?? this.status,
      statusReason: identical(statusReason, _unset)
          ? this.statusReason
          : statusReason as String?,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      engineVersion: engineVersion,
      serviceId: serviceId,
      slotId: slotId,
      startsAt: startsAt,
      endsAt: endsAt,
      totalPaise: totalPaise ?? this.totalPaise,
      advancePaise: advancePaise ?? this.advancePaise,
      balancePaise: balancePaise ?? this.balancePaise,
      commissionBasisPoints: commissionBasisPoints,
      commissionPaise: commissionPaise,
      policyVersion: policyVersion ?? this.policyVersion,
      quoteId: identical(quoteId, _unset) ? this.quoteId : quoteId as String?,
      holdExpiresAt: identical(holdExpiresAt, _unset)
          ? this.holdExpiresAt
          : holdExpiresAt as DateTime?,
      acceptanceExpiresAt: identical(acceptanceExpiresAt, _unset)
          ? this.acceptanceExpiresAt
          : acceptanceExpiresAt as DateTime?,
      completedAt: identical(completedAt, _unset)
          ? this.completedAt
          : completedAt as DateTime?,
      version: version ?? this.version,
      currency: currency,
      serviceTitle: serviceTitle ?? this.serviceTitle,
      serviceScope: serviceScope ?? this.serviceScope,
      durationMinutes: durationMinutes,
      cancellationTerms: cancellationTerms ?? this.cancellationTerms,
      locality: identical(locality, _unset)
          ? this.locality
          : (locality as String? ?? ''),
      serviceAddress: identical(serviceAddress, _unset)
          ? this.serviceAddress
          : serviceAddress as String?,
      taskNotes: identical(taskNotes, _unset)
          ? this.taskNotes
          : taskNotes as String?,
      privateDetailsVisible:
          privateDetailsVisible ?? this.privateDetailsVisible,
      nextActions: nextActions ?? this.nextActions,
      timeline: timeline ?? this.timeline,
      obligations: obligations ?? this.obligations,
      refunds: refunds ?? this.refunds,
      attempts: attempts ?? this.attempts,
      dispute: identical(dispute, _unset)
          ? this.dispute
          : dispute as BookingDisputeModel?,
    );
  }

  static List<T> _parseList<T>(
    Object? raw,
    T Function(Map<String, dynamic> row) parse,
  ) {
    if (raw is! List) return <T>[];
    final List<T> result = <T>[];
    for (final Object? entry in raw) {
      if (entry is Map) {
        result.add(parse(Map<String, dynamic>.from(entry)));
      }
    }
    return List<T>.unmodifiable(result);
  }

  static List<BookingNextAction> _parseNextActions(Object? raw) {
    if (raw is! List) return const <BookingNextAction>[];
    final List<BookingNextAction> actions = <BookingNextAction>[];
    for (final Object? entry in raw) {
      if (entry is String) {
        final BookingNextAction? action = BookingNextAction.fromWire(entry);
        if (action != null) actions.add(action);
      }
    }
    return List<BookingNextAction>.unmodifiable(actions);
  }

  static DateTime? _parseTimestamp(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toUtc();
  }

  static DateTime? _parseDateOnly(Object? value) {
    if (value is! String || value.isEmpty) return null;
    final DateTime? parsed = DateTime.tryParse(value);
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  static DateTime _todayUtc() {
    final DateTime now = DateTime.now().toUtc();
    return DateTime(now.year, now.month, now.day);
  }

  static DateTime _nowUtc() => DateTime.now().toUtc();
}

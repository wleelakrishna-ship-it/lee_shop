// ignore_for_file: prefer_initializing_formals

import 'dart:typed_data';

import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/features/worker_hiring/data/models/public_worker_profile_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/public_worker_search_result.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_admin_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_list_item.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_category_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_payment_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_payment_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_quote_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_profile_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_service_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_slot_model.dart';
import 'package:lee_shop/features/worker_hiring/data/repositories/worker_hiring_repository.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/work_booking_engine_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/work_booking_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/work_category_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_booking_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_booking_status.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_payment_method.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_payment_status.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_profile_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_service_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_slot_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_verification_status.dart';

WorkerProfileModel fakeWorker({
  String id = 'w1',
  String userId = 'u1',
  String fullName = 'Ravi Kumar',
  String mobileNumber = '9876543210',
  String primarySkill = 'Electrician',
  List<String> additionalSkills = const <String>['Plumber'],
  String? workingType,
  String description = 'Synthetic test description for wiring work.',
  int expectedDailySalaryPaise = 80000,
  String workLocation = 'Chennai',
  String? profilePhotoPath,
  int? yearsExperience = 5,
  bool isAvailable = true,
  WorkerVerificationStatus status = WorkerVerificationStatus.pending,
  String? statusReason,
}) {
  final DateTime now = DateTime.utc(2026, 1, 1);
  return WorkerProfileModel(
    id: id,
    userId: userId,
    fullName: fullName,
    mobileNumber: mobileNumber,
    primarySkill: primarySkill,
    additionalSkills: additionalSkills,
    workingType: workingType,
    description: description,
    expectedDailySalaryPaise: expectedDailySalaryPaise,
    workLocation: workLocation,
    profilePhotoPath: profilePhotoPath,
    yearsExperience: yearsExperience,
    isAvailable: isAvailable,
    status: status,
    statusReason: statusReason,
    createdAt: now,
    updatedAt: now,
  );
}

PublicWorkerProfileModel fakePublicWorker({
  String id = 'w1',
  String fullName = 'Ravi Kumar',
  String primarySkill = 'Electrician',
  List<String> additionalSkills = const <String>['Plumber'],
  String? workingType,
  String description = 'Synthetic test description for wiring work.',
  int expectedDailySalaryPaise = 80000,
  String workLocation = 'Chennai',
  String? profilePhotoPath,
  int? yearsExperience = 5,
  bool isAvailable = true,
  WorkerVerificationStatus status = WorkerVerificationStatus.approved,
}) {
  final DateTime now = DateTime.utc(2026, 1, 1);
  return PublicWorkerProfileModel(
    id: id,
    fullName: fullName,
    primarySkill: primarySkill,
    additionalSkills: additionalSkills,
    workingType: workingType,
    description: description,
    expectedDailySalaryPaise: expectedDailySalaryPaise,
    workLocation: workLocation,
    profilePhotoPath: profilePhotoPath,
    yearsExperience: yearsExperience,
    isAvailable: isAvailable,
    status: status,
    createdAt: now,
    updatedAt: now,
  );
}

WorkBookingModel fakeBooking({
  String id = 'b1',
  String customerId = 'u1',
  String customerName = 'Test Customer',
  String workerProfileId = 'w1',
  String workerUserId = 'worker_user_w1',
  String workerName = 'Ravi Kumar',
  String workerPrimarySkill = 'Electrician',
  String workDescription = 'Fix wiring in the kitchen and hall.',
  String workLocation = 'Chennai',
  DateTime? workDate,
  int numberOfDays = 2,
  String contactNumber = '9876543210',
  String? additionalInstructions,
  WorkerPaymentMethod paymentMethod = WorkerPaymentMethod.cash,
  int dailySalaryPaise = 80000,
  int? estimatedTotalPaise,
  WorkerBookingStatus status = WorkerBookingStatus.pending,
  String? statusReason,
}) {
  final DateTime now = DateTime.utc(2026, 1, 1);
  return WorkBookingModel(
    id: id,
    customerId: customerId,
    customerName: customerName,
    workerProfileId: workerProfileId,
    workerUserId: workerUserId,
    workerName: workerName,
    workerPrimarySkill: workerPrimarySkill,
    workDescription: workDescription,
    workLocation: workLocation,
    workDate: workDate ?? DateTime(2026, 12, 25),
    numberOfDays: numberOfDays,
    contactNumber: contactNumber,
    additionalInstructions: additionalInstructions,
    paymentMethod: paymentMethod,
    dailySalaryPaise: dailySalaryPaise,
    estimatedTotalPaise: estimatedTotalPaise ?? dailySalaryPaise * numberOfDays,
    status: status,
    statusReason: statusReason,
    createdAt: now,
    updatedAt: now,
  );
}

WorkPaymentModel fakePayment({
  String id = 'p1',
  String bookingId = 'b1',
  String customerId = 'u1',
  String workerUserId = 'worker_user_w1',
  int amountPaise = 160000,
  WorkerPaymentMethod paymentMethod = WorkerPaymentMethod.cash,
  WorkerPaymentStatus status = WorkerPaymentStatus.pending,
  DateTime? receivedAt,
  String? receivedBy,
  String? confirmationDetails,
}) {
  final DateTime now = DateTime.utc(2026, 1, 1);
  return WorkPaymentModel(
    id: id,
    bookingId: bookingId,
    customerId: customerId,
    workerUserId: workerUserId,
    amountPaise: amountPaise,
    paymentMethod: paymentMethod,
    status: status,
    receivedAt: receivedAt,
    receivedBy: receivedBy,
    confirmationDetails: confirmationDetails,
    createdAt: now,
    updatedAt: now,
  );
}

WorkCategoryModel fakeWorkCategory({
  String id = 'c1',
  String slug = 'electrician',
  String displayName = 'Electrician',
  String? description = 'Wiring and electrical repairs.',
  bool active = true,
  int ordering = 10,
}) {
  final DateTime now = DateTime.utc(2026, 1, 1);
  return WorkCategoryModel(
    id: id,
    slug: slug,
    displayName: displayName,
    description: description,
    active: active,
    ordering: ordering,
    createdAt: now,
    updatedAt: now,
  );
}

WorkerServiceModel fakeWorkerService({
  String id = 's1',
  String workerId = 'w1',
  String? categoryId = 'c1',
  String? categoryName = 'Electrician',
  String title = 'Wiring check',
  String scopeDescription = 'Inspect and fix wiring faults in one room.',
  int pricePaise = 50000,
  String currency = 'INR',
  int durationMinutes = 90,
  bool active = true,
}) {
  final DateTime now = DateTime.utc(2026, 1, 1);
  return WorkerServiceModel(
    id: id,
    workerId: workerId,
    categoryId: categoryId,
    categoryName: categoryName,
    title: title,
    scopeDescription: scopeDescription,
    pricePaise: pricePaise,
    currency: currency,
    durationMinutes: durationMinutes,
    active: active,
    createdAt: now,
    updatedAt: now,
  );
}

WorkerSlotModel fakeWorkerSlot({
  String id = 'sl1',
  String workerId = 'w1',
  DateTime? startsAt,
  DateTime? endsAt,
  bool active = true,
  String reservationState = 'UNRESERVED',
  int version = 1,
}) {
  final DateTime now = DateTime.utc(2026, 1, 1);
  final DateTime start =
      startsAt ?? DateTime.now().toUtc().add(const Duration(days: 2));
  return WorkerSlotModel(
    id: id,
    workerId: workerId,
    startsAt: start,
    endsAt: endsAt ?? start.add(const Duration(hours: 2)),
    active: active,
    reservationState: reservationState,
    version: version,
    createdAt: now,
    updatedAt: now,
  );
}

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

DateTime _systemNowUtc() => DateTime.now().toUtc();

class FakeNotification {
  const FakeNotification({
    required this.userId,
    required this.bookingId,
    required this.templateKey,
    required this.dedupKey,
    required this.payload,
  });

  final String userId;
  final String? bookingId;
  final String templateKey;
  final String dedupKey;
  final Map<String, dynamic> payload;
}

class _FakeReservation {
  _FakeReservation({
    required this.bookingId,
    required this.workerId,
    required this.slotId,
    required this.startsAt,
    required this.endsAt,
    required this.expiresAt,
  });

  final String bookingId;
  final String workerId;
  final String slotId;
  final DateTime startsAt;
  final DateTime endsAt;
  DateTime expiresAt;
}

class _IdemEntry {
  _IdemEntry({required this.hash});

  final String hash;
  Object? response;
  bool completed = false;
}

class _FakeDisputeRecord {
  _FakeDisputeRecord({
    required this.bookingId,
    required this.openedBy,
    required this.dispute,
  });

  final String bookingId;
  final String openedBy;
  BookingDisputeModel dispute;
}

/// In-memory fake used by widget tests. No network, no Supabase.
class FakeWorkerHiringRepository implements WorkerHiringRepository {
  FakeWorkerHiringRepository({
    WorkerProfileModel? profile,
    this.currentUserId = 'u1',
    this.isAdmin = false,
    DateTime Function()? clock,
    this.profileError,
    this.listError,
    this.saveError,
    this.availabilityError,
    this.moderationError,
    this.publicSearchError,
    this.publicProfileError,
    this.createBookingError,
    this.bookingError,
    this.bookingStatusError,
    this.myBookingsError,
    this.myWorkRequestsError,
    this.paymentError,
    this.paymentUpdateError,
    this.categoryError,
    this.serviceError,
    this.slotError,
    this.publicServiceError,
    this.publicSlotError,
    this.autoCreatePayments = true,
    this.delay = Duration.zero,
    List<WorkerProfileModel>? pending,
    List<WorkerProfileModel>? approved,
    List<PublicWorkerProfileModel>? publicWorkers,
    List<WorkBookingModel>? bookings,
    List<WorkPaymentModel>? payments,
    List<WorkCategoryModel>? categories,
    List<WorkerServiceModel>? myServices,
    List<WorkerSlotModel>? mySlots,
    List<WorkerServiceModel>? publicServices,
    List<WorkerSlotModel>? publicSlots,
    List<AdminReconciliationCase>? reconciliationCases,
  }) : clock = clock ?? _systemNowUtc,
       _profile = profile,
       pendingWorkers = pending ?? <WorkerProfileModel>[],
       approvedWorkers = approved ?? <WorkerProfileModel>[],
       publicWorkers = publicWorkers ?? const <PublicWorkerProfileModel>[],
       bookings = bookings ?? <WorkBookingModel>[],
       payments = payments ?? <WorkPaymentModel>[],
       categories = categories ?? <WorkCategoryModel>[],
       myServices = myServices ?? <WorkerServiceModel>[],
       mySlots = mySlots ?? <WorkerSlotModel>[],
       publicServices = publicServices ?? <WorkerServiceModel>[],
       publicSlots = publicSlots ?? <WorkerSlotModel>[],
       reconciliationCases = reconciliationCases ?? <AdminReconciliationCase>[];

  @override
  String? currentUserId;
  bool isAdmin;

  /// Test clock used for Phase 3 hold/acceptance deadlines and timestamps.
  DateTime Function() clock;

  WorkerProfileModel? _profile;
  Object? profileError;
  Object? listError;
  Object? saveError;
  Object? availabilityError;
  Object? moderationError;
  Object? publicSearchError;
  Object? publicProfileError;
  Object? createBookingError;
  Object? bookingError;
  Object? bookingStatusError;
  Object? myBookingsError;
  Object? myWorkRequestsError;
  Object? paymentError;
  Object? paymentUpdateError;
  Object? categoryError;
  Object? serviceError;
  Object? slotError;
  Object? publicServiceError;
  Object? publicSlotError;

  /// Optional failure hook for every Phase 3 RPC method.
  Object? phase3Error;
  final bool autoCreatePayments;
  Duration delay;

  List<WorkerProfileModel> pendingWorkers;
  List<WorkerProfileModel> approvedWorkers;
  List<PublicWorkerProfileModel> publicWorkers;
  List<WorkBookingModel> bookings;
  List<WorkPaymentModel> payments;
  List<WorkCategoryModel> categories;
  List<WorkerServiceModel> myServices;
  List<WorkerSlotModel> mySlots;
  List<WorkerServiceModel> publicServices;
  List<WorkerSlotModel> publicSlots;

  /// Phase 5 admin permissions. When [isAdmin] is true and no override was
  /// set, all Phase 5 permissions are granted (matching the SQL bootstrap).
  Set<String>? _adminPermissions;
  Set<String> get adminPermissions =>
      _adminPermissions ??
      (isAdmin ? AdminPermissions.all.toSet() : <String>{});
  set adminPermissions(Set<String> value) => _adminPermissions = value;

  final List<AdminReconciliationCase> reconciliationCases;
  final List<AdminAuditLogEntry> auditEntries = <AdminAuditLogEntry>[];
  AdminPayoutSettings payoutSettings = const AdminPayoutSettings(
    provider: 'razorpay',
    paymentMode: 'test',
    livePaymentsEnabled: false,
    payoutsEnabled: false,
  );

  /// User ids that the fake treats as lacking `booking.support` permission
  /// when assigning disputes.
  final Set<String> usersWithoutSupportPermission = <String>{};
  int _auditSeq = 0;

  // Phase 5 admin counters and recorded arguments.
  int adminContextCalls = 0;
  Object? adminContextError;
  int adminListBookingsCalls = 0;
  int adminGetBookingDetailCalls = 0;
  int adminListPaymentsCalls = 0;
  int adminListReconciliationCasesCalls = 0;
  int adminResolveReconciliationCaseCalls = 0;
  int adminListRefundsCalls = 0;
  int adminApproveRefundCalls = 0;
  int adminListDisputesCalls = 0;
  int adminAssignDisputeCalls = 0;
  int adminListPayoutReadinessCalls = 0;
  int adminListAuditLogCalls = 0;
  String? lastAdminBookingId;
  String? lastApprovedRefundId;
  String? lastAssignedDisputeId;
  String? lastAssigneeId;
  String? lastResolvedCaseId;
  String? lastAdminQuery;
  String? lastAdminStatus;
  AdminContext? lastAdminContext;

  int profileCalls = 0;
  int saveCalls = 0;
  int availabilityCalls = 0;
  int publicSearchCalls = 0;
  int publicProfileCalls = 0;
  int createBookingCalls = 0;
  int getBookingCalls = 0;
  int listMyBookingsCalls = 0;
  int listMyWorkRequestsCalls = 0;
  int updateBookingStatusCalls = 0;
  int getPaymentCalls = 0;
  int markPaymentReceivedCalls = 0;
  int listCategoriesCalls = 0;
  int createCategoryCalls = 0;
  int updateCategoryCalls = 0;
  int listMyServicesCalls = 0;
  int saveServiceCalls = 0;
  int listMySlotsCalls = 0;
  int createSlotCalls = 0;
  int deactivateSlotCalls = 0;
  int listPublicServicesCalls = 0;
  int listPublicSlotsCalls = 0;

  // Phase 3 booking-engine counters and recorded state (test seams).
  int previewQuoteCalls = 0;
  int createPhase3BookingCalls = 0;
  int performPhase3ActionCalls = 0;
  int createPaymentOrderCalls = 0;
  int confirmFakePaymentCalls = 0;
  int createGatewayOrderCalls = 0;
  int verifyGatewayPaymentCalls = 0;
  int reconcileGatewayPaymentCalls = 0;
  int requestAdminRefundCalls = 0;
  int processDueGatewayRefundsCalls = 0;
  int reconcileDueGatewayRefundsCalls = 0;
  int reconcileDueGatewayPaymentsCalls = 0;
  String? lastVerifySignature;
  String? lastReconcileAttemptId;
  String? lastAdminRefundReason;
  int? lastAdminRefundAmountPaise;

  /// Phase 4 fake seams: signature that forces reconciliation in verify,
  /// reconciliation outcome (`success`, `pending`, `order_ready`), and an
  /// optional override for the provider key used by gateway orders.
  String? gatewayForceReconcileSignature;
  String gatewayReconcileOutcome = 'pending';
  String gatewayKeyId = 'rzp_test_fake_key';
  bool _allowProviderConfirm = false;
  int expireDueBookingsCalls = 0;
  int resolveDisputeCalls = 0;
  String? lastPreviewWorkerId;
  String? lastPreviewServiceId;
  String? lastPreviewSlotId;
  WorkBookingReserveInput? lastReserveInput;
  final List<WorkBookingReserveInput> reserveInputHistory =
      <WorkBookingReserveInput>[];
  String? lastActionBookingId;
  BookingEngineAction? lastEngineAction;
  String? lastActionReason;
  String? lastActionRequestKey;
  int? lastActionExpectedVersion;
  String? lastPaymentPurposeBookingId;
  PaymentPurpose? lastPaymentPurpose;
  String? lastPaymentOrderRequestKey;
  String? lastConfirmAttemptId;
  FakePaymentOutcome? lastConfirmOutcome;
  String? lastResolveDisputeId;
  DisputeResolutionOutcome? lastResolveOutcome;
  final List<FakeNotification> notifications = <FakeNotification>[];
  final Map<String, _FakeReservation> _reservations =
      <String, _FakeReservation>{};
  final Map<String, List<BookingTimelineEntry>> _timelines =
      <String, List<BookingTimelineEntry>>{};
  final Map<String, List<BookingObligationModel>> _obligations =
      <String, List<BookingObligationModel>>{};
  final Map<String, List<BookingRefundModel>> _refunds =
      <String, List<BookingRefundModel>>{};
  final Map<String, List<BookingAttemptModel>> _attempts =
      <String, List<BookingAttemptModel>>{};
  final List<_FakeDisputeRecord> _disputes = <_FakeDisputeRecord>[];
  final Map<String, _IdemEntry> _idempotency = <String, _IdemEntry>{};
  final Set<String> _refundDedupKeys = <String>{};
  final Set<String> _notificationDedupKeys = <String>{};
  int _historySeq = 0;
  int _obligationSeq = 0;
  int _refundSeq = 0;
  int _disputeSeq = 0;
  int _quoteSeq = 0;
  int _uuidSeq = 0;

  bool get isSlotReserved => _slotsSnapshot().any((s) => s.isReserved);

  List<BookingRefundModel> refundsFor(String bookingId) =>
      List<BookingRefundModel>.unmodifiable(
        _refunds[bookingId] ?? const <BookingRefundModel>[],
      );

  List<BookingAttemptModel> attemptsFor(String bookingId) =>
      List<BookingAttemptModel>.unmodifiable(
        _attempts[bookingId] ?? const <BookingAttemptModel>[],
      );

  List<BookingTimelineEntry> timelineFor(String bookingId) =>
      List<BookingTimelineEntry>.unmodifiable(
        _timelines[bookingId] ?? const <BookingTimelineEntry>[],
      );

  bool hasActiveReservationFor(String bookingId) =>
      _reservations.containsKey(bookingId);

  int get idempotencyEntryCount => _idempotency.length;

  List<WorkerSlotModel> _slotsSnapshot() => <WorkerSlotModel>[
    ...publicSlots,
    ...mySlots,
  ];

  DateTime _now() => clock().toUtc();
  String? lastPublicProfileId;
  String? lastBookingId;
  String? lastPaymentBookingId;
  String? lastConfirmationDetails;
  String? lastPublicServicesWorkerId;
  String? lastPublicSlotsWorkerId;
  String? lastServiceId;
  String? lastSlotId;
  WorkCategoryInput? lastCategoryInput;
  WorkerServiceInput? lastServiceInput;
  WorkerSlotInput? lastSlotInput;
  WorkBookingInput? lastBookingInput;
  WorkerProfileInput? lastInput;
  final List<({String bookingId, WorkerBookingAction action, String? reason})>
  bookingStatusCalls =
      <({String bookingId, WorkerBookingAction action, String? reason})>[];
  String? uploadedFileName;
  final List<({String workerId, WorkerAdminAction action, String? reason})>
  moderationCalls =
      <({String workerId, WorkerAdminAction action, String? reason})>[];
  final List<
    ({
      String? skill,
      String? locationQuery,
      int? minSalaryPaise,
      int? maxSalaryPaise,
      int page,
      int pageSize,
    })
  >
  publicSearchRequests =
      <
        ({
          String? skill,
          String? locationQuery,
          int? minSalaryPaise,
          int? maxSalaryPaise,
          int page,
          int pageSize,
        })
      >[];

  WorkerProfileModel? get storedProfile => _profile;

  Future<void> _wait() async {
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
  }

  @override
  Future<WorkerProfileModel?> getMyWorkerProfile() async {
    profileCalls++;
    await _wait();
    if (profileError != null) throw profileError!;
    return _profile;
  }

  @override
  Future<WorkerProfileModel> saveProfile(WorkerProfileInput input) async {
    saveCalls++;
    lastInput = input;
    await _wait();
    if (saveError != null) throw saveError!;
    final WorkerProfileModel? existing = _profile;
    if (existing != null &&
        existing.status == WorkerVerificationStatus.suspended) {
      throw StateError('Suspended profiles cannot be edited.');
    }
    final bool contentChanged =
        existing == null ||
        existing.fullName != input.fullName ||
        existing.mobileNumber != input.mobileNumber ||
        existing.primarySkill != input.primarySkill ||
        !_sameList(existing.additionalSkills, input.additionalSkills) ||
        existing.workingType != input.workingType ||
        existing.description != input.description ||
        existing.expectedDailySalaryPaise != input.expectedDailySalaryPaise ||
        existing.workLocation != input.workLocation ||
        existing.profilePhotoPath != input.profilePhotoPath ||
        existing.yearsExperience != input.yearsExperience;

    final WorkerVerificationStatus nextStatus;
    final String? nextReason;
    if (existing == null) {
      nextStatus = WorkerVerificationStatus.pending;
      nextReason = null;
    } else if (contentChanged &&
        (existing.status == WorkerVerificationStatus.approved ||
            existing.status == WorkerVerificationStatus.rejected)) {
      nextStatus = WorkerVerificationStatus.pending;
      nextReason = null;
    } else {
      nextStatus = existing.status;
      nextReason = existing.statusReason;
    }

    final WorkerProfileModel saved = WorkerProfileModel(
      id: existing?.id ?? 'w1',
      userId: existing?.userId ?? (currentUserId ?? 'u1'),
      fullName: input.fullName,
      mobileNumber: input.mobileNumber,
      primarySkill: input.primarySkill,
      additionalSkills: input.additionalSkills,
      workingType: input.workingType,
      description: input.description,
      expectedDailySalaryPaise: input.expectedDailySalaryPaise,
      workLocation: input.workLocation,
      profilePhotoPath: input.profilePhotoPath,
      yearsExperience: input.yearsExperience,
      isAvailable: input.isAvailable,
      status: nextStatus,
      statusReason: nextReason,
      createdAt: existing?.createdAt ?? DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 2),
    );
    _profile = saved;
    return saved;
  }

  @override
  Future<WorkerProfileModel> setAvailability({
    required bool isAvailable,
  }) async {
    availabilityCalls++;
    await _wait();
    if (availabilityError != null) throw availabilityError!;
    final WorkerProfileModel? current = _profile;
    if (current == null) {
      throw StateError('No worker profile to update.');
    }
    final WorkerProfileModel updated = current.copyWith(
      isAvailable: isAvailable,
    );
    _profile = updated;
    return updated;
  }

  @override
  Future<List<WorkerProfileModel>> listProfiles({
    Set<WorkerVerificationStatus>? statuses,
  }) async {
    await _wait();
    if (listError != null) throw listError!;
    final List<WorkerProfileModel> all = <WorkerProfileModel>[
      ...pendingWorkers,
      ...approvedWorkers,
    ];
    if (statuses == null) return all;
    return all
        .where((WorkerProfileModel w) => statuses.contains(w.status))
        .toList(growable: false);
  }

  @override
  Future<WorkerProfileModel> setWorkerStatus({
    required String workerId,
    required WorkerAdminAction action,
    String? reason,
  }) async {
    moderationCalls.add((workerId: workerId, action: action, reason: reason));
    await _wait();
    if (moderationError != null) throw moderationError!;
    if (isAdmin &&
        !adminPermissions.contains(AdminPermissions.verificationReview)) {
      throw const PermissionDeniedException(
        message: 'You do not have permission to review worker verification.',
      );
    }
    final List<WorkerProfileModel> all = <WorkerProfileModel>[
      ...pendingWorkers,
      ...approvedWorkers,
    ];
    final WorkerProfileModel worker = all.firstWhere(
      (WorkerProfileModel w) => w.id == workerId,
    );
    final WorkerVerificationStatus oldStatus = worker.status;
    final WorkerVerificationStatus next = action.targetStatus;
    final WorkerProfileModel updated = worker.copyWith(
      status: next,
      statusReason: action == WorkerAdminAction.approve ? null : reason,
    );
    pendingWorkers = pendingWorkers
        .where((WorkerProfileModel w) => w.id != workerId)
        .toList();
    approvedWorkers = approvedWorkers
        .where((WorkerProfileModel w) => w.id != workerId)
        .toList();
    if (next == WorkerVerificationStatus.approved) {
      approvedWorkers.add(updated);
    } else if (next == WorkerVerificationStatus.pending) {
      pendingWorkers.add(updated);
    }
    if (isAdmin) {
      final String actionWire = switch (action) {
        WorkerAdminAction.approve => 'approve',
        WorkerAdminAction.reject => 'reject',
        WorkerAdminAction.suspend => 'suspend',
      };
      _recordAdminAudit(
        action: 'worker.verification.$actionWire',
        targetType: 'worker_profile',
        targetId: workerId,
        reason: action == WorkerAdminAction.approve ? null : reason,
        metadata: <String, dynamic>{
          'from_status': oldStatus.dbValue,
          'to_status': next.dbValue,
        },
      );
    }
    return updated;
  }

  @override
  Future<PublicWorkerSearchResult> searchPublicWorkers({
    String? skill,
    String? locationQuery,
    int? minSalaryPaise,
    int? maxSalaryPaise,
    int page = 0,
    int pageSize = 10,
  }) async {
    publicSearchCalls++;
    publicSearchRequests.add((
      skill: skill,
      locationQuery: locationQuery,
      minSalaryPaise: minSalaryPaise,
      maxSalaryPaise: maxSalaryPaise,
      page: page,
      pageSize: pageSize,
    ));
    await _wait();
    if (publicSearchError != null) throw publicSearchError!;

    final String normalizedSkill = skill?.trim() ?? '';
    final String normalizedLocation = locationQuery?.trim().toLowerCase() ?? '';
    final List<PublicWorkerProfileModel> filtered = publicWorkers
        .where((PublicWorkerProfileModel worker) {
          if (normalizedSkill.isNotEmpty &&
              worker.primarySkill != normalizedSkill &&
              !worker.additionalSkills.contains(normalizedSkill)) {
            return false;
          }
          if (normalizedLocation.isNotEmpty &&
              !worker.workLocation.toLowerCase().contains(normalizedLocation)) {
            return false;
          }
          if (minSalaryPaise != null &&
              worker.expectedDailySalaryPaise < minSalaryPaise) {
            return false;
          }
          if (maxSalaryPaise != null &&
              worker.expectedDailySalaryPaise > maxSalaryPaise) {
            return false;
          }
          return true;
        })
        .toList(growable: false);

    final int start = page * pageSize;
    if (start >= filtered.length || pageSize <= 0) {
      return PublicWorkerSearchResult.empty;
    }
    final int end = start + pageSize < filtered.length
        ? start + pageSize
        : filtered.length;
    return PublicWorkerSearchResult(
      workers: filtered.sublist(start, end),
      hasMore: end < filtered.length,
    );
  }

  @override
  Future<PublicWorkerProfileModel?> getPublicWorker(String id) async {
    publicProfileCalls++;
    lastPublicProfileId = id;
    await _wait();
    if (publicProfileError != null) throw publicProfileError!;
    for (final PublicWorkerProfileModel worker in publicWorkers) {
      if (worker.id == id) return worker;
    }
    return null;
  }

  String _nextBookingId() {
    int index = bookings.length + 1;
    while (bookings.any((WorkBookingModel b) => b.id == 'b$index')) {
      index++;
    }
    return 'b$index';
  }

  WorkPaymentModel _paymentFromBooking(WorkBookingModel booking) {
    return fakePayment(
      id: 'p_${booking.id}',
      bookingId: booking.id,
      customerId: booking.customerId,
      workerUserId: booking.workerUserId,
      amountPaise: booking.estimatedTotalPaise,
      paymentMethod: booking.paymentMethod,
    );
  }

  @override
  Future<WorkBookingModel> createBooking(WorkBookingInput input) async {
    createBookingCalls++;
    lastBookingInput = input;
    await _wait();
    if (createBookingError != null) throw createBookingError!;
    if (currentUserId == null) {
      throw const AuthFailureException(
        'Sign in again before creating a booking.',
      );
    }
    PublicWorkerProfileModel? worker;
    for (final PublicWorkerProfileModel item in publicWorkers) {
      if (item.id == input.workerProfileId) {
        worker = item;
        break;
      }
    }
    if (worker == null || !worker.isPubliclyAvailable) {
      throw const ValidationFailureException(
        'This worker is not currently available for booking.',
      );
    }
    final DateTime now = DateTime.utc(2026, 1, 2);
    final WorkBookingModel booking = WorkBookingModel(
      id: _nextBookingId(),
      customerId: currentUserId!,
      customerName: 'Test Customer',
      workerProfileId: worker.id,
      workerUserId: 'worker_user_${worker.id}',
      workerName: worker.fullName,
      workerPrimarySkill: worker.primarySkill,
      workDescription: input.workDescription,
      workLocation: input.workLocation,
      workDate: input.workDate,
      numberOfDays: input.numberOfDays,
      contactNumber: input.contactNumber,
      additionalInstructions: input.additionalInstructions,
      paymentMethod: input.paymentMethod,
      dailySalaryPaise: worker.expectedDailySalaryPaise,
      estimatedTotalPaise: worker.expectedDailySalaryPaise * input.numberOfDays,
      status: WorkerBookingStatus.pending,
      statusReason: null,
      createdAt: now,
      updatedAt: now,
    );
    bookings.add(booking);
    payments.add(_paymentFromBooking(booking));
    return booking;
  }

  @override
  Future<WorkBookingModel?> getBooking(String id) async {
    getBookingCalls++;
    lastBookingId = id;
    await _wait();
    if (bookingError != null) throw bookingError!;
    if (currentUserId == null) return null;
    WorkBookingModel? found;
    for (final WorkBookingModel booking in bookings) {
      if (booking.id == id) {
        found = booking;
        break;
      }
    }
    if (found == null) return null;
    if (found.isPhase3) {
      _expireForWorker(found.workerProfileId);
      WorkBookingModel? current;
      for (final WorkBookingModel booking in bookings) {
        if (booking.id == id) {
          current = booking;
          break;
        }
      }
      if (current == null) return null;
      if (!current.isParticipant(currentUserId) &&
          !(isAdmin && current.isPhase3)) {
        return null;
      }
      return _projectPhase3(current);
    }
    return found.isParticipant(currentUserId) ? found : null;
  }

  @override
  Future<List<WorkBookingListItem>> listMyBookings() async {
    listMyBookingsCalls++;
    await _wait();
    if (myBookingsError != null) throw myBookingsError!;
    return _listBookingsFor((String? userId, WorkBookingModel booking) {
      return booking.isCustomer(userId);
    });
  }

  @override
  Future<List<WorkBookingListItem>> listMyWorkRequests() async {
    listMyWorkRequestsCalls++;
    await _wait();
    if (myWorkRequestsError != null) throw myWorkRequestsError!;
    return _listBookingsFor((String? userId, WorkBookingModel booking) {
      return booking.isWorker(userId);
    });
  }

  List<WorkBookingListItem> _listBookingsFor(
    bool Function(String? userId, WorkBookingModel booking) belongsToRole,
  ) {
    if (currentUserId == null) return const <WorkBookingListItem>[];
    final List<WorkBookingModel> visible = bookings
        .where(
          (WorkBookingModel booking) => belongsToRole(currentUserId, booking),
        )
        .toList();
    visible.sort((WorkBookingModel a, WorkBookingModel b) {
      final int byCreated = b.createdAt.compareTo(a.createdAt);
      if (byCreated != 0) return byCreated;
      return a.id.compareTo(b.id);
    });
    return visible
        .map((WorkBookingModel booking) {
          final int paymentIndex = payments.indexWhere(
            (WorkPaymentModel payment) => payment.bookingId == booking.id,
          );
          WorkPaymentModel? payment;
          if (paymentIndex >= 0) {
            payment = payments[paymentIndex];
          } else if (autoCreatePayments && !booking.isPhase3) {
            payment = _paymentFromBooking(booking);
            payments.add(payment);
          }
          return WorkBookingListItem(
            booking: booking.isPhase3 ? _projectPhase3(booking) : booking,
            payment: payment,
          );
        })
        .toList(growable: false);
  }

  @override
  Future<WorkBookingModel> updateBookingStatus({
    required String bookingId,
    required WorkerBookingAction action,
    String? reason,
  }) async {
    updateBookingStatusCalls++;
    lastBookingId = bookingId;
    bookingStatusCalls.add((
      bookingId: bookingId,
      action: action,
      reason: reason,
    ));
    await _wait();
    if (bookingStatusError != null) throw bookingStatusError!;
    if (currentUserId == null) {
      throw const AuthFailureException('Sign in again before updating.');
    }
    if (action.requiresReason) {
      final String trimmed = reason?.trim() ?? '';
      if (trimmed.isEmpty) {
        throw const ValidationFailureException(
          'Enter a reason for rejecting this request.',
        );
      }
      if (trimmed.length > 500) {
        throw const ValidationFailureException(
          'Use 500 characters or fewer for the reason.',
        );
      }
    }
    final int index = bookings.indexWhere(
      (WorkBookingModel b) => b.id == bookingId,
    );
    if (index < 0) {
      throw const NotFoundException('That record could not be found.');
    }
    final WorkBookingModel current = bookings[index];
    if (!current.isParticipant(currentUserId)) {
      throw const PermissionDeniedException();
    }
    if (current.isCustomer(currentUserId)) {
      if (!(current.status == WorkerBookingStatus.pending &&
          action == WorkerBookingAction.cancel)) {
        throw const ValidationFailureException(
          'Customer can only cancel a pending booking.',
        );
      }
    } else if (current.isWorker(currentUserId)) {
      final bool allowed =
          ((current.status == WorkerBookingStatus.pending &&
              (action == WorkerBookingAction.accept ||
                  action == WorkerBookingAction.reject)) ||
          (current.status == WorkerBookingStatus.accepted &&
              action == WorkerBookingAction.start) ||
          (current.status == WorkerBookingStatus.inProgress &&
              action == WorkerBookingAction.complete));
      if (!allowed) {
        throw const ValidationFailureException(
          'Invalid booking status transition.',
        );
      }
    }
    final WorkBookingModel updated = current.copyWith(
      status: action.targetStatus,
      statusReason: action.requiresReason ? reason!.trim() : null,
      updatedAt: DateTime.utc(2026, 1, 3),
    );
    bookings[index] = updated;
    return updated;
  }

  @override
  Future<WorkPaymentModel?> getPayment(String bookingId) async {
    getPaymentCalls++;
    lastPaymentBookingId = bookingId;
    await _wait();
    if (paymentError != null) throw paymentError!;
    if (currentUserId == null) return null;

    final int existingIndex = payments.indexWhere(
      (WorkPaymentModel p) => p.bookingId == bookingId,
    );
    if (existingIndex >= 0) {
      final WorkPaymentModel payment = payments[existingIndex];
      return payment.isParticipant(currentUserId) ? payment : null;
    }
    if (!autoCreatePayments) return null;

    final int bookingIndex = bookings.indexWhere(
      (WorkBookingModel b) => b.id == bookingId,
    );
    if (bookingIndex < 0) return null;
    final WorkBookingModel booking = bookings[bookingIndex];
    if (!booking.isParticipant(currentUserId)) return null;
    final WorkPaymentModel derived = _paymentFromBooking(booking);
    payments.add(derived);
    return derived;
  }

  @override
  Future<WorkPaymentModel> markPaymentReceived({
    required String bookingId,
    String? confirmationDetails,
  }) async {
    markPaymentReceivedCalls++;
    lastPaymentBookingId = bookingId;
    lastConfirmationDetails = confirmationDetails;
    await _wait();
    if (paymentUpdateError != null) throw paymentUpdateError!;
    if (currentUserId == null) {
      throw const AuthFailureException(
        'Sign in again before updating this payment.',
      );
    }
    final String details = confirmationDetails?.trim() ?? '';
    if (details.length > 500) {
      throw const ValidationFailureException(
        'Use 500 characters or fewer for the payment note.',
      );
    }

    int index = payments.indexWhere(
      (WorkPaymentModel p) => p.bookingId == bookingId,
    );
    if (index < 0 && autoCreatePayments) {
      final int bookingIndex = bookings.indexWhere(
        (WorkBookingModel b) => b.id == bookingId,
      );
      if (bookingIndex >= 0) {
        payments.add(_paymentFromBooking(bookings[bookingIndex]));
        index = payments.length - 1;
      }
    }
    if (index < 0) {
      throw const NotFoundException(
        'Payment record could not be found or cannot be updated.',
      );
    }
    final WorkPaymentModel current = payments[index];
    if (current.workerUserId != currentUserId) {
      throw const PermissionDeniedException();
    }
    if (current.status == WorkerPaymentStatus.received) {
      throw const ValidationFailureException(
        'Payment is already marked as received.',
      );
    }
    if (current.status != WorkerPaymentStatus.pending) {
      throw const ValidationFailureException(
        'Payment can only move from PENDING to RECEIVED.',
      );
    }

    final DateTime now = DateTime.utc(2026, 1, 4, 10, 30);
    final WorkPaymentModel updated = current.copyWith(
      status: WorkerPaymentStatus.received,
      receivedAt: now,
      receivedBy: currentUserId,
      confirmationDetails: details.isEmpty ? null : details,
      updatedAt: now,
    );
    payments[index] = updated;
    return updated;
  }

  @override
  Future<List<WorkCategoryModel>> listWorkCategories({
    bool activeOnly = true,
  }) async {
    listCategoriesCalls++;
    await _wait();
    if (categoryError != null) throw categoryError!;
    final List<WorkCategoryModel> rows = categories
        .where((WorkCategoryModel c) => !activeOnly || c.active)
        .toList();
    rows.sort((WorkCategoryModel a, WorkCategoryModel b) {
      final int byOrder = a.ordering.compareTo(b.ordering);
      if (byOrder != 0) return byOrder;
      return a.displayName.compareTo(b.displayName);
    });
    return rows;
  }

  @override
  Future<WorkCategoryModel> createWorkCategory(WorkCategoryInput input) async {
    createCategoryCalls++;
    lastCategoryInput = input;
    await _wait();
    if (categoryError != null) throw categoryError!;
    if (currentUserId == null) {
      throw const AuthFailureException(
        'Sign in as an administrator to manage categories.',
      );
    }
    if (isAdmin &&
        !adminPermissions.contains(AdminPermissions.categoryManage)) {
      throw const PermissionDeniedException(
        message: 'You do not have permission to manage Work Hire categories.',
      );
    }
    _validateCategory(input);
    if (categories.any((WorkCategoryModel c) => c.slug == input.slug.trim())) {
      throw const ValidationFailureException(
        'A category with this slug already exists.',
      );
    }
    final DateTime now = DateTime.utc(2026, 1, 2);
    final WorkCategoryModel created = WorkCategoryModel(
      id: _nextId('c', categories.map((WorkCategoryModel c) => c.id)),
      slug: input.slug.trim().toLowerCase(),
      displayName: input.displayName.trim(),
      description: _emptyToNull(input.description),
      active: input.active,
      ordering: input.ordering,
      createdAt: now,
      updatedAt: now,
    );
    categories.add(created);
    if (isAdmin) {
      _recordAdminAudit(
        action: 'category.create',
        targetType: 'work_category',
        targetId: created.id,
        reason: created.displayName,
        metadata: <String, dynamic>{
          'slug': created.slug,
          'active': created.active,
        },
      );
    }
    return created;
  }

  @override
  Future<WorkCategoryModel> updateWorkCategory(
    String categoryId,
    WorkCategoryInput input,
  ) async {
    updateCategoryCalls++;
    lastCategoryInput = input;
    await _wait();
    if (categoryError != null) throw categoryError!;
    if (currentUserId == null) {
      throw const AuthFailureException(
        'Sign in as an administrator to manage categories.',
      );
    }
    if (isAdmin &&
        !adminPermissions.contains(AdminPermissions.categoryManage)) {
      throw const PermissionDeniedException(
        message: 'You do not have permission to manage Work Hire categories.',
      );
    }
    _validateCategory(input);
    final int index = categories.indexWhere(
      (WorkCategoryModel c) => c.id == categoryId,
    );
    if (index < 0) {
      throw const NotFoundException('That category could not be found.');
    }
    final bool wasActive = categories[index].active;
    final DateTime now = DateTime.utc(2026, 1, 3);
    final WorkCategoryModel updated = categories[index].copyWith(
      slug: input.slug.trim().toLowerCase(),
      displayName: input.displayName.trim(),
      description: _emptyToNull(input.description),
      active: input.active,
      ordering: input.ordering,
      updatedAt: now,
    );
    categories[index] = updated;
    if (isAdmin) {
      _recordAdminAudit(
        action: 'category.update',
        targetType: 'work_category',
        targetId: updated.id,
        reason: updated.displayName,
        metadata: <String, dynamic>{
          'slug': updated.slug,
          'was_active': wasActive,
          'active': updated.active,
        },
      );
    }
    return updated;
  }

  @override
  Future<List<WorkerServiceModel>> listMyWorkerServices() async {
    listMyServicesCalls++;
    await _wait();
    if (serviceError != null) throw serviceError!;
    _requireFakeWorkerAuth('Sign in again to manage your worker services.');
    return List<WorkerServiceModel>.of(myServices);
  }

  @override
  Future<WorkerServiceModel> createMyWorkerService(
    WorkerServiceInput input,
  ) async {
    saveServiceCalls++;
    lastServiceInput = input;
    await _wait();
    if (serviceError != null) throw serviceError!;
    _requireFakeWorkerAuth('Sign in again to manage your worker services.');
    _validateService(input);
    final DateTime now = DateTime.utc(2026, 1, 2);
    final WorkerServiceModel created = WorkerServiceModel(
      id: _nextId('s', myServices.map((WorkerServiceModel s) => s.id)),
      workerId: _profile?.id ?? 'w1',
      categoryId: input.categoryId,
      categoryName: _categoryName(input.categoryId),
      title: input.title.trim(),
      scopeDescription: input.scopeDescription.trim(),
      pricePaise: input.pricePaise,
      currency: 'INR',
      durationMinutes: input.durationMinutes,
      active: input.active,
      createdAt: now,
      updatedAt: now,
    );
    myServices.add(created);
    return created;
  }

  @override
  Future<WorkerServiceModel> updateMyWorkerService(
    String serviceId,
    WorkerServiceInput input,
  ) async {
    saveServiceCalls++;
    lastServiceId = serviceId;
    lastServiceInput = input;
    await _wait();
    if (serviceError != null) throw serviceError!;
    _requireFakeWorkerAuth('Sign in again to manage your worker services.');
    _validateService(input);
    final int index = myServices.indexWhere(
      (WorkerServiceModel s) => s.id == serviceId,
    );
    if (index < 0) {
      throw const NotFoundException('That service could not be found.');
    }
    final DateTime now = DateTime.utc(2026, 1, 3);
    final WorkerServiceModel updated = myServices[index].copyWith(
      categoryId: input.categoryId,
      categoryName: _categoryName(input.categoryId),
      title: input.title.trim(),
      scopeDescription: input.scopeDescription.trim(),
      pricePaise: input.pricePaise,
      durationMinutes: input.durationMinutes,
      active: input.active,
      updatedAt: now,
    );
    myServices[index] = updated;
    return updated;
  }

  @override
  Future<List<WorkerSlotModel>> listMyWorkerSlots() async {
    listMySlotsCalls++;
    await _wait();
    if (slotError != null) throw slotError!;
    _requireFakeWorkerAuth('Sign in again to manage your worker services.');
    final List<WorkerSlotModel> rows = List<WorkerSlotModel>.of(mySlots);
    rows.sort((WorkerSlotModel a, WorkerSlotModel b) {
      return a.startsAt.compareTo(b.startsAt);
    });
    return rows;
  }

  @override
  Future<WorkerSlotModel> createMyWorkerSlot(WorkerSlotInput input) async {
    createSlotCalls++;
    lastSlotInput = input;
    await _wait();
    if (slotError != null) throw slotError!;
    _requireFakeWorkerAuth('Sign in again to manage your worker services.');
    final String? futureError = WorkerSlotInput.validateFuture(input.startsAt);
    if (futureError != null) throw ValidationFailureException(futureError);
    final String? rangeError = WorkerSlotInput.validateRange(
      input.startsAt,
      input.endsAt,
    );
    if (rangeError != null) throw ValidationFailureException(rangeError);
    final String workerId = _profile?.id ?? 'w1';
    final bool overlaps = mySlots.any(
      (WorkerSlotModel s) =>
          s.workerId == workerId &&
          s.active &&
          s.startsAt.isBefore(input.endsAt) &&
          s.endsAt.isAfter(input.startsAt),
    );
    if (overlaps) {
      throw const ValidationFailureException(
        'This slot overlaps another active slot.',
      );
    }
    final DateTime now = DateTime.now().toUtc();
    final WorkerSlotModel created = WorkerSlotModel(
      id: _nextId('sl', mySlots.map((WorkerSlotModel s) => s.id)),
      workerId: workerId,
      startsAt: input.startsAt.toUtc(),
      endsAt: input.endsAt.toUtc(),
      active: true,
      reservationState: 'UNRESERVED',
      version: 1,
      createdAt: now,
      updatedAt: now,
    );
    mySlots.add(created);
    return created;
  }

  @override
  Future<WorkerSlotModel> deactivateMyWorkerSlot(String slotId) async {
    deactivateSlotCalls++;
    lastSlotId = slotId;
    await _wait();
    if (slotError != null) throw slotError!;
    _requireFakeWorkerAuth('Sign in again to manage your worker services.');
    final int index = mySlots.indexWhere((WorkerSlotModel s) => s.id == slotId);
    if (index < 0) {
      throw const NotFoundException('That slot could not be found.');
    }
    final WorkerSlotModel current = mySlots[index];
    if (!current.active) {
      throw const ValidationFailureException(
        'Only an available slot can be deactivated.',
      );
    }
    if (!current.startsAt.isAfter(DateTime.now().toUtc())) {
      throw const ValidationFailureException(
        'Only future slots can be deactivated.',
      );
    }
    if (current.isReserved) {
      throw const ValidationFailureException(
        'This slot is reserved and cannot be deactivated.',
      );
    }
    final WorkerSlotModel updated = current.copyWith(
      active: false,
      version: current.version + 1,
      updatedAt: DateTime.now().toUtc(),
    );
    mySlots[index] = updated;
    return updated;
  }

  @override
  Future<List<WorkerServiceModel>> listPublicWorkerServices(
    String workerId,
  ) async {
    listPublicServicesCalls++;
    lastPublicServicesWorkerId = workerId;
    await _wait();
    if (publicServiceError != null) throw publicServiceError!;
    return publicServices
        .where((WorkerServiceModel s) => s.workerId == workerId && s.active)
        .toList(growable: false);
  }

  @override
  Future<List<WorkerSlotModel>> listPublicWorkerSlots(String workerId) async {
    listPublicSlotsCalls++;
    lastPublicSlotsWorkerId = workerId;
    await _wait();
    if (publicSlotError != null) throw publicSlotError!;
    final DateTime now = DateTime.now().toUtc();
    final List<WorkerSlotModel> rows = publicSlots
        .where(
          (WorkerSlotModel s) =>
              s.workerId == workerId &&
              s.active &&
              !s.isReserved &&
              s.startsAt.isAfter(now),
        )
        .toList();
    rows.sort((WorkerSlotModel a, WorkerSlotModel b) {
      return a.startsAt.compareTo(b.startsAt);
    });
    return rows;
  }

  void _requireFakeWorkerAuth(String message) {
    if (currentUserId == null) {
      throw AuthFailureException(message);
    }
  }

  void _validateCategory(WorkCategoryInput input) {
    for (final String? message in <String?>[
      WorkCategoryInput.validateSlug(input.slug),
      WorkCategoryInput.validateDisplayName(input.displayName),
      WorkCategoryInput.validateDescription(input.description),
      WorkCategoryInput.validateOrdering(input.ordering),
    ]) {
      if (message != null) throw ValidationFailureException(message);
    }
  }

  void _validateService(WorkerServiceInput input) {
    for (final String? message in <String?>[
      WorkerServiceInput.validateTitle(input.title),
      WorkerServiceInput.validateScope(input.scopeDescription),
      WorkerServiceInput.validatePricePaise(input.pricePaise),
      WorkerServiceInput.validateDurationMinutes(input.durationMinutes),
    ]) {
      if (message != null) throw ValidationFailureException(message);
    }
  }

  String? _emptyToNull(String? value) {
    final String trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  String? _categoryName(String? categoryId) {
    if (categoryId == null) return null;
    for (final WorkCategoryModel category in categories) {
      if (category.id == categoryId) return category.displayName;
    }
    return null;
  }

  String _nextId(String prefix, Iterable<String> existingIds) {
    final Set<String> taken = existingIds.toSet();
    int index = taken.length + 1;
    while (taken.contains('$prefix$index')) {
      index++;
    }
    return '$prefix$index';
  }

  // -------------------------------------------------------------------------
  // Phase 3 booking engine (mirrors supabase/manual/work_hire_phase3_setup.sql)
  // -------------------------------------------------------------------------

  static const String _phase3PolicyVersion = 'mvp-test-v1';
  static const String _phase3CancellationTerms =
      'Test policy mvp-test-v1: full refund of the captured advance for '
      'eligible pre-service cancellation, worker rejection or timeout, hold '
      'expiry, or late capture. After work starts, support review is required. '
      'Payouts are disabled.';

  static const Set<String> _terminalStatuses = <String>{
    'COMPLETED',
    'CANCELLED',
    'EXPIRED',
    'REJECTED',
  };

  String _requirePhase3Uid() {
    final String? uid = currentUserId;
    if (uid == null) {
      throw const PermissionDeniedException(message: 'You must be signed in.');
    }
    return uid;
  }

  String _fakeUuid() {
    final String hex = (++_uuidSeq).toRadixString(16).padLeft(12, '0');
    return '00000000-0000-4000-8000-$hex';
  }

  int _advancePaiseFor(int total) {
    final int raw = ((total * 20) + 50) ~/ 100;
    final int atLeastOne = raw < 1 ? 1 : raw;
    return atLeastOne > total ? total : atLeastOne;
  }

  int _commissionPaiseFor(int total) => ((total * 1000) + 5000) ~/ 10000;

  WorkBookingModel? _findBooking(String id) {
    for (final WorkBookingModel booking in bookings) {
      if (booking.id == id) return booking;
    }
    return null;
  }

  WorkBookingModel _mutateBooking(
    String id,
    WorkBookingModel Function(WorkBookingModel) update,
  ) {
    final int index = bookings.indexWhere((WorkBookingModel b) => b.id == id);
    if (index < 0) throw const NotFoundException('Booking not found.');
    final WorkBookingModel next = update(bookings[index]);
    bookings[index] = next;
    return next;
  }

  _FakeWorkerView? _findWorkerView(String workerId) {
    PublicWorkerProfileModel? pub;
    for (final PublicWorkerProfileModel item in publicWorkers) {
      if (item.id == workerId) {
        pub = item;
        break;
      }
    }
    WorkerProfileModel? wp;
    for (final WorkerProfileModel item in approvedWorkers) {
      if (item.id == workerId) {
        wp = item;
        break;
      }
    }
    if (wp == null) {
      for (final WorkerProfileModel item in pendingWorkers) {
        if (item.id == workerId) {
          wp = item;
          break;
        }
      }
    }
    if (wp == null && _profile != null && _profile!.id == workerId) {
      wp = _profile;
    }
    if (pub == null && wp == null) return null;
    if (pub != null) {
      return _FakeWorkerView(
        id: pub.id,
        userId: wp?.userId ?? 'worker_user_${pub.id}',
        fullName: pub.fullName,
        primarySkill: pub.primarySkill,
        workLocation: pub.workLocation,
        approved: pub.status == WorkerVerificationStatus.approved,
        available: pub.isAvailable,
      );
    }
    final WorkerProfileModel profile = wp!;
    return _FakeWorkerView(
      id: profile.id,
      userId: profile.userId,
      fullName: profile.fullName,
      primarySkill: profile.primarySkill,
      workLocation: profile.workLocation,
      approved: profile.status == WorkerVerificationStatus.approved,
      available: profile.isAvailable,
    );
  }

  WorkerServiceModel? _findActiveServiceForWorker(
    String serviceId,
    String workerId,
  ) {
    for (final WorkerServiceModel service in <WorkerServiceModel>[
      ...publicServices,
      ...myServices,
    ]) {
      if (service.id == serviceId &&
          service.workerId == workerId &&
          service.active) {
        return service;
      }
    }
    return null;
  }

  WorkerSlotModel? _findSlotForWorker(String slotId, String workerId) {
    for (final WorkerSlotModel slot in <WorkerSlotModel>[
      ...publicSlots,
      ...mySlots,
    ]) {
      if (slot.id == slotId && slot.workerId == workerId) return slot;
    }
    return null;
  }

  WorkerSlotModel? _findSlotById(String slotId) {
    for (final WorkerSlotModel slot in <WorkerSlotModel>[
      ...publicSlots,
      ...mySlots,
    ]) {
      if (slot.id == slotId) return slot;
    }
    return null;
  }

  void _setSlotReservationState(String slotId, String state) {
    final DateTime now = _now();
    for (int i = 0; i < publicSlots.length; i++) {
      final WorkerSlotModel slot = publicSlots[i];
      if (slot.id == slotId) {
        publicSlots[i] = slot.copyWith(
          reservationState: state,
          version: slot.version + 1,
          updatedAt: now,
        );
      }
    }
    for (int i = 0; i < mySlots.length; i++) {
      final WorkerSlotModel slot = mySlots[i];
      if (slot.id == slotId) {
        mySlots[i] = slot.copyWith(
          reservationState: state,
          version: slot.version + 1,
          updatedAt: now,
        );
      }
    }
  }

  bool _hasReservationOverlap(String workerId, WorkerSlotModel slot) {
    for (final _FakeReservation reservation in _reservations.values) {
      if (reservation.workerId == workerId &&
          reservation.startsAt.isBefore(slot.endsAt) &&
          reservation.endsAt.isAfter(slot.startsAt)) {
        return true;
      }
    }
    return false;
  }

  void _releaseReservation(String bookingId, String workerId, String? slotId) {
    _reservations.remove(bookingId);
    if (slotId == null) return;
    final bool stillReserved = _reservations.values.any(
      (_FakeReservation r) => r.slotId == slotId,
    );
    if (stillReserved) return;
    final WorkerSlotModel? slot = _findSlotById(slotId);
    if (slot != null && slot.reservationState == 'RESERVED') {
      _setSlotReservationState(slotId, 'UNRESERVED');
    }
  }

  void _recordHistory({
    required String bookingId,
    required String? fromStatus,
    required String toStatus,
    required String actorType,
    required String? actorId,
    required String reasonCode,
    String? reason,
  }) {
    final String trimmedReason = reason?.trim() ?? '';
    _timelines
        .putIfAbsent(bookingId, () => <BookingTimelineEntry>[])
        .add(
          BookingTimelineEntry(
            id: ++_historySeq,
            fromStatus: fromStatus,
            toStatus: toStatus,
            actorType: actorType,
            actorId: actorId,
            reasonCode: reasonCode,
            reason: trimmedReason.isEmpty ? null : trimmedReason,
            createdAt: _now(),
          ),
        );
  }

  void _notify({
    required String? userId,
    required String? bookingId,
    required String templateKey,
    required String dedupKey,
    required Map<String, dynamic> payload,
  }) {
    if (userId == null || userId.isEmpty) return;
    if (!_notificationDedupKeys.add(dedupKey)) return;
    notifications.add(
      FakeNotification(
        userId: userId,
        bookingId: bookingId,
        templateKey: templateKey,
        dedupKey: dedupKey,
        payload: Map<String, dynamic>.unmodifiable(payload),
      ),
    );
  }

  List<BookingObligationModel> _obligationsOf(String bookingId) =>
      _obligations.putIfAbsent(bookingId, () => <BookingObligationModel>[]);

  BookingObligationModel? _findObligation(String bookingId, String purpose) {
    for (final BookingObligationModel obligation
        in _obligations[bookingId] ?? const <BookingObligationModel>[]) {
      if (obligation.purpose == purpose) return obligation;
    }
    return null;
  }

  void _replaceObligation(String bookingId, BookingObligationModel updated) {
    final List<BookingObligationModel> list = _obligationsOf(bookingId);
    final int index = list.indexWhere(
      (BookingObligationModel o) => o.id == updated.id,
    );
    if (index >= 0) list[index] = updated;
  }

  List<BookingAttemptModel> _attemptsOf(String bookingId) =>
      _attempts.putIfAbsent(bookingId, () => <BookingAttemptModel>[]);

  void _replaceAttempt(String bookingId, BookingAttemptModel updated) {
    final List<BookingAttemptModel> list = _attemptsOf(bookingId);
    final int index = list.indexWhere(
      (BookingAttemptModel a) => a.id == updated.id,
    );
    if (index >= 0) list[index] = updated;
  }

  BookingRefundModel? _obligateRefund({
    required String bookingId,
    required int amountPaise,
    required String reason,
    required String dedupKey,
    String status = 'REQUESTED',
    String provider = '',
    String? requestedBy,
  }) {
    if (amountPaise <= 0) return null;
    if (!_refundDedupKeys.add(dedupKey)) return null;
    final DateTime now = _now();
    final BookingRefundModel created = BookingRefundModel(
      id: 'r${++_refundSeq}',
      amountPaise: amountPaise,
      reason: reason,
      status: status,
      provider: provider,
      requestedBy: requestedBy,
      createdAt: now,
      updatedAt: now,
    );
    _refunds.putIfAbsent(bookingId, () => <BookingRefundModel>[]).add(created);
    final BookingObligationModel? advance = _findObligation(
      bookingId,
      'ADVANCE',
    );
    if (advance != null && advance.status == 'CAPTURED') {
      _replaceObligation(
        bookingId,
        advance.copyWith(status: 'REFUND_PENDING', updatedAt: now),
      );
    }
    return created;
  }

  void _cancelBookingLocked({
    required String bookingId,
    required String newStatus,
    required String reasonCode,
    required String? reasonText,
    required String actorType,
    required String? actorId,
  }) {
    final WorkBookingModel? booking = _findBooking(bookingId);
    if (booking == null) throw const NotFoundException('Booking not found.');
    final DateTime now = _now();
    String reason = reasonText?.trim() ?? '';
    if (reason.isEmpty) reason = 'Booking cancelled.';
    if (reason.length > 500) reason = reason.substring(0, 500);

    final BookingObligationModel? advance = _findObligation(
      bookingId,
      'ADVANCE',
    );
    if (advance != null && advance.capturedPaise > 0) {
      final int remaining = advance.capturedPaise - advance.netRefundedPaise;
      _obligateRefund(
        bookingId: bookingId,
        amountPaise: remaining > 0 ? remaining : 0,
        reason: reasonCode,
        dedupKey: 'refund:$bookingId:$reasonCode',
      );
    }

    _releaseReservation(bookingId, booking.workerProfileId, booking.slotId);
    _mutateBooking(
      bookingId,
      (WorkBookingModel current) => current.copyWith(
        status: WorkerBookingStatus.fromDb(newStatus),
        statusReason: reason,
        version: current.version + 1,
        updatedAt: now,
      ),
    );
    _recordHistory(
      bookingId: bookingId,
      fromStatus: booking.status.dbValue,
      toStatus: newStatus,
      actorType: actorType,
      actorId: actorId,
      reasonCode: reasonCode,
      reason: reason,
    );
    _notify(
      userId: booking.customerId,
      bookingId: bookingId,
      templateKey: 'booking_cancelled',
      dedupKey: 'notify:$bookingId:cancelled:$reasonCode',
      payload: <String, dynamic>{
        'booking_reference': bookingId,
        'status': newStatus,
        'reason_code': reasonCode,
      },
    );
    _notify(
      userId: booking.workerUserId,
      bookingId: bookingId,
      templateKey: 'booking_cancelled_worker',
      dedupKey: 'notify:$bookingId:cancelled_worker:$reasonCode',
      payload: <String, dynamic>{
        'booking_reference': bookingId,
        'status': newStatus,
        'reason_code': reasonCode,
      },
    );
  }

  bool _expireBookingLocked(String bookingId) {
    final WorkBookingModel? booking = _findBooking(bookingId);
    if (booking == null || !booking.isPhase3) return false;
    final DateTime now = _now();
    if (booking.status == WorkerBookingStatus.pendingAdvance &&
        booking.holdExpiresAt != null &&
        !booking.holdExpiresAt!.isAfter(now)) {
      _cancelBookingLocked(
        bookingId: bookingId,
        newStatus: 'EXPIRED',
        reasonCode: 'ADVANCE_HOLD_EXPIRED',
        reasonText: 'The advance hold expired before payment was confirmed.',
        actorType: 'system',
        actorId: null,
      );
      return true;
    }
    if (booking.status == WorkerBookingStatus.awaitingWorker &&
        booking.acceptanceExpiresAt != null &&
        !booking.acceptanceExpiresAt!.isAfter(now)) {
      _cancelBookingLocked(
        bookingId: bookingId,
        newStatus: 'CANCELLED',
        reasonCode: 'WORKER_ACCEPTANCE_TIMEOUT',
        reasonText: 'The worker did not accept before the acceptance deadline.',
        actorType: 'system',
        actorId: null,
      );
      return true;
    }
    return false;
  }

  int _expireForWorker(String workerId) {
    final DateTime now = _now();
    final List<String> due = bookings
        .where(
          (WorkBookingModel b) =>
              b.isPhase3 &&
              b.workerProfileId == workerId &&
              ((b.status == WorkerBookingStatus.pendingAdvance &&
                      b.holdExpiresAt != null &&
                      !b.holdExpiresAt!.isAfter(now)) ||
                  (b.status == WorkerBookingStatus.awaitingWorker &&
                      b.acceptanceExpiresAt != null &&
                      !b.acceptanceExpiresAt!.isAfter(now))),
        )
        .map((WorkBookingModel b) => b.id)
        .toList();
    int count = 0;
    for (final String id in due) {
      if (_expireBookingLocked(id)) count++;
    }
    final List<_FakeReservation> releases = _reservations.values.where((
      _FakeReservation r,
    ) {
      if (r.workerId != workerId) return false;
      if (!r.endsAt.isAfter(now)) return true;
      final WorkBookingModel? booking = _findBooking(r.bookingId);
      return booking != null &&
          _terminalStatuses.contains(booking.status.dbValue);
    }).toList();
    for (final _FakeReservation r in releases) {
      _releaseReservation(r.bookingId, r.workerId, r.slotId);
    }
    return count;
  }

  WorkBookingModel _projectPhase3(WorkBookingModel raw) {
    final String? uid = currentUserId;
    final bool isCustomer = raw.isCustomer(uid);
    final bool isWorker = raw.isWorker(uid);
    final bool admin = isAdmin && uid != null;
    const Set<WorkerBookingStatus> revealStatuses = <WorkerBookingStatus>{
      WorkerBookingStatus.confirmed,
      WorkerBookingStatus.inProgress,
      WorkerBookingStatus.workDone,
      WorkerBookingStatus.balanceDue,
      WorkerBookingStatus.completed,
      WorkerBookingStatus.disputed,
    };
    final bool revealExact =
        isCustomer ||
        admin ||
        (isWorker && revealStatuses.contains(raw.status));

    List<BookingNextAction> nextActions = const <BookingNextAction>[];
    if (isCustomer && !admin) {
      switch (raw.status) {
        case WorkerBookingStatus.pendingAdvance:
          nextActions = const <BookingNextAction>[
            BookingNextAction.payAdvance,
            BookingNextAction.cancel,
          ];
        case WorkerBookingStatus.awaitingWorker ||
            WorkerBookingStatus.confirmed:
          nextActions = const <BookingNextAction>[BookingNextAction.cancel];
        case WorkerBookingStatus.inProgress:
          nextActions = const <BookingNextAction>[
            BookingNextAction.openDispute,
          ];
        case WorkerBookingStatus.workDone:
          nextActions = const <BookingNextAction>[
            BookingNextAction.confirmWork,
            BookingNextAction.openDispute,
          ];
        case WorkerBookingStatus.balanceDue:
          nextActions = const <BookingNextAction>[
            BookingNextAction.payBalance,
            BookingNextAction.openDispute,
          ];
        default:
          nextActions = const <BookingNextAction>[];
      }
    } else if (isWorker && !admin) {
      switch (raw.status) {
        case WorkerBookingStatus.awaitingWorker:
          nextActions = const <BookingNextAction>[
            BookingNextAction.accept,
            BookingNextAction.reject,
          ];
        case WorkerBookingStatus.confirmed:
          nextActions = const <BookingNextAction>[
            BookingNextAction.start,
            BookingNextAction.openDispute,
          ];
        case WorkerBookingStatus.inProgress:
          nextActions = const <BookingNextAction>[
            BookingNextAction.markWorkDone,
            BookingNextAction.openDispute,
          ];
        case WorkerBookingStatus.workDone || WorkerBookingStatus.balanceDue:
          nextActions = const <BookingNextAction>[
            BookingNextAction.openDispute,
          ];
        default:
          nextActions = const <BookingNextAction>[];
      }
    }

    final List<BookingTimelineEntry> storedTimeline =
        _timelines[raw.id] ?? const <BookingTimelineEntry>[];
    final List<BookingTimelineEntry> timeline = storedTimeline.isNotEmpty
        ? List<BookingTimelineEntry>.unmodifiable(storedTimeline)
        : List<BookingTimelineEntry>.unmodifiable(<BookingTimelineEntry>[
            BookingTimelineEntry(
              id: 0,
              fromStatus: null,
              toStatus: raw.status.dbValue,
              actorType: 'system',
              actorId: null,
              reasonCode: 'CURRENT_STATUS',
              reason: null,
              createdAt: raw.createdAt,
            ),
          ]);

    final List<BookingObligationModel> obligations =
        List<BookingObligationModel>.of(
          _obligations[raw.id] ?? const <BookingObligationModel>[],
        )..sort((BookingObligationModel a, BookingObligationModel b) {
          int rank(String purpose) => purpose == 'ADVANCE' ? 1 : 2;
          return rank(a.purpose).compareTo(rank(b.purpose));
        });
    final List<BookingRefundModel> refunds =
        List<BookingRefundModel>.of(
          _refunds[raw.id] ?? const <BookingRefundModel>[],
        )..sort(
          (BookingRefundModel a, BookingRefundModel b) =>
              b.createdAt.compareTo(a.createdAt),
        );
    final List<BookingAttemptModel> attempts =
        List<BookingAttemptModel>.of(
          _attempts[raw.id] ?? const <BookingAttemptModel>[],
        )..sort(
          (BookingAttemptModel a, BookingAttemptModel b) =>
              b.createdAt.compareTo(a.createdAt),
        );
    final List<_FakeDisputeRecord> disputes =
        _disputes
            .where((_FakeDisputeRecord d) => d.bookingId == raw.id)
            .toList()
          ..sort(
            (_FakeDisputeRecord a, _FakeDisputeRecord b) =>
                b.dispute.createdAt.compareTo(a.dispute.createdAt),
          );
    final BookingDisputeModel? latestDispute = disputes.isEmpty
        ? null
        : disputes.first.dispute;

    final String description = raw.taskNotes ?? raw.workDescription;
    return raw.copyWith(
      workDescription: description,
      contactNumber: revealExact ? raw.contactNumber : '',
      estimatedTotalPaise: raw.totalPaise ?? raw.estimatedTotalPaise,
      serviceAddress: revealExact ? raw.serviceAddress : null,
      privateDetailsVisible: revealExact,
      nextActions: nextActions,
      timeline: timeline,
      obligations: List<BookingObligationModel>.unmodifiable(obligations),
      refunds: List<BookingRefundModel>.unmodifiable(refunds),
      attempts: List<BookingAttemptModel>.unmodifiable(attempts),
      dispute: latestDispute,
    );
  }

  void _validateReserveSql(WorkBookingReserveInput input) {
    if (input.workerId.trim().isEmpty ||
        input.serviceId.trim().isEmpty ||
        input.slotId.trim().isEmpty) {
      throw const ValidationFailureException(
        'Choose a worker, service and time slot.',
      );
    }
    final String requestKey = input.requestKey.trim();
    if (requestKey.length < 8 || requestKey.length > 128) {
      throw const ValidationFailureException(
        'A valid request key is required.',
      );
    }
    final String locality = input.locality.trim();
    if (locality.length < 2 || locality.length > 120) {
      throw const ValidationFailureException(
        'Enter a valid locality (2 to 120 characters).',
      );
    }
    final String address = input.serviceAddress.trim();
    if (address.length < 5 || address.length > 500) {
      throw const ValidationFailureException(
        'Enter the service address (5 to 500 characters).',
      );
    }
    if (!RegExp(r'^[6-9][0-9]{9}$').hasMatch(input.contactNumber)) {
      throw const ValidationFailureException(
        'Enter a valid 10-digit Indian mobile number.',
      );
    }
    final String notes = input.taskNotes?.trim() ?? '';
    if (notes.length > 1000) {
      throw const ValidationFailureException(
        'Task notes cannot exceed 1000 characters.',
      );
    }
    if (input.expectedTotalPaise <= 0) {
      throw const ValidationFailureException(
        'A valid expected quote total is required.',
      );
    }
  }

  @override
  Future<WorkQuoteModel> previewWorkQuote({
    required String workerId,
    required String serviceId,
    required String slotId,
  }) async {
    previewQuoteCalls++;
    lastPreviewWorkerId = workerId;
    lastPreviewServiceId = serviceId;
    lastPreviewSlotId = slotId;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    final String uid = _requirePhase3Uid();
    final String workerKey = workerId.trim();
    final String serviceKey = serviceId.trim();
    final String slotKey = slotId.trim();
    if (workerKey.isEmpty || serviceKey.isEmpty || slotKey.isEmpty) {
      throw const ValidationFailureException(
        'Choose a worker, service and time slot.',
      );
    }
    _expireForWorker(workerKey);
    final DateTime now = _now();

    final _FakeWorkerView? worker = _findWorkerView(workerKey);
    if (worker == null) {
      throw const NotFoundException('Worker profile not found.');
    }
    if (worker.userId == uid) {
      throw const ValidationFailureException('You cannot hire yourself.');
    }
    if (!worker.approved || !worker.available) {
      throw const ValidationFailureException(
        'This worker is not currently available for booking.',
      );
    }
    final WorkerServiceModel? service = _findActiveServiceForWorker(
      serviceKey,
      workerKey,
    );
    if (service == null) {
      throw const NotFoundException('This service is no longer available.');
    }
    final WorkerSlotModel? slot = _findSlotForWorker(slotKey, workerKey);
    if (slot == null) {
      throw const NotFoundException('This time slot no longer exists.');
    }
    if (!slot.active || slot.reservationState != 'UNRESERVED') {
      throw const ConflictException('This time is no longer available.');
    }
    if (!slot.startsAt.isAfter(now.add(const Duration(minutes: 60)))) {
      throw const ValidationFailureException(
        'Choose a slot at least 60 minutes from now.',
      );
    }
    if (slot.endsAt.difference(slot.startsAt) !=
        Duration(minutes: service.durationMinutes)) {
      throw const ValidationFailureException(
        'This service does not match the selected slot duration.',
      );
    }
    if (_hasReservationOverlap(workerKey, slot)) {
      throw const ConflictException('This time is no longer available.');
    }

    final int total = service.pricePaise;
    final int advance = _advancePaiseFor(total);
    final int balance = total - advance;
    final int commission = _commissionPaiseFor(total);
    return WorkQuoteModel(
      workerId: worker.id,
      workerName: worker.fullName,
      workerPrimarySkill: worker.primarySkill,
      serviceId: service.id,
      serviceTitle: service.title,
      serviceScope: service.scopeDescription,
      durationMinutes: service.durationMinutes,
      slotId: slot.id,
      startsAt: slot.startsAt,
      endsAt: slot.endsAt,
      locality: worker.workLocation,
      totalPaise: total,
      advancePaise: advance,
      balancePaise: balance,
      commissionBasisPoints: 1000,
      commissionPaise: commission,
      currency: 'INR',
      policyVersion: _phase3PolicyVersion,
      cancellationTerms: _phase3CancellationTerms,
      holdMinutes: 15,
      acceptanceMinutes: 30,
      minLeadMinutes: 60,
      quotedAt: now,
    );
  }

  @override
  Future<WorkBookingModel> createPhase3Booking(
    WorkBookingReserveInput input,
  ) async {
    createPhase3BookingCalls++;
    lastReserveInput = input;
    reserveInputHistory.add(input);
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    final String uid = _requirePhase3Uid();
    _validateReserveSql(input);

    final String workerKey = input.workerId.trim();
    final String serviceKey = input.serviceId.trim();
    final String slotKey = input.slotId.trim();
    final String requestKey = input.requestKey.trim();
    final String locality = input.locality.trim();
    final String address = input.serviceAddress.trim();
    final String rawNotes = input.taskNotes?.trim() ?? '';
    final String? notes = rawNotes.isEmpty ? null : rawNotes;
    final String hash = <String>[
      workerKey,
      serviceKey,
      slotKey,
      input.expectedTotalPaise.toString(),
      input.acceptedPolicyVersion,
      locality,
      address,
      input.contactNumber,
      notes ?? '',
    ].join('|');

    const String operation = 'create_booking';
    final String idemKey = '$uid|$operation|$requestKey';
    final _IdemEntry? existing = _idempotency[idemKey];
    if (existing != null) {
      if (existing.hash != hash) {
        throw const ConflictException(
          'This request key was already used with different booking details.',
        );
      }
      if (existing.completed && existing.response is WorkBookingModel) {
        return existing.response! as WorkBookingModel;
      }
      throw const ConflictException(
        'A request with this key is already in progress.',
      );
    }
    final _IdemEntry entry = _IdemEntry(hash: hash);
    _idempotency[idemKey] = entry;
    try {
      _expireForWorker(workerKey);
      final DateTime now = _now();

      final _FakeWorkerView? worker = _findWorkerView(workerKey);
      if (worker == null) {
        throw const NotFoundException('Worker profile not found.');
      }
      if (worker.userId == uid) {
        throw const ValidationFailureException('You cannot hire yourself.');
      }
      if (!worker.approved || !worker.available) {
        throw const ValidationFailureException(
          'This worker is not currently available for booking.',
        );
      }
      final WorkerServiceModel? service = _findActiveServiceForWorker(
        serviceKey,
        workerKey,
      );
      if (service == null) {
        throw const NotFoundException('This service is no longer available.');
      }
      final WorkerSlotModel? slot = _findSlotForWorker(slotKey, workerKey);
      if (slot == null) {
        throw const NotFoundException('This time slot no longer exists.');
      }
      if (!slot.active || slot.reservationState != 'UNRESERVED') {
        throw const ConflictException('This time is no longer available.');
      }
      if (!slot.startsAt.isAfter(now.add(const Duration(minutes: 60)))) {
        throw const ValidationFailureException(
          'Choose a slot at least 60 minutes from now.',
        );
      }
      if (slot.endsAt.difference(slot.startsAt) !=
          Duration(minutes: service.durationMinutes)) {
        throw const ValidationFailureException(
          'This service does not match the selected slot duration.',
        );
      }
      if (_hasReservationOverlap(workerKey, slot)) {
        throw const ConflictException('This time is no longer available.');
      }

      final int total = service.pricePaise;
      final int advance = _advancePaiseFor(total);
      final int balance = total - advance;
      final int commission = _commissionPaiseFor(total);
      if (input.expectedTotalPaise != total) {
        throw const ConflictException(
          'The price changed. Review the updated quote before reserving.',
        );
      }
      if (input.acceptedPolicyVersion != _phase3PolicyVersion) {
        throw const ConflictException(
          'The booking policy changed. Review the updated quote before reserving.',
        );
      }

      final DateTime holdExpiresAt = now.add(const Duration(minutes: 15));
      String description =
          notes ?? '${service.title} - ${service.scopeDescription}';
      if (description.length > 1000) {
        description = description.substring(0, 1000);
      }
      if (description.trim().length < 5) {
        description = 'Work Hire service booking';
      }
      final DateTime ist = slot.startsAt.toUtc().add(
        const Duration(hours: 5, minutes: 30),
      );
      final DateTime workDate = DateTime(ist.year, ist.month, ist.day);
      final String bookingId = _nextBookingId();
      final String quoteId = 'q${++_quoteSeq}';
      final WorkBookingModel created = WorkBookingModel(
        id: bookingId,
        customerId: uid,
        customerName: 'Test Customer',
        workerProfileId: worker.id,
        workerUserId: worker.userId,
        workerName: worker.fullName,
        workerPrimarySkill: worker.primarySkill,
        workDescription: description,
        workLocation: locality,
        workDate: workDate,
        numberOfDays: 1,
        contactNumber: input.contactNumber,
        additionalInstructions: notes,
        paymentMethod: WorkerPaymentMethod.upi,
        dailySalaryPaise: total,
        estimatedTotalPaise: total,
        status: WorkerBookingStatus.pendingAdvance,
        statusReason: null,
        createdAt: now,
        updatedAt: now,
        engineVersion: 'phase3',
        serviceId: service.id,
        slotId: slot.id,
        startsAt: slot.startsAt,
        endsAt: slot.endsAt,
        totalPaise: total,
        advancePaise: advance,
        balancePaise: balance,
        commissionBasisPoints: 1000,
        commissionPaise: commission,
        policyVersion: _phase3PolicyVersion,
        quoteId: quoteId,
        holdExpiresAt: holdExpiresAt,
        acceptanceExpiresAt: null,
        completedAt: null,
        version: 1,
        currency: 'INR',
        serviceTitle: service.title,
        serviceScope: service.scopeDescription,
        durationMinutes: service.durationMinutes,
        cancellationTerms: _phase3CancellationTerms,
        locality: locality,
        serviceAddress: address,
        taskNotes: notes,
        privateDetailsVisible: false,
      );
      bookings.add(created);

      final List<BookingObligationModel> obligations = _obligationsOf(
        bookingId,
      );
      obligations.add(
        BookingObligationModel(
          id: 'ob${++_obligationSeq}',
          bookingId: bookingId,
          purpose: 'ADVANCE',
          requiredPaise: advance,
          capturedPaise: 0,
          netRefundedPaise: 0,
          status: 'PENDING',
          createdAt: now,
          updatedAt: now,
        ),
      );
      if (balance > 0) {
        obligations.add(
          BookingObligationModel(
            id: 'ob${++_obligationSeq}',
            bookingId: bookingId,
            purpose: 'BALANCE',
            requiredPaise: balance,
            capturedPaise: 0,
            netRefundedPaise: 0,
            status: 'PENDING',
            createdAt: now,
            updatedAt: now,
          ),
        );
      }

      _setSlotReservationState(slot.id, 'RESERVED');
      _reservations[bookingId] = _FakeReservation(
        bookingId: bookingId,
        workerId: worker.id,
        slotId: slot.id,
        startsAt: slot.startsAt,
        endsAt: slot.endsAt,
        expiresAt: holdExpiresAt,
      );

      _recordHistory(
        bookingId: bookingId,
        fromStatus: null,
        toStatus: 'PENDING_ADVANCE',
        actorType: 'customer',
        actorId: uid,
        reasonCode: 'BOOKING_CREATED',
      );
      _notify(
        userId: uid,
        bookingId: bookingId,
        templateKey: 'booking_created',
        dedupKey: 'notify:$bookingId:created',
        payload: <String, dynamic>{
          'booking_reference': bookingId,
          'status': 'PENDING_ADVANCE',
        },
      );

      final WorkBookingModel response = _projectPhase3(created);
      entry.response = response;
      entry.completed = true;
      return response;
    } catch (_) {
      _idempotency.remove(idemKey);
      rethrow;
    }
  }

  @override
  Future<WorkBookingModel> performPhase3BookingAction({
    required String bookingId,
    required BookingEngineAction action,
    String? reason,
    String? requestKey,
    int? expectedVersion,
    DisputeCategory? disputeCategory,
  }) async {
    performPhase3ActionCalls++;
    lastActionBookingId = bookingId;
    lastEngineAction = action;
    lastActionReason = reason;
    lastActionRequestKey = requestKey;
    lastActionExpectedVersion = expectedVersion;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    final String uid = _requirePhase3Uid();
    final String bookingKey = bookingId.trim();
    if (bookingKey.isEmpty) {
      throw const NotFoundException('Booking not found.');
    }
    String key = requestKey?.trim() ?? '';
    if (key.isEmpty) key = _fakeUuid();
    if (key.length < 8 || key.length > 128) {
      throw const ValidationFailureException(
        'A valid request key is required.',
      );
    }
    String? trimmedReason = reason?.trim() ?? '';
    if (trimmedReason.isEmpty) {
      trimmedReason = null;
    } else if (trimmedReason.length > 1000) {
      trimmedReason = trimmedReason.substring(0, 1000);
    }
    final String category =
        (disputeCategory ?? DisputeCategory.other).wireValue;
    final String hash = <String>[
      bookingKey,
      action.wireValue,
      trimmedReason ?? '',
      expectedVersion?.toString() ?? '',
      category,
    ].join('|');
    final String operation = 'booking_action:${action.wireValue}:$bookingKey';
    final String idemKey = '$uid|$operation|$key';
    final _IdemEntry? existing = _idempotency[idemKey];
    if (existing != null) {
      if (existing.hash != hash) {
        throw const ConflictException(
          'This request key was already used with different action details.',
        );
      }
      if (existing.completed && existing.response is WorkBookingModel) {
        return existing.response! as WorkBookingModel;
      }
      throw const ConflictException(
        'A request with this key is already in progress.',
      );
    }
    final _IdemEntry entry = _IdemEntry(hash: hash);
    _idempotency[idemKey] = entry;
    try {
      final WorkBookingModel? initial = _findBooking(bookingKey);
      if (initial == null) {
        throw const NotFoundException('Booking not found.');
      }
      _expireForWorker(initial.workerProfileId);
      final WorkBookingModel booking = _findBooking(bookingKey)!;

      final String actorType;
      if (uid == booking.customerId) {
        actorType = 'customer';
      } else if (uid == booking.workerUserId) {
        actorType = 'worker';
      } else {
        throw const PermissionDeniedException(
          message: 'You are not allowed to act on this booking.',
        );
      }
      if (!booking.isPhase3) {
        throw const ValidationFailureException(
          'This action is only available for advance-paid Work Hire bookings.',
        );
      }
      if (expectedVersion != null && expectedVersion != booking.version) {
        throw const ConflictException(
          'This booking changed. Refresh and try again.',
        );
      }
      final DateTime now = _now();

      switch (action) {
        case BookingEngineAction.accept:
          if (actorType != 'worker') {
            throw const PermissionDeniedException(
              message: 'Only the assigned worker can accept this booking.',
            );
          }
          if (booking.status != WorkerBookingStatus.awaitingWorker) {
            throw const ValidationFailureException(
              'Only a paid request awaiting worker acceptance can be accepted.',
            );
          }
          if (booking.acceptanceExpiresAt != null &&
              !booking.acceptanceExpiresAt!.isAfter(now)) {
            throw const ConflictException(
              'The worker acceptance deadline has passed.',
            );
          }
          final bool workerApproved =
              _findWorkerView(booking.workerProfileId)?.approved ?? false;
          if (!workerApproved) {
            throw const ValidationFailureException(
              'Only an approved worker can accept this booking.',
            );
          }
          final BookingObligationModel? advance = _findObligation(
            bookingKey,
            'ADVANCE',
          );
          if (advance == null ||
              advance.status != 'CAPTURED' ||
              advance.capturedPaise <= 0) {
            throw const ConflictException(
              'The advance payment must be captured before the worker can accept.',
            );
          }
          if (!_reservations.containsKey(bookingKey)) {
            throw const ConflictException(
              'The slot reservation is no longer active.',
            );
          }
          _mutateBooking(
            bookingKey,
            (WorkBookingModel current) => current.copyWith(
              status: WorkerBookingStatus.confirmed,
              version: current.version + 1,
              updatedAt: now,
            ),
          );
          _reservations[bookingKey]!.expiresAt =
              booking.endsAt ?? _reservations[bookingKey]!.endsAt;
          _recordHistory(
            bookingId: bookingKey,
            fromStatus: booking.status.dbValue,
            toStatus: 'CONFIRMED',
            actorType: 'worker',
            actorId: uid,
            reasonCode: 'WORKER_ACCEPTED',
          );
          _notify(
            userId: booking.customerId,
            bookingId: bookingKey,
            templateKey: 'booking_confirmed',
            dedupKey: 'notify:$bookingKey:confirmed',
            payload: <String, dynamic>{
              'booking_reference': bookingKey,
              'status': 'CONFIRMED',
            },
          );

        case BookingEngineAction.reject:
          if (actorType != 'worker') {
            throw const PermissionDeniedException(
              message: 'Only the assigned worker can reject this booking.',
            );
          }
          if (booking.status != WorkerBookingStatus.awaitingWorker) {
            throw const ValidationFailureException(
              'Only a paid request awaiting worker acceptance can be rejected.',
            );
          }
          if (trimmedReason == null || trimmedReason.length < 3) {
            throw const ValidationFailureException(
              'Enter a reason for rejecting this request (at least 3 characters).',
            );
          }
          _cancelBookingLocked(
            bookingId: bookingKey,
            newStatus: 'CANCELLED',
            reasonCode: 'WORKER_REJECTED',
            reasonText: trimmedReason,
            actorType: 'worker',
            actorId: uid,
          );

        case BookingEngineAction.cancel:
          String reasonCode;
          String cancelReason;
          if (actorType == 'customer') {
            if (!const <WorkerBookingStatus>{
              WorkerBookingStatus.pendingAdvance,
              WorkerBookingStatus.awaitingWorker,
              WorkerBookingStatus.confirmed,
            }.contains(booking.status)) {
              throw const ValidationFailureException(
                'This booking can no longer be cancelled. Open a dispute for support.',
              );
            }
            reasonCode = 'CUSTOMER_CANCELLED';
            cancelReason = trimmedReason ?? 'Cancelled by customer.';
          } else {
            if (!const <WorkerBookingStatus>{
              WorkerBookingStatus.awaitingWorker,
              WorkerBookingStatus.confirmed,
            }.contains(booking.status)) {
              throw const ValidationFailureException(
                'This booking can no longer be cancelled. Open a dispute for support.',
              );
            }
            if (trimmedReason == null || trimmedReason.length < 3) {
              throw const ValidationFailureException(
                'Enter a reason for cancelling this booking (at least 3 characters).',
              );
            }
            reasonCode = 'WORKER_CANCELLED';
            cancelReason = trimmedReason;
          }
          _cancelBookingLocked(
            bookingId: bookingKey,
            newStatus: 'CANCELLED',
            reasonCode: reasonCode,
            reasonText: cancelReason,
            actorType: actorType,
            actorId: uid,
          );

        case BookingEngineAction.start:
          if (actorType != 'worker') {
            throw const PermissionDeniedException(
              message: 'Only the assigned worker can start this booking.',
            );
          }
          if (booking.status != WorkerBookingStatus.confirmed) {
            throw const ValidationFailureException(
              'Only a confirmed booking can be started.',
            );
          }
          if (booking.endsAt != null && !booking.endsAt!.isAfter(now)) {
            throw const ValidationFailureException(
              'The booked time slot has already ended.',
            );
          }
          _mutateBooking(
            bookingKey,
            (WorkBookingModel current) => current.copyWith(
              status: WorkerBookingStatus.inProgress,
              version: current.version + 1,
              updatedAt: now,
            ),
          );
          _recordHistory(
            bookingId: bookingKey,
            fromStatus: booking.status.dbValue,
            toStatus: 'IN_PROGRESS',
            actorType: 'worker',
            actorId: uid,
            reasonCode: 'WORK_STARTED',
          );
          _notify(
            userId: booking.customerId,
            bookingId: bookingKey,
            templateKey: 'work_started',
            dedupKey: 'notify:$bookingKey:in_progress',
            payload: <String, dynamic>{
              'booking_reference': bookingKey,
              'status': 'IN_PROGRESS',
            },
          );

        case BookingEngineAction.markWorkDone:
          if (actorType != 'worker') {
            throw const PermissionDeniedException(
              message: 'Only the assigned worker can mark work done.',
            );
          }
          if (booking.status != WorkerBookingStatus.inProgress) {
            throw const ValidationFailureException(
              'Only work that is in progress can be marked done.',
            );
          }
          _mutateBooking(
            bookingKey,
            (WorkBookingModel current) => current.copyWith(
              status: WorkerBookingStatus.workDone,
              version: current.version + 1,
              updatedAt: now,
            ),
          );
          _recordHistory(
            bookingId: bookingKey,
            fromStatus: booking.status.dbValue,
            toStatus: 'WORK_DONE',
            actorType: 'worker',
            actorId: uid,
            reasonCode: 'WORK_MARKED_DONE',
          );
          _notify(
            userId: booking.customerId,
            bookingId: bookingKey,
            templateKey: 'work_done_confirmation_needed',
            dedupKey: 'notify:$bookingKey:work_done',
            payload: <String, dynamic>{
              'booking_reference': bookingKey,
              'status': 'WORK_DONE',
            },
          );

        case BookingEngineAction.confirmWork:
          if (actorType != 'customer') {
            throw const PermissionDeniedException(
              message: 'Only the customer can confirm completed work.',
            );
          }
          if (booking.status != WorkerBookingStatus.workDone) {
            throw const ValidationFailureException(
              'Only work marked done by the worker can be confirmed.',
            );
          }
          if ((booking.balancePaise ?? 0) > 0) {
            _mutateBooking(
              bookingKey,
              (WorkBookingModel current) => current.copyWith(
                status: WorkerBookingStatus.balanceDue,
                version: current.version + 1,
                updatedAt: now,
              ),
            );
            _notify(
              userId: booking.customerId,
              bookingId: bookingKey,
              templateKey: 'balance_due',
              dedupKey: 'notify:$bookingKey:balance_due',
              payload: <String, dynamic>{
                'booking_reference': bookingKey,
                'status': 'BALANCE_DUE',
              },
            );
            _notify(
              userId: booking.workerUserId,
              bookingId: bookingKey,
              templateKey: 'work_confirmed',
              dedupKey: 'notify:$bookingKey:work_confirmed',
              payload: <String, dynamic>{
                'booking_reference': bookingKey,
                'status': 'BALANCE_DUE',
              },
            );
            _recordHistory(
              bookingId: bookingKey,
              fromStatus: booking.status.dbValue,
              toStatus: 'BALANCE_DUE',
              actorType: 'customer',
              actorId: uid,
              reasonCode: 'WORK_CONFIRMED_BALANCE_DUE',
            );
          } else {
            _mutateBooking(
              bookingKey,
              (WorkBookingModel current) => current.copyWith(
                status: WorkerBookingStatus.completed,
                completedAt: now,
                version: current.version + 1,
                updatedAt: now,
              ),
            );
            _releaseReservation(
              bookingKey,
              booking.workerProfileId,
              booking.slotId,
            );
            _notify(
              userId: booking.customerId,
              bookingId: bookingKey,
              templateKey: 'booking_completed',
              dedupKey: 'notify:$bookingKey:completed',
              payload: <String, dynamic>{
                'booking_reference': bookingKey,
                'status': 'COMPLETED',
              },
            );
            _notify(
              userId: booking.workerUserId,
              bookingId: bookingKey,
              templateKey: 'booking_completed_worker',
              dedupKey: 'notify:$bookingKey:completed_worker',
              payload: <String, dynamic>{
                'booking_reference': bookingKey,
                'status': 'COMPLETED',
              },
            );
            _recordHistory(
              bookingId: bookingKey,
              fromStatus: booking.status.dbValue,
              toStatus: 'COMPLETED',
              actorType: 'customer',
              actorId: uid,
              reasonCode: 'WORK_CONFIRMED_COMPLETED',
            );
          }

        case BookingEngineAction.openDispute:
          if (!const <WorkerBookingStatus>{
            WorkerBookingStatus.confirmed,
            WorkerBookingStatus.inProgress,
            WorkerBookingStatus.workDone,
            WorkerBookingStatus.balanceDue,
            WorkerBookingStatus.disputed,
          }.contains(booking.status)) {
            throw const ValidationFailureException(
              'A dispute cannot be opened for this booking status.',
            );
          }
          final bool existingOpenDispute = _disputes.any(
            (_FakeDisputeRecord d) =>
                d.bookingId == bookingKey &&
                (d.dispute.status == 'OPEN' ||
                    d.dispute.status == 'UNDER_REVIEW'),
          );
          if (booking.status == WorkerBookingStatus.disputed ||
              existingOpenDispute) {
            throw const ConflictException(
              'A dispute is already open for this booking.',
            );
          }
          if (trimmedReason == null || trimmedReason.length < 5) {
            throw const ValidationFailureException(
              'Describe the issue (at least 5 characters).',
            );
          }
          final String disputeId = 'd${++_disputeSeq}';
          final BookingDisputeModel dispute = BookingDisputeModel(
            id: disputeId,
            category: category,
            details: trimmedReason,
            status: 'OPEN',
            previousStatus: booking.status.dbValue,
            resolution: null,
            createdAt: now,
            updatedAt: now,
            resolvedAt: null,
          );
          _disputes.add(
            _FakeDisputeRecord(
              bookingId: bookingKey,
              openedBy: uid,
              dispute: dispute,
            ),
          );
          _mutateBooking(
            bookingKey,
            (WorkBookingModel current) => current.copyWith(
              status: WorkerBookingStatus.disputed,
              version: current.version + 1,
              updatedAt: now,
            ),
          );
          _recordHistory(
            bookingId: bookingKey,
            fromStatus: booking.status.dbValue,
            toStatus: 'DISPUTED',
            actorType: actorType,
            actorId: uid,
            reasonCode: 'DISPUTE_OPENED',
            reason: trimmedReason,
          );
          _notify(
            userId: actorType == 'customer'
                ? booking.workerUserId
                : booking.customerId,
            bookingId: bookingKey,
            templateKey: 'dispute_opened',
            dedupKey: 'notify:$bookingKey:disputed:$disputeId',
            payload: <String, dynamic>{
              'booking_reference': bookingKey,
              'status': 'DISPUTED',
              'dispute_id': disputeId,
              'category': category,
            },
          );
      }

      final WorkBookingModel response = _projectPhase3(
        _findBooking(bookingKey)!,
      );
      entry.response = response;
      entry.completed = true;
      return response;
    } catch (_) {
      _idempotency.remove(idemKey);
      rethrow;
    }
  }

  @override
  Future<PaymentOrderModel> createPaymentOrder({
    required String bookingId,
    required PaymentPurpose purpose,
    required String requestKey,
  }) async {
    createPaymentOrderCalls++;
    lastPaymentPurposeBookingId = bookingId;
    lastPaymentPurpose = purpose;
    lastPaymentOrderRequestKey = requestKey;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    final String uid = _requirePhase3Uid();
    final String bookingKey = bookingId.trim();
    if (bookingKey.isEmpty) {
      throw const NotFoundException('Booking not found.');
    }
    final String key = requestKey.trim();
    if (key.length < 8 || key.length > 128) {
      throw const ValidationFailureException(
        'A valid request key is required.',
      );
    }
    final String operation = 'payment_order:${purpose.wireValue}:$bookingKey';
    final String hash = '$bookingKey|${purpose.wireValue}';
    final String idemKey = '$uid|$operation|$key';
    final _IdemEntry? existing = _idempotency[idemKey];
    if (existing != null) {
      if (existing.hash != hash) {
        throw const ConflictException(
          'This request key was already used with different payment details.',
        );
      }
      if (existing.completed && existing.response is PaymentOrderModel) {
        return existing.response! as PaymentOrderModel;
      }
      throw const ConflictException(
        'A request with this key is already in progress.',
      );
    }
    final _IdemEntry entry = _IdemEntry(hash: hash);
    _idempotency[idemKey] = entry;
    try {
      final WorkBookingModel? initial = _findBooking(bookingKey);
      if (initial == null) {
        throw const NotFoundException('Booking not found.');
      }
      _expireForWorker(initial.workerProfileId);
      final WorkBookingModel booking = _findBooking(bookingKey)!;
      if (booking.customerId != uid) {
        throw const PermissionDeniedException(
          message: 'Only the customer can pay for this booking.',
        );
      }
      if (!booking.isPhase3) {
        throw const ValidationFailureException(
          'Online advance payment is not available for this booking.',
        );
      }
      final DateTime now = _now();
      if (purpose == PaymentPurpose.advance) {
        if (const <WorkerBookingStatus>{
          WorkerBookingStatus.awaitingWorker,
          WorkerBookingStatus.confirmed,
          WorkerBookingStatus.inProgress,
          WorkerBookingStatus.workDone,
          WorkerBookingStatus.balanceDue,
          WorkerBookingStatus.completed,
        }.contains(booking.status)) {
          throw const ConflictException(
            'The advance has already been received for this booking.',
          );
        }
        if (booking.status != WorkerBookingStatus.pendingAdvance ||
            booking.holdExpiresAt == null ||
            !booking.holdExpiresAt!.isAfter(now)) {
          throw const ConflictException(
            'The advance hold is no longer active. Reserve the slot again.',
          );
        }
      } else {
        if (booking.status != WorkerBookingStatus.balanceDue) {
          throw const ConflictException(
            'The remaining balance can only be paid after work confirmation.',
          );
        }
      }
      final BookingObligationModel? obligation = _findObligation(
        bookingKey,
        purpose.wireValue,
      );
      if (obligation == null) {
        throw const ValidationFailureException(
          'No payment is due for this booking.',
        );
      }
      if (const <String>{
        'CAPTURED',
        'REFUND_PENDING',
        'REFUNDED',
      }.contains(obligation.status)) {
        throw const ConflictException(
          'This payment has already been recorded.',
        );
      }
      if (obligation.status != 'PENDING') {
        throw const ConflictException('No payment is due for this booking.');
      }

      final List<BookingAttemptModel> attempts = _attemptsOf(bookingKey);
      BookingAttemptModel? activeAttempt;
      for (int i = attempts.length - 1; i >= 0; i--) {
        final BookingAttemptModel attempt = attempts[i];
        if (attempt.purpose == purpose.wireValue &&
            (attempt.status == 'CREATED' ||
                attempt.status == 'PENDING_VERIFICATION')) {
          activeAttempt = attempt;
          break;
        }
      }
      activeAttempt ??= BookingAttemptModel(
        id: _fakeUuid(),
        purpose: purpose.wireValue,
        amountPaise: obligation.requiredPaise,
        currency: 'INR',
        status: 'CREATED',
        provider: 'fake',
        providerOrderId: '',
        createdAt: now,
        updatedAt: now,
      );
      if (activeAttempt.providerOrderId == null ||
          activeAttempt.providerOrderId!.isEmpty) {
        final String attemptId = activeAttempt.id;
        activeAttempt = BookingAttemptModel(
          id: attemptId,
          purpose: activeAttempt.purpose,
          amountPaise: activeAttempt.amountPaise,
          currency: activeAttempt.currency,
          status: activeAttempt.status,
          provider: activeAttempt.provider,
          providerOrderId:
              'fake_order_${attemptId.replaceAll('-', '').replaceAll('_', '')}',
          createdAt: activeAttempt.createdAt,
          updatedAt: activeAttempt.updatedAt,
        );
        attempts.add(activeAttempt);
      }

      final PaymentOrderModel response = PaymentOrderModel(
        attemptId: activeAttempt.id,
        bookingId: bookingKey,
        purpose: purpose,
        gatewayOrderId: activeAttempt.providerOrderId ?? '',
        gatewayKeyId: 'fake_test_key',
        amountPaise: activeAttempt.amountPaise,
        currency: activeAttempt.currency,
        status: activeAttempt.status,
        provider: 'fake',
        testMode: true,
        bookingStatus: booking.status.dbValue,
      );
      entry.response = response;
      entry.completed = true;
      return response;
    } catch (_) {
      _idempotency.remove(idemKey);
      rethrow;
    }
  }

  @override
  Future<PaymentConfirmationResult> confirmFakePayment({
    required String bookingId,
    required String attemptId,
    required FakePaymentOutcome outcome,
    required String requestKey,
  }) async {
    if (!_allowProviderConfirm) confirmFakePaymentCalls++;
    lastConfirmAttemptId = attemptId;
    lastConfirmOutcome = outcome;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    final String uid = _requirePhase3Uid();
    final String bookingKey = bookingId.trim();
    final String attemptKey = attemptId.trim();
    if (bookingKey.isEmpty || attemptKey.isEmpty) {
      throw const NotFoundException('Payment attempt not found.');
    }
    final String key = requestKey.trim();
    if (key.length < 8 || key.length > 128) {
      throw const ValidationFailureException(
        'A valid request key is required.',
      );
    }
    final String operation = 'confirm_fake_payment:$bookingKey:$attemptKey';
    final String hash = '$bookingKey|$attemptKey|${outcome.wireValue}';
    final String idemKey = '$uid|$operation|$key';
    final _IdemEntry? existing = _idempotency[idemKey];
    if (existing != null) {
      if (existing.hash != hash) {
        throw const ConflictException(
          'This request key was already used with a different payment result.',
        );
      }
      if (existing.completed &&
          existing.response is PaymentConfirmationResult) {
        return existing.response! as PaymentConfirmationResult;
      }
      throw const ConflictException(
        'A request with this key is already in progress.',
      );
    }
    final _IdemEntry entry = _IdemEntry(hash: hash);
    _idempotency[idemKey] = entry;
    try {
      final WorkBookingModel? initial = _findBooking(bookingKey);
      if (initial == null) {
        throw const NotFoundException('Booking not found.');
      }
      _expireForWorker(initial.workerProfileId);
      final WorkBookingModel booking = _findBooking(bookingKey)!;
      if (booking.customerId != uid) {
        throw const PermissionDeniedException(
          message: 'Only the customer can verify payment for this booking.',
        );
      }
      if (!booking.isPhase3) {
        throw const ValidationFailureException(
          'Online payment is not available for this booking.',
        );
      }

      BookingAttemptModel? attempt;
      for (final BookingAttemptModel item in _attemptsOf(bookingKey)) {
        if (item.id == attemptKey) {
          attempt = item;
          break;
        }
      }
      if (attempt == null) {
        throw const NotFoundException('Payment attempt not found.');
      }
      if (attempt.provider != 'fake' && !_allowProviderConfirm) {
        throw const ValidationFailureException(
          'Only test-gateway payment attempts are supported in Phase 3.',
        );
      }
      final BookingObligationModel? obligation = _findObligation(
        bookingKey,
        attempt.purpose,
      );
      if (obligation == null ||
          attempt.amountPaise != obligation.requiredPaise ||
          attempt.currency != 'INR') {
        throw const ValidationFailureException(
          'Payment attempt does not match the booking obligation.',
        );
      }
      final PaymentPurpose purpose =
          PaymentPurpose.fromWire(attempt.purpose) ?? PaymentPurpose.advance;
      final DateTime now = _now();

      String attemptStatus;
      if (attempt.status == 'CAPTURED' ||
          attempt.status == 'LATE_UNRECONCILED') {
        attemptStatus = attempt.status;
      } else if (attempt.status == 'FAILED' || attempt.status == 'CANCELLED') {
        throw const ConflictException(
          'This payment attempt is no longer active. Start a new test payment.',
        );
      } else if (outcome == FakePaymentOutcome.pending) {
        attemptStatus = 'PENDING_VERIFICATION';
        _replaceAttempt(
          bookingKey,
          attempt.copyWith(status: attemptStatus, updatedAt: now),
        );
      } else if (outcome == FakePaymentOutcome.failure) {
        attemptStatus = 'FAILED';
        _replaceAttempt(
          bookingKey,
          attempt.copyWith(status: attemptStatus, updatedAt: now),
        );
      } else {
        bool captureValid;
        if (attempt.purpose == 'ADVANCE') {
          final WorkerSlotModel? slot = booking.slotId == null
              ? null
              : _findSlotById(booking.slotId!);
          captureValid =
              booking.status == WorkerBookingStatus.pendingAdvance &&
              booking.holdExpiresAt != null &&
              booking.holdExpiresAt!.isAfter(now) &&
              obligation.status == 'PENDING' &&
              _reservations.containsKey(bookingKey) &&
              slot != null &&
              slot.reservationState == 'RESERVED';
        } else {
          captureValid =
              booking.status == WorkerBookingStatus.balanceDue &&
              obligation.status == 'PENDING';
        }

        if (captureValid) {
          attemptStatus = 'CAPTURED';
          _replaceAttempt(
            bookingKey,
            attempt.copyWith(status: attemptStatus, updatedAt: now),
          );
          _replaceObligation(
            bookingKey,
            obligation.copyWith(
              capturedPaise: obligation.requiredPaise,
              status: 'CAPTURED',
              updatedAt: now,
            ),
          );
          if (attempt.purpose == 'ADVANCE') {
            _mutateBooking(
              bookingKey,
              (WorkBookingModel current) => current.copyWith(
                status: WorkerBookingStatus.awaitingWorker,
                acceptanceExpiresAt: now.add(const Duration(minutes: 30)),
                version: current.version + 1,
                updatedAt: now,
              ),
            );
            final _FakeReservation? reservation = _reservations[bookingKey];
            if (reservation != null) {
              reservation.expiresAt = reservation.endsAt;
            }
            _recordHistory(
              bookingId: bookingKey,
              fromStatus: 'PENDING_ADVANCE',
              toStatus: 'AWAITING_WORKER',
              actorType: 'gateway',
              actorId: null,
              reasonCode: 'ADVANCE_CAPTURED_FAKE',
            );
            _notify(
              userId: booking.customerId,
              bookingId: bookingKey,
              templateKey: 'advance_received',
              dedupKey: 'notify:$bookingKey:advance_received',
              payload: <String, dynamic>{
                'booking_reference': bookingKey,
                'status': 'AWAITING_WORKER',
              },
            );
            _notify(
              userId: booking.workerUserId,
              bookingId: bookingKey,
              templateKey: 'new_booking_request',
              dedupKey: 'notify:$bookingKey:new_request',
              payload: <String, dynamic>{
                'booking_reference': bookingKey,
                'status': 'AWAITING_WORKER',
              },
            );
          } else {
            _mutateBooking(
              bookingKey,
              (WorkBookingModel current) => current.copyWith(
                status: WorkerBookingStatus.completed,
                completedAt: now,
                version: current.version + 1,
                updatedAt: now,
              ),
            );
            _releaseReservation(
              bookingKey,
              booking.workerProfileId,
              booking.slotId,
            );
            _recordHistory(
              bookingId: bookingKey,
              fromStatus: 'BALANCE_DUE',
              toStatus: 'COMPLETED',
              actorType: 'gateway',
              actorId: null,
              reasonCode: 'BALANCE_CAPTURED_FAKE',
            );
            _notify(
              userId: booking.customerId,
              bookingId: bookingKey,
              templateKey: 'booking_completed',
              dedupKey: 'notify:$bookingKey:balance_completed',
              payload: <String, dynamic>{
                'booking_reference': bookingKey,
                'status': 'COMPLETED',
              },
            );
            _notify(
              userId: booking.workerUserId,
              bookingId: bookingKey,
              templateKey: 'booking_completed_worker',
              dedupKey: 'notify:$bookingKey:balance_completed_worker',
              payload: <String, dynamic>{
                'booking_reference': bookingKey,
                'status': 'COMPLETED',
              },
            );
          }
        } else {
          attemptStatus = 'LATE_UNRECONCILED';
          _replaceAttempt(
            bookingKey,
            attempt.copyWith(status: attemptStatus, updatedAt: now),
          );
          _replaceObligation(
            bookingKey,
            obligation.copyWith(
              capturedPaise: obligation.requiredPaise,
              status: 'CAPTURED',
              updatedAt: now,
            ),
          );
          _obligateRefund(
            bookingId: bookingKey,
            amountPaise: obligation.requiredPaise,
            reason: 'LATE_CAPTURE',
            dedupKey: 'refund:$bookingKey:LATE_CAPTURE:${attempt.id}',
          );
          _recordHistory(
            bookingId: bookingKey,
            fromStatus: booking.status.dbValue,
            toStatus: booking.status.dbValue,
            actorType: 'gateway',
            actorId: null,
            reasonCode: 'LATE_CAPTURE_UNRECONCILED',
            reason: 'Payment captured after the booking was no longer eligible; refund requested.',
          );
          _notify(
            userId: booking.customerId,
            bookingId: bookingKey,
            templateKey: 'late_capture_refund_requested',
            dedupKey: 'notify:$bookingKey:late_capture:${attempt.id}',
            payload: <String, dynamic>{
              'booking_reference': bookingKey,
              'status': booking.status.dbValue,
              'attempt_id': attempt.id,
              'refund_status': 'REQUESTED',
            },
          );
        }
      }

      final PaymentConfirmationResult response = PaymentConfirmationResult(
        booking: _projectPhase3(_findBooking(bookingKey)!),
        attemptId: attempt.id,
        attemptStatus: attemptStatus,
        purpose: purpose,
      );
      entry.response = response;
      entry.completed = true;
      return response;
    } catch (_) {
      _idempotency.remove(idemKey);
      rethrow;
    }
  }

  @override
  Future<PaymentOrderModel> createGatewayOrder({
    required String bookingId,
    required PaymentPurpose purpose,
    required String requestKey,
  }) async {
    createGatewayOrderCalls++;
    lastPaymentPurposeBookingId = bookingId;
    lastPaymentPurpose = purpose;
    lastPaymentOrderRequestKey = requestKey;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    final String uid = _requirePhase3Uid();
    final String bookingKey = bookingId.trim();
    final String key = requestKey.trim();
    if (bookingKey.isEmpty) throw const NotFoundException('Booking not found.');
    if (key.length < 8 || key.length > 128) {
      throw const ValidationFailureException(
        'A valid request key is required.',
      );
    }
    final WorkBookingModel? initial = _findBooking(bookingKey);
    if (initial == null) throw const NotFoundException('Booking not found.');
    if (initial.customerId != uid) {
      throw const PermissionDeniedException(
        message: 'Only the customer can pay for this booking.',
      );
    }
    final WorkBookingModel booking = _findBooking(bookingKey)!;
    final DateTime now = _now();
    if (purpose == PaymentPurpose.advance) {
      if (booking.status != WorkerBookingStatus.pendingAdvance ||
          booking.holdExpiresAt == null ||
          !booking.holdExpiresAt!.isAfter(now)) {
        throw const ConflictException(
          'The advance hold is no longer active. Reserve the slot again.',
        );
      }
    } else if (booking.status != WorkerBookingStatus.balanceDue) {
      throw const ConflictException(
        'The remaining balance can only be paid after work confirmation.',
      );
    }
    final BookingObligationModel? obligation = _findObligation(
      bookingKey,
      purpose.wireValue,
    );
    if (obligation == null || obligation.status != 'PENDING') {
      throw const ConflictException('No payment is due for this booking.');
    }
    final List<BookingAttemptModel> attempts = _attemptsOf(bookingKey);
    BookingAttemptModel? active;
    for (int i = attempts.length - 1; i >= 0; i--) {
      final BookingAttemptModel item = attempts[i];
      if (item.purpose == purpose.wireValue &&
          item.provider == 'razorpay' &&
          const <String>{
            'CREATED',
            'ORDER_READY',
            'PENDING',
            'AUTHORIZED',
          }.contains(item.status)) {
        active = item;
        break;
      }
    }
    active ??= BookingAttemptModel(
      id: _fakeUuid(),
      purpose: purpose.wireValue,
      amountPaise: obligation.requiredPaise,
      currency: 'INR',
      status: 'ORDER_READY',
      provider: 'razorpay',
      providerOrderId: 'order_fake_${(_uuidSeq).toString().padLeft(8, '0')}',
      createdAt: now,
      updatedAt: now,
    );
    if (!attempts.any((BookingAttemptModel a) => a.id == active!.id)) {
      attempts.add(active);
    }
    return PaymentOrderModel(
      attemptId: active.id,
      bookingId: bookingKey,
      purpose: purpose,
      gatewayOrderId: active.providerOrderId ?? '',
      gatewayKeyId: gatewayKeyId,
      amountPaise: active.amountPaise,
      currency: active.currency,
      status: active.status,
      provider: 'razorpay',
      testMode: true,
      bookingStatus: booking.status.dbValue,
    );
  }

  @override
  Future<PaymentConfirmationResult> verifyGatewayPayment({
    required String bookingId,
    required String attemptId,
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
    required String requestKey,
  }) async {
    verifyGatewayPaymentCalls++;
    lastVerifySignature = razorpaySignature;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    final String uid = _requirePhase3Uid();
    final String bookingKey = bookingId.trim();
    final String attemptKey = attemptId.trim();
    final WorkBookingModel? initial = _findBooking(bookingKey);
    if (initial == null) throw const NotFoundException('Booking not found.');
    if (initial.customerId != uid) {
      throw const PermissionDeniedException(
        message: 'Only the customer can verify payment for this booking.',
      );
    }
    BookingAttemptModel? attempt;
    for (final BookingAttemptModel item in _attemptsOf(bookingKey)) {
      if (item.id == attemptKey) {
        attempt = item;
        break;
      }
    }
    if (attempt == null) {
      throw const NotFoundException('Payment attempt not found.');
    }
    if (attempt.provider != 'razorpay') {
      throw const ValidationFailureException(
        'Only provider payment attempts can be verified.',
      );
    }
    if (razorpayOrderId.trim() != (attempt.providerOrderId ?? '') ||
        razorpayPaymentId.trim().isEmpty ||
        razorpaySignature.trim().isEmpty) {
      throw const ConflictException(
        'Payment verification details do not match.',
      );
    }
    if (razorpaySignature.trim() == 'invalid') {
      throw const ConflictException('The payment signature is invalid.');
    }
    final PaymentPurpose purpose =
        PaymentPurpose.fromWire(attempt.purpose) ?? PaymentPurpose.advance;
    if (razorpaySignature.trim() == gatewayForceReconcileSignature ||
        razorpaySignature.trim() == 'reconcile') {
      final DateTime now = _now();
      _replaceAttempt(
        bookingKey,
        attempt.copyWith(status: 'RECONCILIATION_REQUIRED', updatedAt: now),
      );
      return PaymentConfirmationResult(
        booking: _projectPhase3(_findBooking(bookingKey)!),
        attemptId: attempt.id,
        attemptStatus: 'RECONCILIATION_REQUIRED',
        purpose: purpose,
        reconciliationRequired: true,
      );
    }
    _allowProviderConfirm = true;
    try {
      final PaymentConfirmationResult result = await confirmFakePayment(
        bookingId: bookingKey,
        attemptId: attemptKey,
        outcome: FakePaymentOutcome.success,
        requestKey: requestKey,
      );
      return PaymentConfirmationResult(
        booking: result.booking,
        attemptId: result.attemptId,
        attemptStatus: result.attemptStatus,
        purpose: result.purpose,
        reconciliationRequired: false,
      );
    } finally {
      _allowProviderConfirm = false;
    }
  }

  @override
  Future<PaymentConfirmationResult> reconcileGatewayPayment({
    required String bookingId,
    required String attemptId,
    required String requestKey,
  }) async {
    reconcileGatewayPaymentCalls++;
    lastReconcileAttemptId = attemptId;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    final String uid = _requirePhase3Uid();
    final String bookingKey = bookingId.trim();
    final String attemptKey = attemptId.trim();
    final WorkBookingModel? initial = _findBooking(bookingKey);
    if (initial == null) throw const NotFoundException('Booking not found.');
    if (initial.customerId != uid) {
      throw const PermissionDeniedException(
        message: 'Only the customer can check payment for this booking.',
      );
    }
    BookingAttemptModel? attempt;
    for (final BookingAttemptModel item in _attemptsOf(bookingKey)) {
      if (item.id == attemptKey) {
        attempt = item;
        break;
      }
    }
    if (attempt == null) {
      throw const NotFoundException('Payment attempt not found.');
    }
    final PaymentPurpose purpose =
        PaymentPurpose.fromWire(attempt.purpose) ?? PaymentPurpose.advance;
    if (gatewayReconcileOutcome == 'success' &&
        attempt.provider == 'razorpay' &&
        const <String>{
          'ORDER_READY',
          'CREATED',
          'PENDING',
          'PENDING_VERIFICATION',
          'AUTHORIZED',
          'RECONCILIATION_REQUIRED',
        }.contains(attempt.status)) {
      return verifyGatewayPayment(
        bookingId: bookingKey,
        attemptId: attemptKey,
        razorpayOrderId: attempt.providerOrderId ?? '',
        razorpayPaymentId: 'pay_fake_${attempt.id}',
        razorpaySignature: 'sig_reconciled',
        requestKey: requestKey,
      );
    }
    if (gatewayReconcileOutcome == 'order_ready' ||
        attempt.status == 'CREATED' ||
        attempt.status == 'ORDER_READY') {
      return PaymentConfirmationResult(
        booking: _projectPhase3(_findBooking(bookingKey)!),
        attemptId: attempt.id,
        attemptStatus: 'ORDER_READY',
        purpose: purpose,
      );
    }
    final DateTime now = _now();
    final String nextStatus =
        attempt.status == 'RECONCILIATION_REQUIRED' ||
            attempt.status == 'PENDING_VERIFICATION'
        ? 'RECONCILIATION_REQUIRED'
        : 'PENDING';
    _replaceAttempt(
      bookingKey,
      attempt.copyWith(status: nextStatus, updatedAt: now),
    );
    return PaymentConfirmationResult(
      booking: _projectPhase3(_findBooking(bookingKey)!),
      attemptId: attempt.id,
      attemptStatus: nextStatus,
      purpose: purpose,
      reconciliationRequired: nextStatus == 'RECONCILIATION_REQUIRED',
    );
  }

  final Map<String, RefundRequestResult> _adminRefundResults =
      <String, RefundRequestResult>{};

  @override
  Future<RefundRequestResult> requestAdminRefund({
    required String bookingId,
    required int amountPaise,
    required String reason,
    required String requestKey,
  }) async {
    requestAdminRefundCalls++;
    lastAdminRefundReason = reason;
    lastAdminRefundAmountPaise = amountPaise;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    final String uid = _requirePhase3Uid();
    if (!isAdmin) {
      throw const PermissionDeniedException(
        message: 'Only an administrator can request refunds.',
      );
    }
    if (!adminPermissions.contains(AdminPermissions.refundRequest)) {
      throw const PermissionDeniedException(
        message: 'You do not have permission to request refunds.',
      );
    }
    final String bookingKey = bookingId.trim();
    final String key = requestKey.trim();
    if (bookingKey.isEmpty) throw const NotFoundException('Booking not found.');
    if (key.length < 8 || key.length > 128) {
      throw const ValidationFailureException(
        'A valid request key is required.',
      );
    }
    final RefundRequestResult? existing = _adminRefundResults[key];
    if (existing != null) return existing;
    final WorkBookingModel? booking = _findBooking(bookingKey);
    if (booking == null) throw const NotFoundException('Booking not found.');
    final BookingObligationModel? advance = _findObligation(
      bookingKey,
      'ADVANCE',
    );
    final int available = advance == null
        ? 0
        : advance.capturedPaise - advance.netRefundedPaise;
    if (amountPaise <= 0 || amountPaise > available) {
      throw const ConflictException(
        'Refund amount exceeds the captured amount.',
      );
    }
    if (reason.trim().length < 3) {
      throw const ValidationFailureException('Enter a reason for this refund.');
    }
    final BookingRefundModel? created = _obligateRefund(
      bookingId: bookingKey,
      amountPaise: amountPaise,
      reason: reason.trim(),
      dedupKey: 'admin_refund:$bookingKey:$key',
      provider: 'razorpay',
      requestedBy: uid,
    );
    final BookingRefundModel refund = created!;
    _recordAdminAudit(
      action: 'refund.request',
      targetType: 'refund_obligation',
      targetId: refund.id,
      reason: reason.trim(),
      metadata: <String, dynamic>{
        'booking_id': bookingKey,
        'amount_paise': amountPaise,
        'provider': 'razorpay',
        'requested_by': uid,
        'approval_required': true,
      },
    );
    final RefundRequestResult result = RefundRequestResult(
      refundId: refund.id,
      bookingId: bookingKey,
      amountPaise: amountPaise,
      status: refund.status,
      provider: 'razorpay',
      requestedBy: uid,
      approvalRequired: true,
    );
    _adminRefundResults[key] = result;
    return result;
  }

  GatewayBatchSummary _settleDueRefunds({required bool reconcileOnly}) {
    final DateTime now = _now();
    final List<Map<String, dynamic>> results = <Map<String, dynamic>>[];
    for (final MapEntry<String, List<BookingRefundModel>> entry
        in _refunds.entries) {
      final List<BookingRefundModel> list = entry.value;
      for (int i = 0; i < list.length; i++) {
        final BookingRefundModel refund = list[i];
        final bool due = reconcileOnly
            ? refund.status == 'PROCESSING'
            : refund.status == 'REQUESTED';
        if (!due) continue;
        if (!reconcileOnly &&
            refund.provider == 'razorpay' &&
            refund.requestedBy != null &&
            (refund.approvedBy == null ||
                refund.approvedBy == refund.requestedBy)) {
          // Phase 5 two-person approval: admin-requested provider refunds
          // stay REQUESTED until a different refund.approve admin approves.
          continue;
        }
        list[i] = refund.copyWith(
          status: 'PROCESSED',
          updatedAt: now,
          processedAt: now,
        );
        final BookingObligationModel? advance = _findObligation(
          entry.key,
          'ADVANCE',
        );
        if (advance != null) {
          final int refunded = advance.netRefundedPaise + refund.amountPaise;
          _replaceObligation(
            entry.key,
            advance.copyWith(
              netRefundedPaise: refunded > advance.capturedPaise
                  ? advance.capturedPaise
                  : refunded,
              status: refunded >= advance.capturedPaise
                  ? 'REFUNDED'
                  : advance.status,
              updatedAt: now,
            ),
          );
        }
        results.add(<String, dynamic>{
          'refund_id': refund.id,
          'ok': true,
          'outcome': 'PROCESSED',
        });
      }
    }
    return GatewayBatchSummary(total: results.length, results: results);
  }

  @override
  Future<GatewayBatchSummary> processDueGatewayRefunds({int limit = 20}) async {
    processDueGatewayRefundsCalls++;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requirePhase3Uid();
    if (!isAdmin) {
      throw const PermissionDeniedException(
        message: 'Only an administrator can process refunds.',
      );
    }
    if (!adminPermissions.contains(AdminPermissions.refundApprove)) {
      throw const PermissionDeniedException(
        message: 'You do not have permission to approve refunds.',
      );
    }
    return _settleDueRefunds(reconcileOnly: false);
  }

  @override
  Future<GatewayBatchSummary> reconcileDueGatewayRefunds({
    int limit = 20,
  }) async {
    reconcileDueGatewayRefundsCalls++;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requirePhase3Uid();
    if (!isAdmin) {
      throw const PermissionDeniedException(
        message: 'Only an administrator can reconcile refunds.',
      );
    }
    if (!adminPermissions.contains(AdminPermissions.paymentReconcile)) {
      throw const PermissionDeniedException(
        message: 'You do not have permission to reconcile refunds.',
      );
    }
    return _settleDueRefunds(reconcileOnly: true);
  }

  @override
  Future<GatewayBatchSummary> reconcileDueGatewayPayments({
    int limit = 20,
  }) async {
    reconcileDueGatewayPaymentsCalls++;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    final String uid = _requirePhase3Uid();
    if (!isAdmin) {
      throw const PermissionDeniedException(
        message: 'Only an administrator can reconcile payments.',
      );
    }
    if (!adminPermissions.contains(AdminPermissions.paymentReconcile)) {
      throw const PermissionDeniedException(
        message: 'You do not have permission to reconcile payments.',
      );
    }
    final List<Map<String, dynamic>> results = <Map<String, dynamic>>[];
    for (final String bookingId in _attempts.keys.toList()) {
      final WorkBookingModel? booking = _findBooking(bookingId);
      if (booking == null) continue;
      for (final BookingAttemptModel attempt in List<BookingAttemptModel>.from(
        _attemptsOf(bookingId),
      )) {
        if (attempt.status != 'RECONCILIATION_REQUIRED') continue;
        if (gatewayReconcileOutcome == 'success') {
          try {
            _allowProviderConfirm = true;
            final PaymentConfirmationResult res = await confirmFakePayment(
              bookingId: bookingId,
              attemptId: attempt.id,
              outcome: FakePaymentOutcome.success,
              requestKey: 'reconcile_due_${attempt.id}_$uid',
            );
            results.add(<String, dynamic>{
              'attempt_id': attempt.id,
              'ok': true,
              'result': res.attemptStatus,
            });
          } catch (error) {
            results.add(<String, dynamic>{
              'attempt_id': attempt.id,
              'ok': false,
              'error': error.toString(),
            });
          } finally {
            _allowProviderConfirm = false;
          }
        } else {
          results.add(<String, dynamic>{
            'attempt_id': attempt.id,
            'ok': true,
            'result': 'RECONCILIATION_REQUIRED',
          });
        }
      }
    }
    return GatewayBatchSummary(total: results.length, results: results);
  }

  @override
  Future<int> expireDueBookings() async {
    expireDueBookingsCalls++;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requirePhase3Uid();
    final DateTime now = _now();
    final List<MapEntry<String, String>> due = <MapEntry<String, String>>[];
    for (final WorkBookingModel booking in bookings) {
      if (!booking.isPhase3) continue;
      final bool holdDue =
          booking.status == WorkerBookingStatus.pendingAdvance &&
          booking.holdExpiresAt != null &&
          !booking.holdExpiresAt!.isAfter(now);
      final bool acceptanceDue =
          booking.status == WorkerBookingStatus.awaitingWorker &&
          booking.acceptanceExpiresAt != null &&
          !booking.acceptanceExpiresAt!.isAfter(now);
      if (holdDue || acceptanceDue) {
        due.add(MapEntry<String, String>(booking.workerProfileId, booking.id));
      }
    }
    due.sort((MapEntry<String, String> a, MapEntry<String, String> b) {
      final int byWorker = a.key.compareTo(b.key);
      if (byWorker != 0) return byWorker;
      return a.value.compareTo(b.value);
    });
    int count = 0;
    for (final MapEntry<String, String> item in due) {
      if (_expireBookingLocked(item.value)) count++;
    }
    for (final String workerId
        in due.map((MapEntry<String, String> e) => e.key).toSet()) {
      _expireForWorker(workerId);
    }
    return count;
  }

  @override
  Future<WorkBookingModel> resolveDispute({
    required String disputeId,
    required DisputeResolutionOutcome outcome,
    required String resolution,
  }) async {
    resolveDisputeCalls++;
    lastResolveDisputeId = disputeId;
    lastResolveOutcome = outcome;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    final String uid = _requirePhase3Uid();
    if (!isAdmin) {
      throw const PermissionDeniedException(
        message: 'Only an administrator can resolve disputes.',
      );
    }
    if (!adminPermissions.contains(AdminPermissions.bookingSupport)) {
      throw const PermissionDeniedException(
        message: 'You do not have permission to resolve disputes.',
      );
    }
    final String disputeKey = disputeId.trim();
    if (disputeKey.isEmpty) {
      throw const NotFoundException('Dispute not found.');
    }
    String note = resolution.trim();
    if (note.length > 1000) note = note.substring(0, 1000);
    if (note.length < 5) {
      throw const ValidationFailureException(
        'Enter a resolution note (at least 5 characters).',
      );
    }
    _FakeDisputeRecord? record;
    for (final _FakeDisputeRecord item in _disputes) {
      if (item.dispute.id == disputeKey) {
        record = item;
        break;
      }
    }
    if (record == null) {
      throw const NotFoundException('Dispute not found.');
    }
    final WorkBookingModel? booking = _findBooking(record.bookingId);
    if (booking == null) {
      throw const NotFoundException('Booking not found.');
    }
    if (record.dispute.status != 'OPEN' &&
        record.dispute.status != 'UNDER_REVIEW') {
      throw const ConflictException('This dispute has already been resolved.');
    }
    if (booking.status != WorkerBookingStatus.disputed) {
      throw const ConflictException('Only a disputed booking can be resolved.');
    }
    final DateTime now = _now();
    if (outcome == DisputeResolutionOutcome.cancel) {
      _cancelBookingLocked(
        bookingId: booking.id,
        newStatus: 'CANCELLED',
        reasonCode: 'DISPUTE_RESOLVED_CANCELLED',
        reasonText: note,
        actorType: 'admin',
        actorId: uid,
      );
    } else {
      final BookingObligationModel? balance = _findObligation(
        booking.id,
        'BALANCE',
      );
      if (balance != null &&
          balance.status != 'CAPTURED' &&
          balance.status != 'WAIVED') {
        throw const ConflictException(
          'The remaining balance must be captured or waived before completing.',
        );
      }
      _mutateBooking(
        booking.id,
        (WorkBookingModel current) => current.copyWith(
          status: WorkerBookingStatus.completed,
          completedAt: now,
          version: current.version + 1,
          updatedAt: now,
        ),
      );
      _releaseReservation(booking.id, booking.workerProfileId, booking.slotId);
      _recordHistory(
        bookingId: booking.id,
        fromStatus: 'DISPUTED',
        toStatus: 'COMPLETED',
        actorType: 'admin',
        actorId: uid,
        reasonCode: 'DISPUTE_RESOLVED_COMPLETED',
        reason: note,
      );
    }

    final BookingDisputeModel oldDispute = record.dispute;
    final BookingDisputeModel resolved = BookingDisputeModel(
      id: oldDispute.id,
      category: oldDispute.category,
      details: oldDispute.details,
      status: 'RESOLVED',
      previousStatus: oldDispute.previousStatus,
      resolution: note,
      createdAt: oldDispute.createdAt,
      updatedAt: now,
      resolvedAt: now,
      assignedTo: oldDispute.assignedTo,
      resolvedBy: uid,
    );
    final int recordIndex = _disputes.indexOf(record);
    _disputes[recordIndex] = _FakeDisputeRecord(
      bookingId: record.bookingId,
      openedBy: record.openedBy,
      dispute: resolved,
    );
    _recordAdminAudit(
      action: 'dispute.resolve',
      targetType: 'dispute',
      targetId: disputeKey,
      reason: note,
      metadata: <String, dynamic>{
        'booking_id': booking.id,
        'outcome': outcome.wireValue,
      },
    );

    _recordHistory(
      bookingId: booking.id,
      fromStatus: 'DISPUTED',
      toStatus: 'DISPUTED',
      actorType: 'admin',
      actorId: uid,
      reasonCode: 'DISPUTE_RESOLVED',
      reason: note,
    );
    _notify(
      userId: booking.customerId,
      bookingId: booking.id,
      templateKey: 'dispute_resolved',
      dedupKey: 'notify:${booking.id}:dispute_resolved:$disputeKey',
      payload: <String, dynamic>{
        'booking_reference': booking.id,
        'dispute_id': disputeKey,
        'outcome': outcome.wireValue,
      },
    );
    _notify(
      userId: booking.workerUserId,
      bookingId: booking.id,
      templateKey: 'dispute_resolved_worker',
      dedupKey: 'notify:${booking.id}:dispute_resolved_worker:$disputeKey',
      payload: <String, dynamic>{
        'booking_reference': booking.id,
        'dispute_id': disputeKey,
        'outcome': outcome.wireValue,
      },
    );

    return _projectPhase3(_findBooking(booking.id)!);
  }

  @override
  Future<String> uploadProfilePhoto({
    required Uint8List bytes,
    required String fileName,
  }) async {
    uploadedFileName = fileName;
    return '${currentUserId ?? 'u1'}/$fileName';
  }

  @override
  String getPublicPhotoUrl(String storagePath) =>
      'https://example.test/work-hire-photos/$storagePath';

  // -------------------------------------------------------------------------
  // Phase 5 admin operations (mirrors supabase/manual/work_hire_phase5_setup.sql)
  // -------------------------------------------------------------------------

  AdminContext _currentAdminContext() {
    if (currentUserId == null) return AdminContext.signedOut;
    if (!isAdmin) return AdminContext.signedOut;
    return AdminContext(
      isAdmin: true,
      permissions: Set<String>.unmodifiable(adminPermissions),
    );
  }

  void _requireAdminPermission(String permission, String message) {
    if (currentUserId == null) {
      throw const PermissionDeniedException(message: 'You must be signed in.');
    }
    if (!isAdmin || !adminPermissions.contains(permission)) {
      throw PermissionDeniedException(message: message);
    }
  }

  void _requireAnyAdminPermission(List<String> permissions, String message) {
    if (currentUserId == null) {
      throw const PermissionDeniedException(message: 'You must be signed in.');
    }
    if (!isAdmin ||
        !permissions.any(
          (String permission) => adminPermissions.contains(permission),
        )) {
      throw PermissionDeniedException(message: message);
    }
  }

  Map<String, dynamic> _sanitizeAuditMetadata(Map<String, dynamic> raw) {
    const Set<String> allowedKeys = <String>{
      'booking_id',
      'payment_attempt_id',
      'dispute_id',
      'case_id',
      'refund_id',
      'worker_id',
      'worker_profile_id',
      'user_id',
      'category_id',
      'permission',
      'granted',
      'slug',
      'active',
      'was_active',
      'status',
      'from_status',
      'to_status',
      'amount_paise',
      'provider',
      'approval_required',
      'outcome',
      'provider_financial_action',
      'requested_by',
      'assigned_to',
      'assigned_name',
      'previous_assignee',
      'kind',
      'role',
      'captured_paise',
      'refunded_paise',
      'commission_paise',
      'estimated_worker_share_paise',
      'resolved_by',
      'private_details_included',
      'support_scope',
    };
    final RegExp blocked = RegExp(
      r'(address|contact|phone|mobile|token|secret|document|bank|identity|notes|password|signature|sample|raw|reason)',
      caseSensitive: false,
    );
    final Map<String, dynamic> clean = <String, dynamic>{};
    for (final MapEntry<String, dynamic> entry in raw.entries) {
      if (clean.length >= 20) break;
      if (!allowedKeys.contains(entry.key) || blocked.hasMatch(entry.key)) {
        continue;
      }
      final Object? value = entry.value;
      if (value is String) {
        clean[entry.key] = value.length > 120 ? value.substring(0, 120) : value;
      } else if (value is num || value is bool || value == null) {
        clean[entry.key] = value;
      }
    }
    return Map<String, dynamic>.unmodifiable(clean);
  }

  void _recordAdminAudit({
    required String action,
    required String targetType,
    required String targetId,
    String? reason,
    Map<String, dynamic> metadata = const <String, dynamic>{},
  }) {
    final String? actorId = currentUserId;
    if (actorId == null) return;
    final String trimmedReason = reason?.trim() ?? '';
    auditEntries.add(
      AdminAuditLogEntry(
        id: ++_auditSeq,
        actorId: actorId,
        actorName: 'Admin',
        action: action,
        targetType: targetType,
        targetId: targetId,
        reason: trimmedReason.isEmpty
            ? null
            : (trimmedReason.length > 500
                  ? trimmedReason.substring(0, 500)
                  : trimmedReason),
        correlationId: 'corr-${_auditSeq.toString().padLeft(4, '0')}',
        metadata: _sanitizeAuditMetadata(metadata),
        createdAt: _now(),
      ),
    );
  }

  @override
  Future<AdminContext> getAdminContext() async {
    adminContextCalls++;
    await _wait();
    if (adminContextError != null) throw adminContextError!;
    final AdminContext context = _currentAdminContext();
    lastAdminContext = context;
    return context;
  }

  int _bookingTotalPaise(WorkBookingModel booking) =>
      booking.totalPaise ?? booking.estimatedTotalPaise;

  String _bookingServiceTitle(WorkBookingModel booking) =>
      booking.serviceTitle.trim().isNotEmpty
      ? booking.serviceTitle
      : booking.workDescription;

  bool _hasOpenReconciliationCase(String bookingId) => reconciliationCases.any(
    (AdminReconciliationCase c) => c.bookingId == bookingId && c.isOpen,
  );

  bool _hasOpenDispute(String bookingId) => _disputes.any(
    (_FakeDisputeRecord r) =>
        r.bookingId == bookingId &&
        (r.dispute.status == 'OPEN' || r.dispute.status == 'UNDER_REVIEW'),
  );

  bool _hasPendingRefund(String bookingId) =>
      (_refunds[bookingId] ?? const <BookingRefundModel>[]).any(
        (BookingRefundModel r) => const <String>{
          'REQUESTED',
          'PROCESSING',
          'RECONCILIATION_REQUIRED',
          'NEEDS_ASSISTANCE',
        }.contains(r.status),
      );

  AdminBookingListItem _adminBookingListItem(WorkBookingModel booking) {
    return AdminBookingListItem(
      id: booking.id,
      status: booking.status.dbValue,
      engineVersion: booking.engineVersion,
      customerName: booking.customerName,
      workerName: booking.workerName,
      workerPrimarySkill: booking.workerPrimarySkill,
      workDate: booking.workDate,
      numberOfDays: booking.numberOfDays,
      totalPaise: _bookingTotalPaise(booking),
      currency: booking.currency,
      serviceTitle: _bookingServiceTitle(booking),
      version: booking.version,
      createdAt: booking.createdAt,
      updatedAt: booking.updatedAt,
      disputed: _hasOpenDispute(booking.id),
      reconciliationRequired: _hasOpenReconciliationCase(booking.id),
      refundPending: _hasPendingRefund(booking.id),
    );
  }

  @override
  Future<AdminBookingListResult> adminListBookings({
    String? status,
    String? query,
    DateTime? from,
    DateTime? to,
    int limit = 50,
    int offset = 0,
  }) async {
    adminListBookingsCalls++;
    lastAdminQuery = query;
    lastAdminStatus = status;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requireAdminPermission(
      AdminPermissions.bookingSupport,
      'You do not have permission to view support bookings.',
    );
    final String? statusFilter = status?.trim().toUpperCase();
    final String queryFilter = query?.trim().toLowerCase() ?? '';
    final List<WorkBookingModel> filtered = bookings.where((
      WorkBookingModel b,
    ) {
      if (statusFilter != null &&
          statusFilter.isNotEmpty &&
          b.status.dbValue != statusFilter) {
        return false;
      }
      if (from != null && b.createdAt.isBefore(from.toUtc())) return false;
      if (to != null && b.createdAt.isAfter(to.toUtc())) return false;
      if (queryFilter.isNotEmpty) {
        final String haystack = <String>[
          b.id,
          b.customerName,
          b.workerName,
          b.workLocation,
          _bookingServiceTitle(b),
        ].join(' ').toLowerCase();
        if (!haystack.contains(queryFilter)) return false;
      }
      return true;
    }).toList();
    filtered.sort((WorkBookingModel a, WorkBookingModel b) {
      final int byCreated = b.createdAt.compareTo(a.createdAt);
      if (byCreated != 0) return byCreated;
      return b.id.compareTo(a.id);
    });
    final int safeLimit = limit.clamp(1, 100);
    final int safeOffset = offset.clamp(0, 5000);
    final List<WorkBookingModel> page = safeOffset >= filtered.length
        ? const <WorkBookingModel>[]
        : filtered.sublist(
            safeOffset,
            (safeOffset + safeLimit) < filtered.length
                ? safeOffset + safeLimit
                : filtered.length,
          );
    return AdminBookingListResult(
      items: page.map(_adminBookingListItem).toList(growable: false),
      hasMore: safeOffset + safeLimit < filtered.length,
    );
  }

  AdminDisputeItem _adminDisputeItem(_FakeDisputeRecord record) {
    final WorkBookingModel? booking = _findBooking(record.bookingId);
    final BookingDisputeModel d = record.dispute;
    return AdminDisputeItem(
      id: d.id,
      bookingId: record.bookingId,
      openedBy: record.openedBy,
      category: d.category,
      details: d.details,
      status: d.status,
      previousStatus: d.previousStatus,
      resolution: d.resolution,
      assignedTo: d.assignedTo,
      resolvedBy: d.resolvedBy,
      resolvedAt: d.resolvedAt,
      createdAt: d.createdAt,
      updatedAt: d.updatedAt,
      bookingStatus: booking?.status.dbValue ?? '',
      customerName: booking?.customerName ?? '',
      workerName: booking?.workerName ?? '',
      workerPrimarySkill: booking?.workerPrimarySkill ?? '',
      totalPaise: booking == null ? 0 : _bookingTotalPaise(booking),
      currency: booking?.currency ?? 'INR',
      assignedName: d.assignedTo == null ? null : 'Admin ${d.assignedTo}',
    );
  }

  @override
  Future<AdminBookingDetail> adminGetBookingDetail(String bookingId) async {
    adminGetBookingDetailCalls++;
    lastAdminBookingId = bookingId;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requireAnyAdminPermission(const <String>[
      AdminPermissions.bookingSupport,
      AdminPermissions.refundRequest,
      AdminPermissions.refundApprove,
      AdminPermissions.paymentReconcile,
    ], 'You do not have permission to view booking support details.');
    final WorkBookingModel? stored = _findBooking(bookingId.trim());
    if (stored == null) {
      throw const NotFoundException('Booking not found.');
    }
    final String id = stored.id;
    final bool hasSupport = adminPermissions.contains(
      AdminPermissions.bookingSupport,
    );
    final WorkBookingModel booking = hasSupport
        ? stored
        : stored.copyWith(
            workDescription: '',
            statusReason: null,
            workLocation: '',
            contactNumber: '',
            additionalInstructions: null,
            serviceScope: '',
            cancellationTerms: '',
            locality: '',
            serviceAddress: null,
            taskNotes: null,
            privateDetailsVisible: false,
          );
    final AdminPrivateDetails? privateDetails = hasSupport
        ? AdminPrivateDetails(
            locality: stored.locality,
            serviceAddress: stored.serviceAddress ?? '',
            contactNumber: stored.contactNumber,
            taskNotes: stored.taskNotes ?? '',
          )
        : null;
    final List<AdminDisputeItem> disputes = _disputes
        .where((_FakeDisputeRecord r) => r.bookingId == id)
        .map((_FakeDisputeRecord r) {
          final AdminDisputeItem item = _adminDisputeItem(r);
          if (hasSupport) return item;
          return AdminDisputeItem(
            id: item.id,
            bookingId: item.bookingId,
            openedBy: item.openedBy,
            category: item.category,
            details: '',
            status: item.status,
            previousStatus: item.previousStatus,
            resolution: null,
            assignedTo: item.assignedTo,
            resolvedBy: item.resolvedBy,
            resolvedAt: item.resolvedAt,
            createdAt: item.createdAt,
            updatedAt: item.updatedAt,
          );
        })
        .toList(growable: false);
    final List<AdminBookingNotification> notificationRows =
        <AdminBookingNotification>[];
    int notificationIndex = 0;
    for (final FakeNotification n in notifications) {
      if (n.bookingId != id) continue;
      notificationRows.add(
        AdminBookingNotification(
          id: 'outbox_${notificationIndex++}',
          userId: n.userId,
          templateKey: n.templateKey,
          status: 'SENT',
          attempts: 1,
          createdAt: booking.updatedAt,
          processedAt: booking.updatedAt,
        ),
      );
    }
    final AdminBookingDetail detail = AdminBookingDetail(
      booking: booking,
      exactDetailsVisible: hasSupport,
      privateDetails: privateDetails,
      flags: AdminBookingFlags(
        disputed: _hasOpenDispute(id),
        reconciliationRequired: _hasOpenReconciliationCase(id),
        refundPending: _hasPendingRefund(id),
        isOwnBooking:
            currentUserId != null &&
            (stored.customerId == currentUserId ||
                stored.workerUserId == currentUserId),
      ),
      timeline: List<BookingTimelineEntry>.unmodifiable(
        (_timelines[id] ?? const <BookingTimelineEntry>[]).map(
          (BookingTimelineEntry t) => hasSupport
              ? t
              : BookingTimelineEntry(
                  id: t.id,
                  fromStatus: t.fromStatus,
                  toStatus: t.toStatus,
                  actorType: t.actorType,
                  actorId: t.actorId,
                  reasonCode: t.reasonCode,
                  reason: null,
                  createdAt: t.createdAt,
                ),
        ),
      ),
      obligations: List<BookingObligationModel>.unmodifiable(
        _obligations[id] ?? const <BookingObligationModel>[],
      ),
      attempts: List<BookingAttemptModel>.unmodifiable(
        _attempts[id] ?? const <BookingAttemptModel>[],
      ),
      refunds: List<BookingRefundModel>.unmodifiable(
        _refunds[id] ?? const <BookingRefundModel>[],
      ),
      disputes: disputes,
      notifications: List<AdminBookingNotification>.unmodifiable(
        notificationRows,
      ),
      permissions: _currentAdminContext(),
    );
    _recordAdminAudit(
      action: 'booking.detail.view',
      targetType: 'booking',
      targetId: id,
      metadata: <String, dynamic>{
        'private_details_included': hasSupport,
        'support_scope': hasSupport,
      },
    );
    return detail;
  }

  @override
  Future<AdminPaymentListResult> adminListPayments({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    adminListPaymentsCalls++;
    lastAdminStatus = status;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requireAdminPermission(
      AdminPermissions.paymentReconcile,
      'You do not have permission to view payments.',
    );
    final String? statusFilter = status?.trim().toUpperCase();
    final List<AdminPaymentItem> items = <AdminPaymentItem>[];
    for (final MapEntry<String, List<BookingAttemptModel>> entry
        in _attempts.entries) {
      final WorkBookingModel? booking = _findBooking(entry.key);
      for (final BookingAttemptModel attempt in entry.value) {
        if (statusFilter != null &&
            statusFilter.isNotEmpty &&
            attempt.status != statusFilter) {
          continue;
        }
        items.add(
          AdminPaymentItem(
            id: attempt.id,
            bookingId: entry.key,
            purpose: attempt.purpose,
            amountPaise: attempt.amountPaise,
            currency: attempt.currency,
            provider: attempt.provider,
            providerOrderId: attempt.providerOrderId,
            providerPaymentId: attempt.providerPaymentId,
            providerStatus: attempt.providerStatus,
            status: attempt.status,
            failureCode: attempt.failureCode,
            failureReason: attempt.failureReason,
            reconciliationReason: attempt.reconciliationReason,
            authorizedAt: attempt.authorizedAt,
            capturedAt: attempt.capturedAt,
            lastVerifiedAt: attempt.lastVerifiedAt,
            createdAt: attempt.createdAt,
            updatedAt: attempt.updatedAt,
            bookingStatus: booking?.status.dbValue ?? '',
            customerName: booking?.customerName ?? '',
            workerName: booking?.workerName ?? '',
            hasOpenCase: _hasOpenReconciliationCase(entry.key),
          ),
        );
      }
    }
    items.sort((AdminPaymentItem a, AdminPaymentItem b) {
      final int byCreated = b.createdAt.compareTo(a.createdAt);
      if (byCreated != 0) return byCreated;
      return b.id.compareTo(a.id);
    });
    final int safeLimit = limit.clamp(1, 100);
    final int safeOffset = offset.clamp(0, 5000);
    final List<AdminPaymentItem> page = safeOffset >= items.length
        ? const <AdminPaymentItem>[]
        : items.sublist(
            safeOffset,
            (safeOffset + safeLimit) < items.length
                ? safeOffset + safeLimit
                : items.length,
          );
    return AdminPaymentListResult(
      items: page,
      hasMore: safeOffset + safeLimit < items.length,
      paymentMode: 'test',
      payoutsEnabled: false,
    );
  }

  @override
  Future<AdminReconciliationCaseListResult> adminListReconciliationCases({
    String status = 'OPEN',
    int limit = 50,
  }) async {
    adminListReconciliationCasesCalls++;
    lastAdminStatus = status;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requireAdminPermission(
      AdminPermissions.paymentReconcile,
      'You do not have permission to view payment reconciliation.',
    );
    final String normalized = status.trim().toUpperCase();
    final List<AdminReconciliationCase> filtered = reconciliationCases.where((
      AdminReconciliationCase c,
    ) {
      if (normalized == 'ALL' || normalized.isEmpty) return true;
      return c.status == normalized;
    }).toList();
    filtered.sort((AdminReconciliationCase a, AdminReconciliationCase b) {
      final int byCreated = b.createdAt.compareTo(a.createdAt);
      if (byCreated != 0) return byCreated;
      return b.id.compareTo(a.id);
    });
    final int safeLimit = limit.clamp(1, 100);
    return AdminReconciliationCaseListResult(
      items: filtered.take(safeLimit).toList(growable: false),
      hasMore: filtered.length > safeLimit,
    );
  }

  @override
  Future<AdminReconciliationCase> adminResolveReconciliationCase({
    required String caseId,
    required String note,
    String? correlationId,
  }) async {
    adminResolveReconciliationCaseCalls++;
    lastResolvedCaseId = caseId;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requireAdminPermission(
      AdminPermissions.paymentReconcile,
      'You do not have permission to resolve reconciliation cases.',
    );
    final String id = caseId.trim();
    final String trimmedNote = note.trim();
    if (trimmedNote.length < 3) {
      throw const ValidationFailureException(
        'Enter a note explaining how this case was checked (at least 3 characters).',
      );
    }
    final int index = reconciliationCases.indexWhere(
      (AdminReconciliationCase c) => c.id == id,
    );
    if (index < 0) {
      throw const NotFoundException('Reconciliation case not found.');
    }
    final AdminReconciliationCase current = reconciliationCases[index];
    if (!current.isOpen) return current;
    final DateTime now = _now();
    final AdminReconciliationCase updated = AdminReconciliationCase(
      id: current.id,
      bookingId: current.bookingId,
      paymentAttemptId: current.paymentAttemptId,
      refundObligationId: current.refundObligationId,
      gatewayEventId: current.gatewayEventId,
      provider: current.provider,
      kind: current.kind,
      providerPaymentId: current.providerPaymentId,
      providerRefundId: current.providerRefundId,
      amountPaise: current.amountPaise,
      details: current.details,
      status: 'RESOLVED',
      resolutionNote: trimmedNote,
      resolvedBy: currentUserId,
      resolvedAt: now,
      createdAt: current.createdAt,
      updatedAt: now,
      bookingStatus: current.bookingStatus,
      customerName: current.customerName,
      workerName: current.workerName,
    );
    reconciliationCases[index] = updated;
    _recordAdminAudit(
      action: 'payment.reconciliation.resolve',
      targetType: 'reconciliation_case',
      targetId: id,
      reason: trimmedNote,
      metadata: <String, dynamic>{
        'booking_id': updated.bookingId,
        'kind': updated.kind,
        'provider': updated.provider,
      },
    );
    return updated;
  }

  @override
  Future<AdminRefundListResult> adminListRefunds({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    adminListRefundsCalls++;
    lastAdminStatus = status;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requireAnyAdminPermission(const <String>[
      AdminPermissions.refundRequest,
      AdminPermissions.refundApprove,
      AdminPermissions.paymentReconcile,
    ], 'You do not have permission to view refunds.');
    final String? statusFilter = status?.trim().toUpperCase();
    final String? uid = currentUserId;
    final bool canApprovePermission = adminPermissions.contains(
      AdminPermissions.refundApprove,
    );
    final List<AdminRefundItem> items = <AdminRefundItem>[];
    for (final MapEntry<String, List<BookingRefundModel>> entry
        in _refunds.entries) {
      final WorkBookingModel? booking = _findBooking(entry.key);
      for (final BookingRefundModel refund in entry.value) {
        if (statusFilter != null &&
            statusFilter.isNotEmpty &&
            refund.status != statusFilter) {
          continue;
        }
        final bool needsApproval =
            refund.provider == 'razorpay' &&
            refund.status == 'REQUESTED' &&
            refund.requestedBy != null &&
            refund.approvedBy == null;
        final bool canApprove =
            canApprovePermission && needsApproval && refund.requestedBy != uid;
        items.add(
          AdminRefundItem(
            id: refund.id,
            bookingId: entry.key,
            paymentAttemptId: refund.paymentAttemptId,
            amountPaise: refund.amountPaise,
            reason: refund.reason,
            status: refund.status,
            provider: refund.provider,
            providerPaymentId: refund.providerPaymentId,
            providerRefundId: refund.providerRefundId,
            providerStatus: refund.providerStatus,
            operationKey: refund.operationKey,
            failureReason: refund.failureReason,
            attemptCount: refund.attemptCount,
            requestedBy: refund.requestedBy,
            approvedBy: refund.approvedBy,
            approvedAt: refund.approvedAt,
            approvalNote: refund.approvalNote,
            createdAt: refund.createdAt,
            updatedAt: refund.updatedAt,
            processedAt: refund.processedAt,
            bookingStatus: booking?.status.dbValue ?? '',
            customerName: booking?.customerName ?? '',
            workerName: booking?.workerName ?? '',
            needsApproval: needsApproval,
            canApprove: canApprove,
          ),
        );
      }
    }
    items.sort((AdminRefundItem a, AdminRefundItem b) {
      final int byCreated = b.createdAt.compareTo(a.createdAt);
      if (byCreated != 0) return byCreated;
      return b.id.compareTo(a.id);
    });
    final int safeLimit = limit.clamp(1, 100);
    final int safeOffset = offset.clamp(0, 5000);
    final List<AdminRefundItem> page = safeOffset >= items.length
        ? const <AdminRefundItem>[]
        : items.sublist(
            safeOffset,
            (safeOffset + safeLimit) < items.length
                ? safeOffset + safeLimit
                : items.length,
          );
    return AdminRefundListResult(
      items: page,
      hasMore: safeOffset + safeLimit < items.length,
    );
  }

  @override
  Future<AdminRefundApprovalResult> adminApproveRefund({
    required String refundId,
    String? note,
    String? correlationId,
  }) async {
    adminApproveRefundCalls++;
    lastApprovedRefundId = refundId;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requireAdminPermission(
      AdminPermissions.refundApprove,
      'You do not have permission to approve refunds.',
    );
    final String uid = currentUserId!;
    final String id = refundId.trim();
    String? bookingKey;
    int index = -1;
    for (final MapEntry<String, List<BookingRefundModel>> entry
        in _refunds.entries) {
      final int found = entry.value.indexWhere(
        (BookingRefundModel r) => r.id == id,
      );
      if (found >= 0) {
        bookingKey = entry.key;
        index = found;
        break;
      }
    }
    if (bookingKey == null || index < 0) {
      throw const NotFoundException('Refund not found.');
    }
    final BookingRefundModel current = _refunds[bookingKey]![index];
    if (current.status != 'REQUESTED') {
      throw const ConflictException('Only a requested refund can be approved.');
    }
    if (current.provider != 'razorpay') {
      throw const ValidationFailureException(
        'Only provider refunds need approval.',
      );
    }
    if (current.requestedBy == null) {
      throw const ConflictException(
        'This refund is automatic and does not need approval.',
      );
    }
    AdminRefundApprovalResult resultFor(BookingRefundModel refund) {
      return AdminRefundApprovalResult(
        id: refund.id,
        bookingId: bookingKey!,
        status: refund.status,
        requestedBy: refund.requestedBy,
        approvedBy: refund.approvedBy,
        approvedAt: refund.approvedAt,
        approvalNote: refund.approvalNote,
      );
    }

    if (current.approvedBy != null) {
      if (current.approvedBy == uid) return resultFor(current);
      throw const ConflictException(
        'This refund has already been approved by another administrator.',
      );
    }
    if (current.requestedBy == uid) {
      throw const PermissionDeniedException(
        message: 'A different administrator must approve this refund.',
      );
    }
    final DateTime now = _now();
    final String trimmedNote = note?.trim() ?? '';
    final BookingRefundModel approved = current.copyWith(
      approvedBy: uid,
      approvedAt: now,
      approvalNote: trimmedNote.isEmpty ? null : trimmedNote,
      updatedAt: now,
    );
    _refunds[bookingKey]![index] = approved;
    _recordAdminAudit(
      action: 'refund.approve',
      targetType: 'refund_obligation',
      targetId: id,
      reason: trimmedNote.isEmpty ? null : trimmedNote,
      metadata: <String, dynamic>{
        'booking_id': bookingKey,
        'amount_paise': approved.amountPaise,
        'requested_by': approved.requestedBy,
        'provider': approved.provider,
      },
    );
    return resultFor(approved);
  }

  @override
  Future<AdminDisputeListResult> adminListDisputes({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    adminListDisputesCalls++;
    lastAdminStatus = status;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requireAdminPermission(
      AdminPermissions.bookingSupport,
      'You do not have permission to view disputes.',
    );
    final String? statusFilter = status?.trim().toUpperCase();
    final List<_FakeDisputeRecord> filtered = _disputes.where((
      _FakeDisputeRecord record,
    ) {
      if (statusFilter != null &&
          statusFilter.isNotEmpty &&
          record.dispute.status != statusFilter) {
        return false;
      }
      return true;
    }).toList();
    filtered.sort((_FakeDisputeRecord a, _FakeDisputeRecord b) {
      final int byCreated = b.dispute.createdAt.compareTo(a.dispute.createdAt);
      if (byCreated != 0) return byCreated;
      return b.dispute.id.compareTo(a.dispute.id);
    });
    final int safeLimit = limit.clamp(1, 100);
    final int safeOffset = offset.clamp(0, 5000);
    final List<_FakeDisputeRecord> page = safeOffset >= filtered.length
        ? const <_FakeDisputeRecord>[]
        : filtered.sublist(
            safeOffset,
            (safeOffset + safeLimit) < filtered.length
                ? safeOffset + safeLimit
                : filtered.length,
          );
    return AdminDisputeListResult(
      items: page.map(_adminDisputeItem).toList(growable: false),
      hasMore: safeOffset + safeLimit < filtered.length,
    );
  }

  @override
  Future<AdminDisputeItem> adminAssignDispute({
    required String disputeId,
    String? assigneeId,
    String? correlationId,
  }) async {
    adminAssignDisputeCalls++;
    lastAssignedDisputeId = disputeId;
    lastAssigneeId = assigneeId;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requireAdminPermission(
      AdminPermissions.bookingSupport,
      'You do not have permission to assign dispute cases.',
    );
    final int index = _disputes.indexWhere(
      (_FakeDisputeRecord r) => r.dispute.id == disputeId.trim(),
    );
    if (index < 0) {
      throw const NotFoundException('Dispute not found.');
    }
    final _FakeDisputeRecord record = _disputes[index];
    if (record.dispute.status == 'RESOLVED') {
      throw const ConflictException('Resolved disputes cannot be reassigned.');
    }
    final String? normalizedAssignee = assigneeId?.trim().isEmpty ?? true
        ? null
        : assigneeId!.trim();
    if (normalizedAssignee != null &&
        (usersWithoutSupportPermission.contains(normalizedAssignee) ||
            (normalizedAssignee != currentUserId &&
                usersWithoutSupportPermission.contains('ANY_NON_SUPPORT')))) {
      throw const ValidationFailureException(
        'Choose an administrator with booking support permission.',
      );
    }
    final DateTime now = _now();
    final BookingDisputeModel oldDispute = record.dispute;
    final String nextStatus = normalizedAssignee == null
        ? oldDispute.status
        : (oldDispute.status == 'OPEN' ? 'UNDER_REVIEW' : oldDispute.status);
    final BookingDisputeModel updated = BookingDisputeModel(
      id: oldDispute.id,
      category: oldDispute.category,
      details: oldDispute.details,
      status: nextStatus,
      previousStatus: oldDispute.previousStatus,
      resolution: oldDispute.resolution,
      createdAt: oldDispute.createdAt,
      updatedAt: now,
      resolvedAt: oldDispute.resolvedAt,
      assignedTo: normalizedAssignee,
      resolvedBy: oldDispute.resolvedBy,
    );
    _disputes[index] = _FakeDisputeRecord(
      bookingId: record.bookingId,
      openedBy: record.openedBy,
      dispute: updated,
    );
    _recordAdminAudit(
      action: 'dispute.assign',
      targetType: 'dispute',
      targetId: updated.id,
      metadata: <String, dynamic>{
        'booking_id': record.bookingId,
        'previous_assignee': oldDispute.assignedTo,
        'assigned_to': normalizedAssignee,
      },
    );
    return _adminDisputeItem(_disputes[index]);
  }

  @override
  Future<AdminPayoutReadiness> adminListPayoutReadiness({
    int limit = 50,
    int offset = 0,
  }) async {
    adminListPayoutReadinessCalls++;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requireAdminPermission(
      AdminPermissions.paymentReconcile,
      'You do not have permission to view payout readiness.',
    );
    final List<WorkBookingModel> completed = bookings
        .where(
          (WorkBookingModel b) =>
              b.status == WorkerBookingStatus.completed && b.isPhase3,
        )
        .toList();
    completed.sort((WorkBookingModel a, WorkBookingModel b) {
      final DateTime? aDone = a.completedAt;
      final DateTime? bDone = b.completedAt;
      if (aDone == null && bDone != null) return 1;
      if (aDone != null && bDone == null) return -1;
      if (aDone != null && bDone != null) {
        final int byDone = bDone.compareTo(aDone);
        if (byDone != 0) return byDone;
      }
      return b.id.compareTo(a.id);
    });
    final List<AdminPayoutReadinessItem> items = completed
        .map((WorkBookingModel booking) {
          int captured = 0;
          int refunded = 0;
          for (final BookingObligationModel obligation
              in _obligations[booking.id] ?? const <BookingObligationModel>[]) {
            captured += obligation.capturedPaise > 0
                ? obligation.capturedPaise
                : 0;
            refunded += obligation.netRefundedPaise > 0
                ? obligation.netRefundedPaise
                : 0;
          }
          final int commission = booking.commissionPaise ?? 0;
          final int rawShare = captured - refunded - commission;
          return AdminPayoutReadinessItem(
            bookingId: booking.id,
            bookingStatus: booking.status.dbValue,
            workerProfileId: booking.workerProfileId,
            workerName: booking.workerName,
            workerPrimarySkill: booking.workerPrimarySkill,
            customerName: booking.customerName,
            completedAt: booking.completedAt,
            version: booking.version,
            capturedPaise: captured,
            refundedPaise: refunded,
            commissionPaise: commission,
            estimatedWorkerSharePaise: rawShare < 0 ? 0 : rawShare,
            onboardingRef: null,
            onboardingStatus: 'DEFERRED_NO_DOCUMENT_COLLECTION',
            transferStatus: 'NOT_ELIGIBLE',
            note: 'estimate_only',
          );
        })
        .toList(growable: false);
    final int safeLimit = limit.clamp(1, 100);
    final int safeOffset = offset.clamp(0, 5000);
    final List<AdminPayoutReadinessItem> page = safeOffset >= items.length
        ? const <AdminPayoutReadinessItem>[]
        : items.sublist(
            safeOffset,
            (safeOffset + safeLimit) < items.length
                ? safeOffset + safeLimit
                : items.length,
          );
    return AdminPayoutReadiness(
      settings: AdminPayoutSettings(
        provider: payoutSettings.provider,
        paymentMode: payoutSettings.paymentMode,
        livePaymentsEnabled: false,
        payoutsEnabled: false,
      ),
      privacyNotice: const AdminPayoutPrivacyNotice(
        identityDocumentsCollected: false,
        bankDocumentsCollected: false,
        onboardingStatus: 'DEFERRED_NO_DOCUMENT_COLLECTION',
      ),
      items: page,
      hasMore: safeOffset + safeLimit < items.length,
    );
  }

  @override
  Future<AdminAuditLogResult> adminListAuditLog({
    int limit = 50,
    int? beforeId,
  }) async {
    adminListAuditLogCalls++;
    await _wait();
    if (phase3Error != null) throw phase3Error!;
    _requireAdminPermission(
      AdminPermissions.auditRead,
      'You do not have permission to view the audit log.',
    );
    final int safeLimit = limit.clamp(1, 100);
    final List<AdminAuditLogEntry> filtered = auditEntries
        .where((AdminAuditLogEntry e) => beforeId == null || e.id < beforeId)
        .toList();
    filtered.sort((AdminAuditLogEntry a, AdminAuditLogEntry b) {
      final int byCreated = b.createdAt.compareTo(a.createdAt);
      if (byCreated != 0) return byCreated;
      return b.id.compareTo(a.id);
    });
    final List<AdminAuditLogEntry> page = filtered
        .take(safeLimit)
        .toList(growable: false);
    final bool hasMore = filtered.length > safeLimit;
    return AdminAuditLogResult(
      items: page,
      hasMore: hasMore,
      nextBeforeId: hasMore && page.isNotEmpty ? page.last.id : null,
    );
  }
}

class _FakeWorkerView {
  const _FakeWorkerView({
    required this.id,
    required this.userId,
    required this.fullName,
    required this.primarySkill,
    required this.workLocation,
    required this.approved,
    required this.available,
  });

  final String id;
  final String userId;
  final String fullName;
  final String primarySkill;
  final String workLocation;
  final bool approved;
  final bool available;
}

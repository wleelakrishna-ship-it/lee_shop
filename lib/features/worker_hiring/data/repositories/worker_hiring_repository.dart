import 'dart:typed_data';

import '../../domain/booking_engine_action.dart';
import '../../domain/work_booking_engine_input.dart';
import '../../domain/work_booking_input.dart';
import '../../domain/worker_booking_action.dart';
import '../../domain/worker_profile_input.dart';
import '../../domain/worker_verification_status.dart';
import '../models/public_worker_profile_model.dart';
import '../models/public_worker_search_result.dart';
import '../models/work_admin_models.dart';
import '../models/work_booking_list_item.dart';
import '../models/work_booking_model.dart';
import '../models/work_category_model.dart';
import '../models/work_payment_engine_models.dart';
import '../models/work_payment_model.dart';
import '../models/work_quote_model.dart';
import '../models/worker_profile_model.dart';
import '../models/worker_service_model.dart';
import '../models/worker_slot_model.dart';
import '../../domain/work_category_input.dart';
import '../../domain/worker_service_input.dart';
import '../../domain/worker_slot_input.dart';

/// Contract for Work Hire data access.
///
/// Every method is backed by row-level security and the `work_hire_*` triggers
/// in `supabase/manual/work_hire_setup.sql`; the client never decides
/// verification status, ownership or review metadata.
abstract class WorkerHiringRepository {
  /// Auth user id of the signed-in account, or null when signed out.
  String? get currentUserId;

  /// The signed-in user's own worker profile, or null if none exists yet.
  Future<WorkerProfileModel?> getMyWorkerProfile();

  /// Creates or updates the signed-in worker's own profile.
  ///
  /// Inserts start as `PENDING`; editing an approved/rejected profile resets
  /// it to `PENDING` through the database trigger.
  Future<WorkerProfileModel> saveProfile(WorkerProfileInput input);

  /// Toggles availability for the signed-in worker's own profile.
  Future<WorkerProfileModel> setAvailability({required bool isAvailable});

  /// Admin verification queue, filtered by status when provided.
  Future<List<WorkerProfileModel>> listProfiles({
    Set<WorkerVerificationStatus>? statuses,
  });

  /// Admin moderation: approve, reject or suspend a worker profile.
  Future<WorkerProfileModel> setWorkerStatus({
    required String workerId,
    required WorkerAdminAction action,
    String? reason,
  });

  /// Searches the safe `public.worker_public_profiles` view.
  ///
  /// [page] is zero-based. Only approved, available workers are returned and
  /// salary bounds are inclusive integer paise. [skill] matches either the
  /// primary skill or one of the additional skills.
  Future<PublicWorkerSearchResult> searchPublicWorkers({
    String? skill,
    String? locationQuery,
    int? minSalaryPaise,
    int? maxSalaryPaise,
    int page = 0,
    int pageSize = 10,
  });

  /// Loads one public worker profile, or null when not publicly listed.
  Future<PublicWorkerProfileModel?> getPublicWorker(String id);

  /// Active Work Hire service categories from `public.work_categories`.
  ///
  /// Pass [activeOnly] false for the admin screen; RLS still limits
  /// non-admins to active rows and admin writes are enforced server-side.
  Future<List<WorkCategoryModel>> listWorkCategories({bool activeOnly = true});

  /// Admin-only: creates a service category. No hard delete exists; set
  /// [WorkCategoryInput.active] to false to retire one.
  Future<WorkCategoryModel> createWorkCategory(WorkCategoryInput input);

  /// Admin-only: updates a service category (slug, name, ordering, active).
  Future<WorkCategoryModel> updateWorkCategory(
    String categoryId,
    WorkCategoryInput input,
  );

  /// Signed-in worker's own services, including inactive ones.
  Future<List<WorkerServiceModel>> listMyWorkerServices();

  /// Signed-in worker creates a fixed-price service for their own profile.
  Future<WorkerServiceModel> createMyWorkerService(WorkerServiceInput input);

  /// Signed-in worker updates one of their own services. Changes affect
  /// future quotes only; existing bookings keep snapshots.
  Future<WorkerServiceModel> updateMyWorkerService(
    String serviceId,
    WorkerServiceInput input,
  );

  /// Signed-in worker's own availability slots, including reserved and past.
  Future<List<WorkerSlotModel>> listMyWorkerSlots();

  /// Signed-in worker creates a future availability slot.
  Future<WorkerSlotModel> createMyWorkerSlot(WorkerSlotInput input);

  /// Signed-in worker deactivates a future, unreserved slot.
  Future<WorkerSlotModel> deactivateMyWorkerSlot(String slotId);

  /// Active services for a publicly listed worker from
  /// `public.worker_public_services`.
  Future<List<WorkerServiceModel>> listPublicWorkerServices(String workerId);

  /// Future unreserved slots for a publicly listed worker from
  /// `public.worker_public_slots`.
  Future<List<WorkerSlotModel>> listPublicWorkerSlots(String workerId);

  /// Creates a hire request against a public worker.
  ///
  /// Customer identity, worker snapshots, daily salary, estimated total and
  /// initial `PENDING` status are filled by database triggers. The matching
  /// `work_payments` row is created automatically by the database as well.
  Future<WorkBookingModel> createBooking(WorkBookingInput input);

  /// Loads a booking visible to the signed-in participant, or null when it
  /// does not exist or is hidden by row-level security.
  Future<WorkBookingModel?> getBooking(String id);

  /// Customer-side booking list, newest first, with each booking's payment.
  Future<List<WorkBookingListItem>> listMyBookings();

  /// Worker-side incoming request list, newest first, with each payment.
  Future<List<WorkBookingListItem>> listMyWorkRequests();

  /// Applies a guarded lifecycle transition to a booking.
  ///
  /// [reason] is required for [WorkerBookingAction.reject] and ignored for
  /// other actions. Ownership, allowed transition and snapshot immutability
  /// are enforced by the database trigger and RLS policies.
  Future<WorkBookingModel> updateBookingStatus({
    required String bookingId,
    required WorkerBookingAction action,
    String? reason,
  });

  /// Loads the payment record for a booking visible to the signed-in
  /// participant, or null when it does not exist or is hidden by RLS.
  Future<WorkPaymentModel?> getPayment(String bookingId);

  /// Marks a pending booking payment as received for the assigned worker.
  ///
  /// Only `status` and optional `confirmation_details` are written. Amount,
  /// method, participants and receipt metadata are enforced by the database
  /// trigger and RLS policies.
  Future<WorkPaymentModel> markPaymentReceived({
    required String bookingId,
    String? confirmationDetails,
  });

  /// Uploads a public profile photo into the caller's own storage folder and
  /// returns the storage path inside the `work-hire-photos` bucket.
  Future<String> uploadProfilePhoto({
    required Uint8List bytes,
    required String fileName,
  });

  /// Public URL for a stored profile photo path.
  String getPublicPhotoUrl(String storagePath);

  // ---------------------------------------------------------------------------
  // Phase 3 booking engine (RPC-backed; server owns all money/lifecycle rules)
  // ---------------------------------------------------------------------------

  /// Server-computed quote for a worker/service/slot selection.
  ///
  /// All amounts are integer paise. Stale slots or overlapping reservations
  /// surface as conflicts; the client must display the returned snapshot and
  /// never compute totals itself.
  Future<WorkQuoteModel> previewWorkQuote({
    required String workerId,
    required String serviceId,
    required String slotId,
  });

  /// Atomically reserves the slot, persists the immutable quote and creates a
  /// `PENDING_ADVANCE` booking with an advance payment obligation.
  ///
  /// [WorkBookingReserveInput.requestKey] makes retries idempotent; reusing a
  /// key with a different payload is rejected as a conflict.
  Future<WorkBookingModel> createPhase3Booking(WorkBookingReserveInput input);

  /// Applies a Phase 3 lifecycle action through the authoritative RPC.
  ///
  /// [requestKey] should be stable across retries of the same logical action.
  Future<WorkBookingModel> performPhase3BookingAction({
    required String bookingId,
    required BookingEngineAction action,
    String? reason,
    String? requestKey,
    int? expectedVersion,
    DisputeCategory? disputeCategory,
  });

  /// Creates or reuses the local test payment attempt for [purpose].
  Future<PaymentOrderModel> createPaymentOrder({
    required String bookingId,
    required PaymentPurpose purpose,
    required String requestKey,
  });

  /// Server-verifies a TEST-ONLY fake gateway outcome and returns the
  /// authoritative booking state plus attempt status (never trusts callback).
  Future<PaymentConfirmationResult> confirmFakePayment({
    required String bookingId,
    required String attemptId,
    required FakePaymentOutcome outcome,
    required String requestKey,
  });

  /// Phase 4: creates/reuses a provider payment attempt through the
  /// `work-hire-payments` Edge Function (`action=create_order`). Only test-mode
  /// Razorpay orders are returned by the backend; no provider secret is ever
  /// sent to the app.
  Future<PaymentOrderModel> createGatewayOrder({
    required String bookingId,
    required PaymentPurpose purpose,
    required String requestKey,
  });

  /// Phase 4: submits Razorpay checkout fields for server-side signature and
  /// capture verification (`action=verify`). The SDK callback is never trusted
  /// alone.
  Future<PaymentConfirmationResult> verifyGatewayPayment({
    required String bookingId,
    required String attemptId,
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
    required String requestKey,
  });

  /// Phase 4: asks the backend to reconcile an attempt with the provider
  /// (`action=reconcile`) after a lost/failed/external-wallet/unknown callback.
  Future<PaymentConfirmationResult> reconcileGatewayPayment({
    required String bookingId,
    required String attemptId,
    required String requestKey,
  });

  /// Phase 4: admin-only refund request (`action=admin_refund`).
  Future<RefundRequestResult> requestAdminRefund({
    required String bookingId,
    required int amountPaise,
    required String reason,
    required String requestKey,
  });

  /// Phase 4: admin/service-only reconciliation sweeps.
  Future<GatewayBatchSummary> reconcileDueGatewayPayments({int limit = 20});
  Future<GatewayBatchSummary> processDueGatewayRefunds({int limit = 20});
  Future<GatewayBatchSummary> reconcileDueGatewayRefunds({int limit = 20});

  /// Expires due hold/acceptance deadlines and releases elapsed reservations.
  /// Returns the number of bookings expired by this call.
  Future<int> expireDueBookings();

  /// Admin-only: resolves an open dispute as CANCEL or COMPLETE.
  Future<WorkBookingModel> resolveDispute({
    required String disputeId,
    required DisputeResolutionOutcome outcome,
    required String resolution,
  });

  // ---------------------------------------------------------------------------
  // Phase 5 admin operations (permission-gated, audited server-side RPCs)
  // ---------------------------------------------------------------------------

  /// Signed-in admin identity and least-privilege permissions from
  /// `work_hire_admin_context`; non-admins receive an empty context.
  Future<AdminContext> getAdminContext();

  /// Permission-gated booking support list (`booking.support`).
  Future<AdminBookingListResult> adminListBookings({
    String? status,
    String? query,
    DateTime? from,
    DateTime? to,
    int limit = 50,
    int offset = 0,
  });

  /// Permission-gated booking detail; exact address/contact/notes are only
  /// present when the caller holds `booking.support`.
  Future<AdminBookingDetail> adminGetBookingDetail(String bookingId);

  /// Payment operations list (`payment.reconcile`); test-mode only.
  Future<AdminPaymentListResult> adminListPayments({
    String? status,
    int limit = 50,
    int offset = 0,
  });

  /// Reconciliation cases (`payment.reconcile`).
  Future<AdminReconciliationCaseListResult> adminListReconciliationCases({
    String status = 'OPEN',
    int limit = 50,
  });

  /// Resolves one reconciliation case with a required note
  /// (`payment.reconcile`).
  Future<AdminReconciliationCase> adminResolveReconciliationCase({
    required String caseId,
    required String note,
    String? correlationId,
  });

  /// Refund operations list (`refund.request`, `refund.approve` or
  /// `payment.reconcile`).
  Future<AdminRefundListResult> adminListRefunds({
    String? status,
    int limit = 50,
    int offset = 0,
  });

  /// Approves an admin-requested provider refund; the approver must hold
  /// `refund.approve` and differ from the requester.
  Future<AdminRefundApprovalResult> adminApproveRefund({
    required String refundId,
    String? note,
    String? correlationId,
  });

  /// Dispute queue list (`booking.support`).
  Future<AdminDisputeListResult> adminListDisputes({
    String? status,
    int limit = 50,
    int offset = 0,
  });

  /// Assigns or clears a dispute assignee (`booking.support`).
  Future<AdminDisputeItem> adminAssignDispute({
    required String disputeId,
    String? assigneeId,
    String? correlationId,
  });

  /// Read-only payout readiness visibility/planning (`payment.reconcile`).
  Future<AdminPayoutReadiness> adminListPayoutReadiness({
    int limit = 50,
    int offset = 0,
  });

  /// Redacted immutable admin audit log (`audit.read`).
  Future<AdminAuditLogResult> adminListAuditLog({
    int limit = 50,
    int? beforeId,
  });
}

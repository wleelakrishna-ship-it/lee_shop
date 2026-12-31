import 'package:lee_shop/features/worker_hiring/data/models/public_worker_profile_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_payment_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_service_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_slot_model.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/work_booking_engine_input.dart';

import 'fake_worker_hiring_repository.dart';

const String kP3PolicyVersion = 'mvp-test-v1';
const String kP3CustomerId = 'u1';
const String kP3WorkerId = 'w1';
const String kP3WorkerUserId = 'worker_user_w1';
const String kP3ServiceId = 's1';
const String kP3SlotId = 'sl1';
const String kP3Locality = 'Velachery, Chennai';
const String kP3Address = '12, 3rd Cross Street, Velachery, Chennai 600042';
const String kP3Contact = '9876543210';
const String kP3Notes = 'Fix the bedroom switchboard and fan regulator.';

/// Test fixture for Phase 3 booking-engine flows.
///
/// Seeds an approved worker with one 90-minute service (₹500 by default) and
/// one matching unreserved slot two days after the fixed test clock.
class Phase3Env {
  Phase3Env({
    String currentUserId = kP3CustomerId,
    bool isAdmin = false,
    int pricePaise = 50000,
    int durationMinutes = 90,
    DateTime? now,
    Duration lead = const Duration(days: 2),
    bool slotReserved = false,
    bool workerAvailable = true,
  }) : clockNow = now ?? DateTime.utc(2026, 6, 1, 8) {
    slotStart = clockNow.add(lead);
    slotEnd = slotStart.add(Duration(minutes: durationMinutes));
    repo = FakeWorkerHiringRepository(
      currentUserId: currentUserId,
      isAdmin: isAdmin,
      clock: () => clockNow,
      publicWorkers: <PublicWorkerProfileModel>[
        fakePublicWorker(
          id: kP3WorkerId,
          fullName: 'Ravi Kumar',
          primarySkill: 'Electrician',
          isAvailable: workerAvailable,
        ),
      ],
      publicServices: <WorkerServiceModel>[
        fakeWorkerService(
          id: kP3ServiceId,
          workerId: kP3WorkerId,
          title: 'Wiring check',
          scopeDescription: 'Inspect and fix wiring faults in one room.',
          pricePaise: pricePaise,
          durationMinutes: durationMinutes,
        ),
      ],
      publicSlots: <WorkerSlotModel>[
        fakeWorkerSlot(
          id: kP3SlotId,
          workerId: kP3WorkerId,
          startsAt: slotStart,
          endsAt: slotEnd,
          reservationState: slotReserved ? 'RESERVED' : 'UNRESERVED',
        ),
      ],
    );
  }

  late final FakeWorkerHiringRepository repo;
  DateTime clockNow;
  late final DateTime slotStart;
  late final DateTime slotEnd;

  void advance(Duration duration) {
    clockNow = clockNow.add(duration);
  }

  WorkBookingReserveInput reserveInput({
    String requestKey = 'req_test_key_0001',
    int expectedTotalPaise = 50000,
    String acceptedPolicyVersion = kP3PolicyVersion,
    String locality = kP3Locality,
    String serviceAddress = kP3Address,
    String contactNumber = kP3Contact,
    String? taskNotes = kP3Notes,
  }) {
    return WorkBookingReserveInput(
      workerId: kP3WorkerId,
      serviceId: kP3ServiceId,
      slotId: kP3SlotId,
      expectedTotalPaise: expectedTotalPaise,
      acceptedPolicyVersion: acceptedPolicyVersion,
      locality: locality,
      serviceAddress: serviceAddress,
      contactNumber: contactNumber,
      taskNotes: taskNotes,
      requestKey: requestKey,
    );
  }

  Future<WorkBookingModel> reserve({
    String requestKey = 'req_test_key_0001',
    int expectedTotalPaise = 50000,
    String acceptedPolicyVersion = kP3PolicyVersion,
    String locality = kP3Locality,
    String serviceAddress = kP3Address,
    String contactNumber = kP3Contact,
    String? taskNotes = kP3Notes,
  }) {
    return repo.createPhase3Booking(
      reserveInput(
        requestKey: requestKey,
        expectedTotalPaise: expectedTotalPaise,
        acceptedPolicyVersion: acceptedPolicyVersion,
        locality: locality,
        serviceAddress: serviceAddress,
        contactNumber: contactNumber,
        taskNotes: taskNotes,
      ),
    );
  }

  Future<PaymentOrderModel> createOrder(
    String bookingId, {
    PaymentPurpose purpose = PaymentPurpose.advance,
    String requestKey = 'req_test_order_0001',
  }) {
    return repo.createPaymentOrder(
      bookingId: bookingId,
      purpose: purpose,
      requestKey: requestKey,
    );
  }

  Future<PaymentConfirmationResult> confirm(
    String bookingId,
    String attemptId, {
    FakePaymentOutcome outcome = FakePaymentOutcome.success,
    String requestKey = 'req_test_confirm_0001',
  }) {
    return repo.confirmFakePayment(
      bookingId: bookingId,
      attemptId: attemptId,
      outcome: outcome,
      requestKey: requestKey,
    );
  }

  /// Reserves the slot and captures the advance through the fake gateway.
  Future<WorkBookingModel> reserveAndPayAdvance({
    String requestKey = 'req_test_key_0001',
    int expectedTotalPaise = 50000,
  }) async {
    final WorkBookingModel created = await reserve(
      requestKey: requestKey,
      expectedTotalPaise: expectedTotalPaise,
    );
    final PaymentOrderModel order = await createOrder(created.id);
    await confirm(created.id, order.attemptId);
    return (await repo.getBooking(created.id))!;
  }

  Future<WorkBookingModel> act({
    required String bookingId,
    required BookingEngineAction action,
    String? reason,
    String? requestKey,
    int? expectedVersion,
    DisputeCategory? disputeCategory,
  }) {
    return repo.performPhase3BookingAction(
      bookingId: bookingId,
      action: action,
      reason: reason,
      requestKey: requestKey,
      expectedVersion: expectedVersion,
      disputeCategory: disputeCategory,
    );
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_booking_status.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_payment_method.dart';

BookingAttemptModel _attempt({
  required String id,
  required DateTime createdAt,
  DateTime? updatedAt,
  String purpose = 'ADVANCE',
  String status = 'CAPTURED',
  String provider = 'fake',
}) {
  return BookingAttemptModel(
    id: id,
    purpose: purpose,
    amountPaise: 10000,
    currency: 'INR',
    status: status,
    provider: provider,
    createdAt: createdAt,
    updatedAt: updatedAt ?? createdAt,
  );
}

BookingRefundModel _refund({
  required String id,
  required DateTime createdAt,
  DateTime? updatedAt,
  String status = 'REQUESTED',
}) {
  return BookingRefundModel(
    id: id,
    amountPaise: 5000,
    reason: 'CUSTOMER_CANCELLED',
    status: status,
    createdAt: createdAt,
    updatedAt: updatedAt ?? createdAt,
  );
}

WorkBookingModel _booking({
  String engineVersion = 'phase3',
  List<BookingAttemptModel> attempts = const <BookingAttemptModel>[],
  List<BookingRefundModel> refunds = const <BookingRefundModel>[],
  List<BookingNextAction> nextActions = const <BookingNextAction>[],
}) {
  return WorkBookingModel(
    id: 'b1',
    customerId: 'u1',
    customerName: 'Test Customer',
    workerProfileId: 'w1',
    workerUserId: 'worker_user_w1',
    workerName: 'Ravi Kumar',
    workerPrimarySkill: 'Electrician',
    workDescription: 'Fix wiring.',
    workLocation: 'Chennai',
    workDate: DateTime.utc(2026, 6, 3),
    numberOfDays: 1,
    contactNumber: '9876543210',
    paymentMethod: WorkerPaymentMethod.upi,
    dailySalaryPaise: 50000,
    estimatedTotalPaise: 50000,
    status: WorkerBookingStatus.pendingAdvance,
    createdAt: DateTime.utc(2026, 6, 1, 8),
    updatedAt: DateTime.utc(2026, 6, 1, 8),
    engineVersion: engineVersion,
    nextActions: nextActions,
    attempts: attempts,
    refunds: refunds,
  );
}

void main() {
  group('BookingAttemptModel.purposeLabel', () {
    test('maps known purposes and preserves unknown values', () {
      expect(
        _attempt(
          id: 'a1',
          purpose: 'advance',
          createdAt: DateTime.utc(2026, 6, 1),
        ).purposeLabel,
        'Advance',
      );
      expect(
        _attempt(
          id: 'a2',
          purpose: 'BALANCE',
          createdAt: DateTime.utc(2026, 6, 1),
        ).purposeLabel,
        'Balance',
      );
      expect(
        _attempt(
          id: 'a3',
          purpose: 'TIP',
          createdAt: DateTime.utc(2026, 6, 1),
        ).purposeLabel,
        'TIP',
      );
    });
  });

  group('WorkBookingModel payment tracking selectors', () {
    test('latestAttempt picks newest createdAt regardless of list order', () {
      final BookingAttemptModel older = _attempt(
        id: 'older',
        createdAt: DateTime.utc(2026, 6, 1, 9),
      );
      final BookingAttemptModel newer = _attempt(
        id: 'newer',
        createdAt: DateTime.utc(2026, 6, 2, 9),
      );
      final BookingAttemptModel middle = _attempt(
        id: 'middle',
        createdAt: DateTime.utc(2026, 6, 1, 12),
      );

      expect(
        _booking(attempts: <BookingAttemptModel>[older, newer, middle])
            .latestAttempt!
            .id,
        'newer',
      );
      expect(_booking().latestAttempt, isNull);
    });

    test('latestAttempt breaks createdAt ties by updatedAt', () {
      final DateTime created = DateTime.utc(2026, 6, 1, 9);
      final BookingAttemptModel stale = _attempt(
        id: 'stale',
        createdAt: created,
        updatedAt: DateTime.utc(2026, 6, 1, 10),
      );
      final BookingAttemptModel fresh = _attempt(
        id: 'fresh',
        createdAt: created,
        updatedAt: DateTime.utc(2026, 6, 1, 11),
      );

      expect(
        _booking(attempts: <BookingAttemptModel>[fresh, stale])
            .latestAttempt!
            .id,
        'fresh',
      );
    });

    test('latestRefund picks newest createdAt and tie-breaks by updatedAt', () {
      final DateTime tie = DateTime.utc(2026, 6, 1, 9);
      final BookingRefundModel older = _refund(
        id: 'older',
        createdAt: DateTime.utc(2026, 6, 1, 8),
        updatedAt: DateTime.utc(2026, 6, 3, 8),
      );
      final BookingRefundModel stale = _refund(
        id: 'stale',
        createdAt: tie,
        updatedAt: DateTime.utc(2026, 6, 2, 8),
      );
      final BookingRefundModel fresh = _refund(
        id: 'fresh',
        createdAt: tie,
        updatedAt: DateTime.utc(2026, 6, 2, 9),
      );

      expect(
        _booking(refunds: <BookingRefundModel>[older, fresh, stale])
            .latestRefund!
            .id,
        'fresh',
      );
      expect(_booking().latestRefund, isNull);
    });

    test('pendingPaymentAction prefers pay advance then balance else null', () {
      expect(
        _booking(
          nextActions: <BookingNextAction>[
            BookingNextAction.openDispute,
            BookingNextAction.payBalance,
          ],
        ).pendingPaymentAction,
        BookingNextAction.payBalance,
      );
      expect(
        _booking(
          nextActions: <BookingNextAction>[
            BookingNextAction.payBalance,
            BookingNextAction.payAdvance,
          ],
        ).pendingPaymentAction,
        BookingNextAction.payAdvance,
      );
      expect(
        _booking(nextActions: <BookingNextAction>[BookingNextAction.cancel])
            .pendingPaymentAction,
        isNull,
      );
      expect(_booking().pendingPaymentAction, isNull);
    });

    test('legacy engine version is not treated as Phase 3', () {
      final WorkBookingModel legacy = _booking(engineVersion: 'legacy');
      expect(legacy.isPhase3, isFalse);
      expect(legacy.isLegacy, isTrue);
      expect(_booking().isPhase3, isTrue);
    });
  });
}

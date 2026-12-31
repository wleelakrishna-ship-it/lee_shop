import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/app/theme/app_spacing.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/format/money.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_list_item.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_payment_model.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_booking_status.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_payment_method.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_payment_status.dart';
import 'package:lee_shop/features/worker_hiring/presentation/widgets/booking_list_card.dart';

import 'fake_worker_hiring_repository.dart';
import 'phase3_test_support.dart';

Future<void> _pumpCard(
  WidgetTester tester,
  WorkBookingListItem item, {
  bool showCustomerName = false,
  VoidCallback? onTap,
  Size size = const Size(420, 1000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: <Widget>[
            BookingListCard(
              item: item,
              showCustomerName: showCustomerName,
              onTap: onTap ?? () {},
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

WorkBookingModel _phase3Booking({
  String id = 'b_p3',
  List<BookingAttemptModel> attempts = const <BookingAttemptModel>[],
  List<BookingRefundModel> refunds = const <BookingRefundModel>[],
  List<BookingNextAction> nextActions = const <BookingNextAction>[],
}) {
  return WorkBookingModel(
    id: id,
    customerId: 'u1',
    customerName: 'Test Customer',
    workerProfileId: 'w1',
    workerUserId: 'worker_user_w1',
    workerName: 'Ravi Kumar',
    workerPrimarySkill: 'Electrician',
    workDescription: 'Fix the bedroom switchboard.',
    workLocation: 'Chennai',
    workDate: DateTime.utc(2026, 6, 3),
    numberOfDays: 1,
    contactNumber: '9876543210',
    paymentMethod: WorkerPaymentMethod.upi,
    dailySalaryPaise: 50000,
    estimatedTotalPaise: 50000,
    status: WorkerBookingStatus.balanceDue,
    createdAt: DateTime.utc(2026, 6, 1, 8),
    updatedAt: DateTime.utc(2026, 6, 1, 9),
    engineVersion: 'phase3',
    serviceTitle: 'Wiring check',
    locality: 'Velachery, Chennai',
    durationMinutes: 90,
    startsAt: DateTime.utc(2026, 6, 3, 8),
    endsAt: DateTime.utc(2026, 6, 3, 9, 30),
    totalPaise: 50000,
    advancePaise: 10000,
    balancePaise: 40000,
    policyVersion: kP3PolicyVersion,
    nextActions: nextActions,
    attempts: attempts,
    refunds: refunds,
  );
}

BookingAttemptModel _attempt({
  required String id,
  required String purpose,
  required int amountPaise,
  required String status,
  required String provider,
  required DateTime createdAt,
  DateTime? updatedAt,
}) {
  return BookingAttemptModel(
    id: id,
    purpose: purpose,
    amountPaise: amountPaise,
    currency: 'INR',
    status: status,
    provider: provider,
    createdAt: createdAt,
    updatedAt: updatedAt ?? createdAt,
  );
}

BookingRefundModel _refund({
  required String id,
  required int amountPaise,
  required String status,
  required DateTime createdAt,
  DateTime? updatedAt,
}) {
  return BookingRefundModel(
    id: id,
    amountPaise: amountPaise,
    reason: 'CUSTOMER_CANCELLED',
    status: status,
    createdAt: createdAt,
    updatedAt: updatedAt ?? createdAt,
  );
}

void main() {
  testWidgets(
    'Phase 3 card shows latest payment and refund rows with next actions',
    (WidgetTester tester) async {
      final BookingAttemptModel olderAttempt = _attempt(
        id: 'a_old',
        purpose: 'ADVANCE',
        amountPaise: 10000,
        status: 'CAPTURED',
        provider: 'fake',
        createdAt: DateTime.utc(2026, 6, 1, 9),
      );
      final BookingAttemptModel newestAttempt = _attempt(
        id: 'a_new',
        purpose: 'BALANCE',
        amountPaise: 40000,
        status: 'CAPTURED',
        provider: 'razorpay',
        createdAt: DateTime.utc(2026, 6, 3, 9),
      );
      final BookingAttemptModel middleAttempt = _attempt(
        id: 'a_mid',
        purpose: 'ADVANCE',
        amountPaise: 10000,
        status: 'FAILED',
        provider: 'razorpay',
        createdAt: DateTime.utc(2026, 6, 2, 9),
      );
      final BookingRefundModel middleRefund = _refund(
        id: 'r_mid',
        amountPaise: 5000,
        status: 'PROCESSING',
        createdAt: DateTime.utc(2026, 6, 2, 9),
      );
      final BookingRefundModel olderRefund = _refund(
        id: 'r_old',
        amountPaise: 5000,
        status: 'FAILED',
        createdAt: DateTime.utc(2026, 6, 1, 9),
      );
      final BookingRefundModel newestRefund = _refund(
        id: 'r_new',
        amountPaise: 12345,
        status: 'PROCESSED',
        createdAt: DateTime.utc(2026, 6, 4, 9),
      );

      final WorkBookingModel booking = _phase3Booking(
        attempts: <BookingAttemptModel>[
          olderAttempt,
          newestAttempt,
          middleAttempt,
        ],
        refunds: <BookingRefundModel>[middleRefund, olderRefund, newestRefund],
        nextActions: <BookingNextAction>[
          BookingNextAction.payBalance,
          BookingNextAction.openDispute,
        ],
      );
      bool tapped = false;
      await _pumpCard(
        tester,
        WorkBookingListItem(booking: booking),
        onTap: () => tapped = true,
      );

      expect(
        find.text(
          '${Money.formatPaise(50000)} total · '
          '${Money.formatPaise(10000)} advance · '
          '${Money.formatPaise(40000)} balance',
        ),
        findsOneWidget,
      );
      final Finder paymentRow = find.byKey(
        const Key('booking_card_payment_b_p3'),
      );
      expect(paymentRow, findsOneWidget);
      expect(
        find.descendant(
          of: paymentRow,
          matching: find.text(
            'Latest payment: ${Money.formatPaise(40000)} (Balance) — Captured',
          ),
        ),
        findsOneWidget,
      );
      final Finder refundRow = find.byKey(
        const Key('booking_card_refund_b_p3'),
      );
      expect(refundRow, findsOneWidget);
      expect(
        find.descendant(
          of: refundRow,
          matching: find.text(
            'Refund: ${Money.formatPaise(12345)} — Refund processed',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('Next: Pay balance · Open dispute'), findsOneWidget);
      expect(find.text('Payment details unavailable'), findsNothing);

      await tester.tap(find.text('Wiring check'));
      await tester.pump();
      expect(tapped, isTrue);
    },
  );

  testWidgets('Phase 3 card omits attempt and refund rows when absent', (
    WidgetTester tester,
  ) async {
    final WorkBookingModel booking = _phase3Booking(
      id: 'b_p3_plain',
      nextActions: <BookingNextAction>[BookingNextAction.payAdvance],
    );
    await _pumpCard(tester, WorkBookingListItem(booking: booking));

    expect(
      find.byKey(const Key('booking_card_payment_b_p3_plain')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('booking_card_refund_b_p3_plain')),
      findsNothing,
    );
    expect(find.text('Payment details unavailable'), findsNothing);
    expect(find.text('Next: Pay advance'), findsOneWidget);
  });

  testWidgets('legacy card keeps its payment summary without Phase 3 rows', (
    WidgetTester tester,
  ) async {
    final WorkBookingModel booking = fakeBooking(
      id: 'legacy_paid',
      customerId: 'u1',
    );
    final WorkPaymentModel payment = fakePayment(
      id: 'lp1',
      bookingId: 'legacy_paid',
      amountPaise: 160000,
      paymentMethod: WorkerPaymentMethod.cash,
      status: WorkerPaymentStatus.pending,
    );
    await _pumpCard(
      tester,
      WorkBookingListItem(booking: booking, payment: payment),
    );

    expect(
      find.byKey(const Key('booking_card_payment_legacy_paid')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('booking_card_refund_legacy_paid')),
      findsNothing,
    );
    expect(
      find.text(
        '${Money.formatPaise(160000)} · Cash · '
        '${WorkerPaymentStatus.pending.label}',
      ),
      findsOneWidget,
    );
    expect(find.text('Payment details unavailable'), findsNothing);
  });

  testWidgets('legacy card without a payment row shows unavailable details', (
    WidgetTester tester,
  ) async {
    final WorkBookingModel booking = fakeBooking(
      id: 'legacy_missing',
      customerId: 'u2',
      customerName: 'Meena Customer',
    );
    await _pumpCard(
      tester,
      WorkBookingListItem(booking: booking),
      showCustomerName: true,
    );

    expect(find.text('Meena Customer'), findsOneWidget);
    expect(find.text('Requested by Meena Customer'), findsOneWidget);
    expect(find.text('Payment details unavailable'), findsOneWidget);
    expect(
      find.byKey(const Key('booking_card_payment_legacy_missing')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('booking_card_refund_legacy_missing')),
      findsNothing,
    );
  });
}

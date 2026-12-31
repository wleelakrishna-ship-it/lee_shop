import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lee_shop/app/router/app_routes.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/core/format/money.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_payment_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_payment_model.dart';
import 'package:lee_shop/features/worker_hiring/data/repositories/worker_hiring_repository.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_booking_status.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_payment_method.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_payment_status.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/work_hire_payments_screen.dart';

import 'fake_worker_hiring_repository.dart';
import 'phase3_test_support.dart';

Future<GoRouter> _pumpPayments(
  WidgetTester tester,
  WorkerHiringRepository? repo, {
  Size size = const Size(1200, 3600),
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final ProviderContainer container = ProviderContainer(
    overrides: [workerHiringRepositoryProvider.overrideWithValue(repo)],
  );
  addTearDown(container.dispose);

  final GoRouter router = GoRouter(
    initialLocation: AppRoutes.workHirePayments,
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.workHirePayments,
        builder: (_, _) => const WorkHirePaymentsScreen(),
      ),
      GoRoute(
        path: AppRoutes.workHireFindWorkers,
        builder: (_, _) =>
            const Scaffold(body: Text('Find Workers Destination')),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (_, _) => const Scaffold(body: Text('Login Destination')),
      ),
      GoRoute(
        path: AppRoutes.workHireBookingDetail,
        builder: (_, GoRouterState state) => Scaffold(
          body: Text('Booking Detail ${state.pathParameters['id']}'),
        ),
      ),
      GoRoute(
        path: AppRoutes.workHireAdvanceCheckout,
        builder: (_, GoRouterState state) => Scaffold(
          body: Text(
            'Checkout ${state.pathParameters['id']} '
            '${state.uri.queryParameters['purpose']}',
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  return router;
}

Future<void> _driveToBalanceDue(
  Phase3Env env,
  String bookingId,
  String prefix,
) async {
  env.repo.currentUserId = kP3WorkerUserId;
  await env.act(
    bookingId: bookingId,
    action: BookingEngineAction.accept,
    requestKey: '${prefix}_accept',
  );
  await env.act(
    bookingId: bookingId,
    action: BookingEngineAction.start,
    requestKey: '${prefix}_start',
  );
  await env.act(
    bookingId: bookingId,
    action: BookingEngineAction.markWorkDone,
    requestKey: '${prefix}_done',
  );
  env.repo.currentUserId = kP3CustomerId;
  await env.act(
    bookingId: bookingId,
    action: BookingEngineAction.confirmWork,
    requestKey: '${prefix}_confirm',
  );
}

/// Raw Phase 3 booking where the default viewer (`u1`) is the assigned worker.
WorkBookingModel _workerRoleBooking() {
  return WorkBookingModel(
    id: 'b_worker_pay_1',
    customerId: 'u2',
    customerName: 'Meena Customer',
    workerProfileId: 'w2',
    workerUserId: kP3CustomerId,
    workerName: 'Yuva Kumar',
    workerPrimarySkill: 'Plumber',
    workDescription: 'Repair the kitchen sink.',
    workLocation: 'Velachery, Chennai',
    workDate: DateTime.utc(2026, 6, 5),
    numberOfDays: 1,
    contactNumber: '9876543211',
    paymentMethod: WorkerPaymentMethod.cash,
    dailySalaryPaise: 60000,
    estimatedTotalPaise: 60000,
    status: WorkerBookingStatus.balanceDue,
    createdAt: DateTime.utc(2026, 6, 2),
    updatedAt: DateTime.utc(2026, 6, 2),
    engineVersion: 'phase3',
    serviceTitle: 'Fan repair',
    locality: 'Velachery, Chennai',
    durationMinutes: 60,
    startsAt: DateTime.utc(2026, 6, 5, 8),
    endsAt: DateTime.utc(2026, 6, 5, 9),
    totalPaise: 60000,
    advancePaise: 20000,
    balancePaise: 40000,
    commissionBasisPoints: 1000,
    commissionPaise: 6000,
    policyVersion: kP3PolicyVersion,
  );
}

void main() {
  testWidgets('signed-out account is asked to sign in', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      currentUserId: null,
    );
    await _pumpPayments(tester, repo);

    expect(find.byKey(const Key('work_hire_payments_sign_in')), findsOneWidget);
    expect(find.text('Sign in to continue'), findsOneWidget);
    expect(repo.listMyBookingsCalls, 0);
    expect(repo.listMyWorkRequestsCalls, 0);

    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Login Destination'), findsOneWidget);
  });

  testWidgets('unconfigured Supabase shows unavailable and disables refresh', (
    WidgetTester tester,
  ) async {
    await _pumpPayments(tester, null);

    expect(
      find.byKey(const Key('work_hire_payments_unavailable')),
      findsOneWidget,
    );
    expect(find.text('Work Hire unavailable'), findsOneWidget);
    expect(
      find.text('Supabase is not configured for this build.'),
      findsOneWidget,
    );
    final IconButton refresh = tester.widget<IconButton>(
      find.byKey(const Key('work_hire_payments_refresh')),
    );
    expect(refresh.onPressed, isNull);
  });

  testWidgets('shows loading while tracking lists load, then empty state', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository()
      ..delay = const Duration(seconds: 1);

    await _pumpPayments(tester, repo, settle: false);

    expect(find.text('Loading payments...'), findsOneWidget);
    expect(
      find.byKey(const Key('work_hire_payments_test_mode_notice')),
      findsNothing,
    );

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(find.text('Loading payments...'), findsNothing);
    expect(find.byKey(const Key('work_hire_payments_empty')), findsOneWidget);
    expect(
      find.byKey(const Key('work_hire_payments_test_mode_notice')),
      findsOneWidget,
    );
  });

  testWidgets('empty state links to Find Workers and refresh refetches', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository();
    await _pumpPayments(tester, repo);

    expect(find.byKey(const Key('work_hire_payments_screen')), findsOneWidget);
    expect(
      find.byKey(const Key('work_hire_payments_test_mode_notice')),
      findsOneWidget,
    );
    expect(find.text('Test mode payments'), findsOneWidget);
    expect(find.byKey(const Key('work_hire_payments_empty')), findsOneWidget);
    expect(find.text('No payments to track'), findsOneWidget);
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(repo.listMyBookingsCalls, 1);
    expect(repo.listMyWorkRequestsCalls, 1);

    await tester.tap(find.byKey(const Key('work_hire_payments_refresh')));
    await tester.pumpAndSettle();
    expect(repo.listMyBookingsCalls, 2);
    expect(repo.listMyWorkRequestsCalls, 2);

    final RefreshIndicatorState indicator = tester.state<RefreshIndicatorState>(
      find.byType(RefreshIndicator),
    );
    final Future<void> pulled = indicator.show();
    await tester.pumpAndSettle();
    await pulled;
    expect(repo.listMyBookingsCalls, 3);
    expect(repo.listMyWorkRequestsCalls, 3);

    await tester.tap(find.byKey(const Key('work_hire_payments_find_workers')));
    await tester.pumpAndSettle();
    expect(find.text('Find Workers Destination'), findsOneWidget);
  });

  testWidgets('booking list failure shows a safe retryable error', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      myBookingsError: const UnexpectedException(cause: 'internal-host-secret'),
    );
    await _pumpPayments(tester, repo);

    expect(find.byKey(const Key('work_hire_payments_error')), findsOneWidget);
    expect(find.text('Could not load payments'), findsOneWidget);
    expect(find.textContaining('internal-host-secret'), findsNothing);
    expect(repo.listMyBookingsCalls, 1);
    expect(repo.listMyWorkRequestsCalls, 0);

    repo.myBookingsError = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('work_hire_payments_error')), findsNothing);
    expect(find.byKey(const Key('work_hire_payments_empty')), findsOneWidget);
    expect(repo.listMyBookingsCalls, 2);
    expect(repo.listMyWorkRequestsCalls, 1);
  });

  testWidgets('work requests failure also shows a retryable error', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      myWorkRequestsError: const NetworkException(cause: 'worker-list-secret'),
    );
    await _pumpPayments(tester, repo);

    expect(find.byKey(const Key('work_hire_payments_error')), findsOneWidget);
    expect(find.textContaining('worker-list-secret'), findsNothing);
    expect(repo.listMyBookingsCalls, 1);
    expect(repo.listMyWorkRequestsCalls, 1);

    repo.myWorkRequestsError = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('work_hire_payments_error')), findsNothing);
    expect(find.byKey(const Key('work_hire_payments_empty')), findsOneWidget);
    expect(repo.listMyBookingsCalls, 2);
    expect(repo.listMyWorkRequestsCalls, 2);
  });

  testWidgets(
    'shows legacy payment summaries and unavailable payment details',
    (WidgetTester tester) async {
      final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
        currentUserId: 'u1',
        autoCreatePayments: false,
        bookings: <WorkBookingModel>[
          fakeBooking(id: 'legacy_paid', customerId: 'u1'),
          fakeBooking(id: 'legacy_missing', customerId: 'u1'),
        ],
        payments: <WorkPaymentModel>[
          fakePayment(
            id: 'lp1',
            bookingId: 'legacy_paid',
            amountPaise: 160000,
            paymentMethod: WorkerPaymentMethod.upi,
            status: WorkerPaymentStatus.pending,
          ),
        ],
      );
      await _pumpPayments(tester, repo);

      expect(
        find.byKey(const Key('work_hire_payment_card_legacy_paid')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('work_hire_payment_card_legacy_missing')),
        findsOneWidget,
      );
      expect(
        find.text(
          '${Money.formatPaise(160000)} · UPI · '
          '${WorkerPaymentStatus.pending.label}',
        ),
        findsOneWidget,
      );
      expect(find.text('Payment details unavailable'), findsOneWidget);
      expect(
        find.byKey(const Key('work_hire_payment_attempt_legacy_paid')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('work_hire_payment_refund_legacy_paid')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('work_hire_payment_pay_legacy_paid')),
        findsNothing,
      );
    },
  );

  testWidgets('unpaid booking opens checkout with the advance purpose', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = Phase3Env();
    final WorkBookingModel booking = await env.reserve(
      requestKey: 'req_ui_pay_adv_reserve_1',
    );
    final WorkBookingModel view = (await env.repo.getBooking(booking.id))!;
    expect(view.pendingPaymentAction, BookingNextAction.payAdvance);

    await _pumpPayments(tester, env.repo);

    expect(
      find.byKey(Key('work_hire_payment_card_${booking.id}')),
      findsOneWidget,
    );
    expect(find.text('No payment attempts yet.'), findsOneWidget);
    final Finder pay = find.byKey(Key('work_hire_payment_pay_${booking.id}'));
    expect(
      find.descendant(of: pay, matching: find.text('Pay advance')),
      findsOneWidget,
    );

    await tester.ensureVisible(pay);
    await tester.tap(pay);
    await tester.pumpAndSettle();

    expect(find.text('Checkout ${booking.id} advance'), findsOneWidget);
  });

  testWidgets('tapping a tracking card opens booking details', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = Phase3Env();
    final WorkBookingModel booking = await env.reserve(
      requestKey: 'req_ui_pay_tap_reserve_1',
    );
    await _pumpPayments(tester, env.repo);

    final Finder card = find.byKey(Key('work_hire_payment_card_${booking.id}'));
    await tester.tap(
      find.descendant(of: card, matching: find.text('Wiring check')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Booking Detail ${booking.id}'), findsOneWidget);
  });

  testWidgets(
    'customer and worker tracking cards show totals, attempts, refunds and '
    'pay balance',
    (WidgetTester tester) async {
      final Phase3Env env = Phase3Env();

      // Customer booking cancelled after the advance: automatic refund.
      final WorkBookingModel cancelled = await env.reserve(
        requestKey: 'req_ui_pay_cancel_reserve_1',
      );
      final PaymentOrderModel cancelledOrder = await env.createOrder(
        cancelled.id,
        requestKey: 'req_ui_pay_cancel_order_1',
      );
      await env.confirm(
        cancelled.id,
        cancelledOrder.attemptId,
        requestKey: 'req_ui_pay_cancel_confirm_1',
      );
      await env.act(
        bookingId: cancelled.id,
        action: BookingEngineAction.cancel,
        reason: 'Plans changed before the visit.',
        requestKey: 'req_ui_pay_cancel_action_1',
      );

      // Second booking on the released slot: drive to balance due.
      final WorkBookingModel balance = await env.reserve(
        requestKey: 'req_ui_pay_balance_reserve_2',
      );
      final PaymentOrderModel balanceOrder = await env.createOrder(
        balance.id,
        requestKey: 'req_ui_pay_balance_order_2',
      );
      await env.confirm(
        balance.id,
        balanceOrder.attemptId,
        requestKey: 'req_ui_pay_balance_confirm_2',
      );
      await _driveToBalanceDue(env, balance.id, 'req_ui_pay_balance_2');

      final WorkBookingModel cancelledView = (await env.repo.getBooking(
        cancelled.id,
      ))!;
      final WorkBookingModel balanceView = (await env.repo.getBooking(
        balance.id,
      ))!;
      expect(balanceView.pendingPaymentAction, BookingNextAction.payBalance);
      expect(balanceView.latestAttempt, isNotNull);
      expect(cancelledView.latestAttempt, isNotNull);
      expect(cancelledView.latestRefund, isNotNull);

      env.repo.bookings.add(_workerRoleBooking());

      await _pumpPayments(tester, env.repo);

      expect(
        find.byKey(const Key('work_hire_payments_screen')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('work_hire_payments_test_mode_notice')),
        findsOneWidget,
      );
      expect(find.text('Your booking payments'), findsOneWidget);
      expect(env.repo.listMyBookingsCalls, 1);
      expect(env.repo.listMyWorkRequestsCalls, 1);

      final Finder balanceCard = find.byKey(
        Key('work_hire_payment_card_${balance.id}'),
      );
      final Finder cancelledCard = find.byKey(
        Key('work_hire_payment_card_${cancelled.id}'),
      );
      final Finder workerCard = find.byKey(
        const Key('work_hire_payment_card_b_worker_pay_1'),
      );
      expect(balanceCard, findsOneWidget);
      expect(cancelledCard, findsOneWidget);
      expect(workerCard, findsOneWidget);

      expect(
        find.descendant(
          of: balanceCard,
          matching: find.text('You hired Ravi Kumar'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: balanceCard, matching: find.text('Wiring check')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: balanceCard,
          matching: find.text(
            '${Money.formatPaise(balanceView.totalAmountPaise)} total · '
            '${Money.formatPaise(balanceView.advanceAmountPaise)} advance · '
            '${Money.formatPaise(balanceView.balanceAmountPaise)} balance',
          ),
        ),
        findsOneWidget,
      );

      final BookingAttemptModel balanceAttempt = balanceView.latestAttempt!;
      expect(
        find.descendant(
          of: find.byKey(Key('work_hire_payment_attempt_${balance.id}')),
          matching: find.text(
            'Latest payment: ${balanceAttempt.purposeLabel} '
            '${Money.formatPaise(balanceAttempt.amountPaise)} · '
            '${balanceAttempt.statusLabel} (${balanceAttempt.providerLabel})',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: balanceCard,
          matching: find.text(balanceAttempt.statusDetail),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('work_hire_payment_refund_${balance.id}')),
        findsNothing,
      );

      final BookingRefundModel refund = cancelledView.latestRefund!;
      expect(
        find.descendant(
          of: find.byKey(Key('work_hire_payment_refund_${cancelled.id}')),
          matching: find.text(
            'Refund: ${Money.formatPaise(refund.amountPaise)} · '
            '${refund.statusLabel}',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: cancelledCard,
          matching: find.text(refund.statusDetail),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('work_hire_payment_pay_${cancelled.id}')),
        findsNothing,
      );

      expect(
        find.descendant(
          of: workerCard,
          matching: find.text('You are working for Meena Customer'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: workerCard, matching: find.text('Fan repair')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: workerCard,
          matching: find.text(
            '${Money.formatPaise(60000)} total · '
            '${Money.formatPaise(20000)} advance · '
            '${Money.formatPaise(40000)} balance',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('work_hire_payment_attempt_b_worker_pay_1')),
          matching: find.text('No payment attempts yet.'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('work_hire_payment_pay_b_worker_pay_1')),
        findsNothing,
      );

      final Finder payBalance = find.byKey(
        Key('work_hire_payment_pay_${balance.id}'),
      );
      expect(
        find.descendant(of: payBalance, matching: find.text('Pay balance')),
        findsOneWidget,
      );
      await tester.ensureVisible(payBalance);
      await tester.tap(payBalance);
      await tester.pumpAndSettle();

      expect(find.text('Checkout ${balance.id} balance'), findsOneWidget);
    },
  );

  testWidgets('tracking screen fits a narrow phone width without overflow', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      currentUserId: 'u1',
      autoCreatePayments: false,
      bookings: <WorkBookingModel>[
        fakeBooking(id: 'legacy_paid', customerId: 'u1'),
      ],
      payments: <WorkPaymentModel>[
        fakePayment(
          id: 'lp1',
          bookingId: 'legacy_paid',
          amountPaise: 160000,
          paymentMethod: WorkerPaymentMethod.upi,
          status: WorkerPaymentStatus.received,
          receivedAt: DateTime.utc(2026, 1, 3, 10),
          receivedBy: 'worker_user_w1',
          confirmationDetails:
              'Paid via UPI ref 123456789012 with a long descriptive note '
              'that should wrap cleanly inside the card.',
        ),
      ],
    );
    await _pumpPayments(tester, repo, size: const Size(360, 800));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('work_hire_payments_screen')), findsOneWidget);
    expect(
      find.byKey(const Key('work_hire_payments_test_mode_notice')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('work_hire_payment_card_legacy_paid')),
      findsOneWidget,
    );
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lee_shop/app/router/app_routes.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/core/widgets/price_text.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_booking_status.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/advance_checkout_screen.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/booking_detail_screen.dart';

import 'phase3_test_support.dart';

Phase3Env _env({String currentUserId = kP3CustomerId}) {
  return Phase3Env(currentUserId: currentUserId, now: DateTime.now().toUtc());
}

Future<void> _pumpCheckout(
  WidgetTester tester,
  Phase3Env env, {
  required String bookingId,
  PaymentPurpose purpose = PaymentPurpose.advance,
}) async {
  tester.view.physicalSize = const Size(1400, 6000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final ProviderContainer container = ProviderContainer(
    overrides: [workerHiringRepositoryProvider.overrideWithValue(env.repo)],
  );
  addTearDown(container.dispose);

  final GoRouter router = GoRouter(
    initialLocation: AppRoutes.workHireAdvanceCheckoutPath(
      bookingId,
      purpose: purpose == PaymentPurpose.balance ? 'balance' : 'advance',
    ),
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.workHireAdvanceCheckout,
        builder: (_, GoRouterState state) {
          final PaymentPurpose parsed =
              PaymentPurpose.fromWire(
                state.uri.queryParameters['purpose']?.toUpperCase(),
              ) ??
              PaymentPurpose.advance;
          return AdvanceCheckoutScreen(
            bookingId: state.pathParameters['id'] ?? '',
            purpose: parsed,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.workHireBookingDetail,
        builder: (_, GoRouterState state) =>
            BookingDetailScreen(bookingId: state.pathParameters['id'] ?? ''),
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
  await tester.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final Finder finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows test-only banner, server amount and hold timer', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = _env();
    final WorkBookingModel booking = await env.reserve();
    await _pumpCheckout(tester, env, bookingId: booking.id);

    expect(find.text('Pay advance'), findsWidgets);
    expect(find.byKey(const Key('checkout_test_mode_banner')), findsOneWidget);
    expect(find.textContaining('Test mode — fake gateway'), findsOneWidget);
    expect(find.byKey(const Key('checkout_summary_card')), findsOneWidget);
    expect(
      tester.widget<PriceText>(find.byKey(const Key('checkout_amount'))).paise,
      10000,
    );
    expect(find.text('Ravi Kumar'), findsOneWidget);
    expect(find.byKey(const Key('checkout_hold_timer')), findsOneWidget);
    expect(find.byKey(const Key('checkout_pay_button')), findsOneWidget);
    expect(find.textContaining('Pay ₹100.00 (test)'), findsOneWidget);
    expect(env.repo.createPaymentOrderCalls, 1);
    expect(env.repo.attemptsFor(booking.id).length, 1);
    expect(env.repo.bookings.single.status, WorkerBookingStatus.pendingAdvance);
  });

  testWidgets('successful test capture shows server-verified awaiting worker', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = _env();
    final WorkBookingModel booking = await env.reserve();
    await _pumpCheckout(tester, env, bookingId: booking.id);

    await _tapKey(tester, 'checkout_pay_button');

    expect(env.repo.confirmFakePaymentCalls, 1);
    expect(env.repo.bookings.single.status, WorkerBookingStatus.awaitingWorker);
    expect(find.byKey(const Key('checkout_success_card')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('checkout_success_message')))
          .data,
      contains('Awaiting worker'),
    );
    expect(find.byKey(const Key('checkout_pay_button')), findsNothing);
    expect(find.byKey(const Key('checkout_late_capture_card')), findsNothing);
    expect(find.byKey(const Key('checkout_pending_card')), findsNothing);

    await _tapKey(tester, 'checkout_view_booking');
    expect(find.byType(BookingDetailScreen), findsOneWidget);
    expect(find.byKey(const Key('booking_detail_body')), findsOneWidget);
  });

  testWidgets(
    'pending outcome never shows success and can reconcile after server capture',
    (WidgetTester tester) async {
      final Phase3Env env = _env();
      final WorkBookingModel booking = await env.reserve();
      await _pumpCheckout(tester, env, bookingId: booking.id);

      await _tapKey(tester, 'checkout_outcome_pending');
      await _tapKey(tester, 'checkout_pay_button');

      expect(env.repo.confirmFakePaymentCalls, 1);
      expect(
        env.repo.bookings.single.status,
        WorkerBookingStatus.pendingAdvance,
      );
      expect(find.byKey(const Key('checkout_pending_card')), findsOneWidget);
      expect(find.text('Pending server verification'), findsOneWidget);
      expect(find.byKey(const Key('checkout_success_card')), findsNothing);
      expect(find.byKey(const Key('checkout_check_status')), findsOneWidget);

      await _tapKey(tester, 'checkout_check_status');
      expect(
        tester.widget<Text>(find.byKey(const Key('checkout_status_note'))).data,
        'Still waiting for the server to confirm this test payment.',
      );
      expect(find.byKey(const Key('checkout_pending_card')), findsOneWidget);
      expect(find.byKey(const Key('checkout_success_card')), findsNothing);
      expect(env.repo.attemptsFor(booking.id).length, 1);
      expect(env.repo.createPaymentOrderCalls, 2);

      // The server confirms the same attempt later (e.g. via webhook/replay).
      final String attemptId = env.repo.attemptsFor(booking.id).single.id;
      await env.confirm(
        booking.id,
        attemptId,
        requestKey: 'req_checkout_reconcile_01',
      );
      expect(
        env.repo.bookings.single.status,
        WorkerBookingStatus.awaitingWorker,
      );

      await _tapKey(tester, 'checkout_check_status');
      expect(find.byKey(const Key('checkout_success_card')), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('checkout_success_message')))
            .data,
        contains('Awaiting worker'),
      );
      expect(find.byKey(const Key('checkout_pending_card')), findsNothing);
    },
  );

  testWidgets(
    'failure outcome shows failure card and retry creates a new attempt',
    (WidgetTester tester) async {
      final Phase3Env env = _env();
      final WorkBookingModel booking = await env.reserve();
      await _pumpCheckout(tester, env, bookingId: booking.id);

      await _tapKey(tester, 'checkout_outcome_failure');
      await _tapKey(tester, 'checkout_pay_button');

      expect(env.repo.confirmFakePaymentCalls, 1);
      expect(find.byKey(const Key('checkout_failed_card')), findsOneWidget);
      expect(find.byKey(const Key('checkout_success_card')), findsNothing);
      expect(
        env.repo.bookings.single.status,
        WorkerBookingStatus.pendingAdvance,
      );
      expect(env.repo.attemptsFor(booking.id).single.status, 'FAILED');
      expect(find.byKey(const Key('checkout_pay_button')), findsOneWidget);
      final String firstAttempt = env.repo.attemptsFor(booking.id).single.id;

      await _tapKey(tester, 'checkout_outcome_success');
      await _tapKey(tester, 'checkout_pay_button');

      expect(env.repo.confirmFakePaymentCalls, 2);
      expect(env.repo.createPaymentOrderCalls, 2);
      expect(env.repo.attemptsFor(booking.id).length, 2);
      expect(env.repo.attemptsFor(booking.id).last.id, isNot(firstAttempt));
      expect(
        env.repo.bookings.single.status,
        WorkerBookingStatus.awaitingWorker,
      );
      expect(find.byKey(const Key('checkout_success_card')), findsOneWidget);
      expect(find.byKey(const Key('checkout_failed_card')), findsNothing);
    },
  );

  testWidgets(
    'capture after hold expiry is shown as late with refund requested',
    (WidgetTester tester) async {
      final Phase3Env env = _env();
      final WorkBookingModel booking = await env.reserve();
      await _pumpCheckout(tester, env, bookingId: booking.id);
      expect(env.repo.attemptsFor(booking.id).single.status, 'CREATED');

      env.advance(const Duration(minutes: 16));
      await _tapKey(tester, 'checkout_pay_button');

      expect(env.repo.bookings.single.status, WorkerBookingStatus.expired);
      expect(
        env.repo.attemptsFor(booking.id).single.status,
        'LATE_UNRECONCILED',
      );
      expect(env.repo.refundsFor(booking.id).single.reason, 'LATE_CAPTURE');
      expect(env.repo.isSlotReserved, isFalse);
      expect(
        find.byKey(const Key('checkout_late_capture_card')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('checkout_late_capture_message')),
            )
            .data,
        contains('full refund has been requested'),
      );
      expect(find.byKey(const Key('checkout_success_card')), findsNothing);
      expect(find.byKey(const Key('checkout_pay_button')), findsNothing);
    },
  );

  testWidgets('advance checkout is unavailable once the advance was paid', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = _env();
    final WorkBookingModel booking = await env.reserveAndPayAdvance();
    final int ordersBefore = env.repo.createPaymentOrderCalls;
    await _pumpCheckout(tester, env, bookingId: booking.id);

    expect(find.byKey(const Key('checkout_unavailable')), findsOneWidget);
    expect(
      find.text('The advance has already been received for this booking.'),
      findsOneWidget,
    );
    expect(env.repo.createPaymentOrderCalls, ordersBefore);
    expect(find.byKey(const Key('checkout_pay_button')), findsNothing);
  });

  testWidgets('balance checkout is unavailable before work confirmation', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = _env();
    final WorkBookingModel booking = await env.reserve();
    await _pumpCheckout(
      tester,
      env,
      bookingId: booking.id,
      purpose: PaymentPurpose.balance,
    );

    expect(find.text('Pay balance'), findsOneWidget);
    expect(find.byKey(const Key('checkout_unavailable')), findsOneWidget);
    expect(
      find.text(
        'The remaining balance can only be paid after work confirmation.',
      ),
      findsOneWidget,
    );
    expect(env.repo.createPaymentOrderCalls, 0);
  });

  testWidgets('order creation error can be retried with the pay controls', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = _env();
    final WorkBookingModel booking = await env.reserve();
    env.repo.phase3Error = const NetworkException();
    await _pumpCheckout(tester, env, bookingId: booking.id);

    expect(env.repo.createPaymentOrderCalls, 1);
    expect(find.byKey(const Key('checkout_order_error')), findsOneWidget);
    expect(find.byKey(const Key('checkout_success_card')), findsNothing);
    final String firstKey = env.repo.lastPaymentOrderRequestKey!;

    env.repo.phase3Error = null;
    await _tapKey(tester, 'checkout_retry_order');

    expect(find.byKey(const Key('checkout_order_error')), findsNothing);
    expect(find.byKey(const Key('checkout_pay_button')), findsOneWidget);
    expect(env.repo.createPaymentOrderCalls, 2);
    expect(env.repo.lastPaymentOrderRequestKey, firstKey);
    expect(env.repo.attemptsFor(booking.id).length, 1);
  });

  testWidgets(
    'conflict while confirming refreshes state without false success',
    (WidgetTester tester) async {
      final Phase3Env env = _env();
      final WorkBookingModel booking = await env.reserve();
      await _pumpCheckout(tester, env, bookingId: booking.id);

      env.repo.phase3Error = const ConflictException(
        'This payment attempt is no longer active. Start a new test payment.',
      );
      await _tapKey(tester, 'checkout_pay_button');

      expect(find.byKey(const Key('checkout_success_card')), findsNothing);
      expect(find.byKey(const Key('checkout_pending_card')), findsNothing);
      expect(
        find.text(
          'This payment attempt is no longer active. Start a new test payment.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('checkout_payment_error')), findsOneWidget);
      expect(find.byKey(const Key('checkout_pay_button')), findsOneWidget);
      expect(find.byKey(const Key('checkout_unavailable')), findsNothing);
      expect(
        env.repo.bookings.single.status,
        WorkerBookingStatus.pendingAdvance,
      );
    },
  );

  testWidgets('signed-out and unrelated users see clear guard states', (
    WidgetTester tester,
  ) async {
    final Phase3Env signedOut = _env();
    final WorkBookingModel booking = await signedOut.reserve();
    signedOut.repo.currentUserId = null;
    await _pumpCheckout(tester, signedOut, bookingId: booking.id);

    expect(find.text('Sign in to continue'), findsOneWidget);
    expect(find.text('Sign in to continue with this payment.'), findsOneWidget);
    expect(find.byKey(const Key('checkout_body')), findsNothing);

    final Phase3Env stranger = _env();
    final WorkBookingModel owned = await stranger.reserve();
    stranger.repo.currentUserId = 'stranger';
    await _pumpCheckout(tester, stranger, bookingId: owned.id);

    expect(find.byKey(const Key('checkout_unavailable')), findsOneWidget);
    expect(
      find.text('This booking does not exist or you do not have access to it.'),
      findsOneWidget,
    );
  });
}

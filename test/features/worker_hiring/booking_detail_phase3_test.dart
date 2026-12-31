import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lee_shop/app/router/app_routes.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/widgets/price_text.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_booking_status.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/advance_checkout_screen.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/booking_detail_screen.dart';
import 'package:lee_shop/features/worker_hiring/presentation/widgets/booking_status_badge.dart';

import 'phase3_test_support.dart';

Future<void> _pumpDetail(
  WidgetTester tester,
  Phase3Env env, {
  required String bookingId,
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
    initialLocation: AppRoutes.workHireBookingDetailPath(bookingId),
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.workHireBookingDetail,
        builder: (_, GoRouterState state) =>
            BookingDetailScreen(bookingId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.workHireAdvanceCheckout,
        builder: (_, GoRouterState state) {
          final PaymentPurpose purpose =
              PaymentPurpose.fromWire(
                state.uri.queryParameters['purpose']?.toUpperCase(),
              ) ??
              PaymentPurpose.advance;
          return AdvanceCheckoutScreen(
            bookingId: state.pathParameters['id'] ?? '',
            purpose: purpose,
          );
        },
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

WorkerBookingStatus _status(WidgetTester tester) {
  return tester
      .widget<BookingStatusBadge>(find.byKey(const Key('booking_status_label')))
      .status;
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final Finder finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'customer pending-advance booking shows breakdown, timeline and pay action',
    (WidgetTester tester) async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();
      await _pumpDetail(tester, env, bookingId: booking.id);

      expect(_status(tester), WorkerBookingStatus.pendingAdvance);
      expect(
        find.byKey(const Key('booking_phase3_details_card')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('booking_status_card')), findsOneWidget);
      expect(find.byKey(const Key('booking_next_step')), findsOneWidget);
      expect(find.text('Pay advance'), findsOneWidget);
      expect(
        find.byKey(const Key('booking_action_pay_advance')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('booking_action_cancel')), findsOneWidget);
      expect(find.byKey(const Key('booking_action_accept')), findsNothing);
      expect(find.byKey(const Key('booking_action_reject')), findsNothing);

      expect(
        tester.widget<PriceText>(find.byKey(const Key('booking_total'))).paise,
        50000,
      );
      expect(
        tester
            .widget<PriceText>(find.byKey(const Key('booking_advance')))
            .paise,
        10000,
      );
      expect(
        tester
            .widget<PriceText>(find.byKey(const Key('booking_balance')))
            .paise,
        40000,
      );
      expect(
        tester
            .widget<PriceText>(find.byKey(const Key('booking_commission')))
            .paise,
        5000,
      );

      // Customer always sees their own exact address/contact and task notes.
      expect(find.text(kP3Address), findsOneWidget);
      expect(find.text(kP3Contact), findsOneWidget);
      expect(find.text(kP3Locality), findsOneWidget);
      expect(find.byKey(const Key('booking_task_notes_card')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('booking_task_notes'))).data,
        kP3Notes,
      );
      expect(find.byKey(const Key('booking_deadlines_card')), findsOneWidget);
      expect(find.byKey(const Key('booking_obligations_card')), findsOneWidget);
      expect(
        find.byKey(const Key('booking_obligation_advance')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('booking_obligation_balance')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('booking_timeline_card')), findsOneWidget);
      expect(find.byKey(const Key('booking_timeline_entry_1')), findsOneWidget);
      expect(find.text('Created → Advance due'), findsOneWidget);
      expect(find.byKey(const Key('booking_activity_card')), findsOneWidget);
      expect(find.byKey(const Key('booking_refunds_card')), findsNothing);
      expect(find.byKey(const Key('booking_attempts_card')), findsNothing);
      expect(find.byKey(const Key('booking_dispute_card')), findsNothing);

      await _tapKey(tester, 'booking_action_pay_advance');
      expect(find.byType(AdvanceCheckoutScreen), findsOneWidget);
      expect(find.text('Pay advance'), findsWidgets);
      expect(
        find.byKey(const Key('checkout_test_mode_banner')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'worker sees masked details before acceptance and runs accept, start and mark done',
    (WidgetTester tester) async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      await _pumpDetail(tester, env, bookingId: booking.id);

      expect(_status(tester), WorkerBookingStatus.awaitingWorker);
      expect(find.byKey(const Key('booking_action_accept')), findsOneWidget);
      expect(find.byKey(const Key('booking_action_reject')), findsOneWidget);
      expect(find.byKey(const Key('booking_action_cancel')), findsNothing);
      expect(find.byKey(const Key('booking_action_start')), findsNothing);
      expect(find.byKey(const Key('booking_action_mark_done')), findsNothing);

      // Exact address/contact are withheld until the worker accepts.
      expect(find.text(kP3Address), findsNothing);
      expect(find.text(kP3Contact), findsNothing);
      expect(
        find.text('Shared with the worker after they accept.'),
        findsNWidgets(2),
      );
      expect(find.text(kP3Locality), findsOneWidget);
      expect(find.byKey(const Key('booking_task_notes_card')), findsOneWidget);

      await _tapKey(tester, 'booking_action_accept');
      expect(_status(tester), WorkerBookingStatus.confirmed);
      expect(env.repo.lastEngineAction, BookingEngineAction.accept);
      expect(env.repo.lastActionExpectedVersion, 2);
      expect(find.text(kP3Address), findsOneWidget);
      expect(find.text(kP3Contact), findsOneWidget);
      expect(
        find.text('Shared with the worker after they accept.'),
        findsNothing,
      );
      expect(find.byKey(const Key('booking_action_start')), findsOneWidget);
      expect(
        find.byKey(const Key('booking_action_open_dispute')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('booking_action_accept')), findsNothing);
      expect(find.text('Booking accepted.'), findsOneWidget);

      await _tapKey(tester, 'booking_action_start');
      expect(find.text('Start work?'), findsOneWidget);
      await _tapKey(tester, 'booking_engine_start_confirm');
      expect(_status(tester), WorkerBookingStatus.inProgress);
      expect(env.repo.lastEngineAction, BookingEngineAction.start);
      expect(find.byKey(const Key('booking_action_mark_done')), findsOneWidget);
      expect(find.text('Work started.'), findsOneWidget);

      await _tapKey(tester, 'booking_action_mark_done');
      expect(find.text('Mark work as done?'), findsOneWidget);
      await _tapKey(tester, 'booking_engine_mark_done_confirm');
      expect(_status(tester), WorkerBookingStatus.workDone);
      expect(env.repo.lastEngineAction, BookingEngineAction.markWorkDone);
      expect(find.byKey(const Key('booking_action_mark_done')), findsNothing);
      expect(
        find.byKey(const Key('booking_action_confirm_work')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('booking_action_open_dispute')),
        findsOneWidget,
      );

      final List<String> timelineStatuses = env.repo
          .timelineFor(booking.id)
          .map((entry) => entry.toStatus)
          .toList();
      expect(
        timelineStatuses,
        containsAllInOrder(<String>[
          'PENDING_ADVANCE',
          'AWAITING_WORKER',
          'CONFIRMED',
          'IN_PROGRESS',
          'WORK_DONE',
        ]),
      );
      expect(env.repo.isSlotReserved, isTrue);
    },
  );

  testWidgets(
    'worker reject validates reason then shows cancellation and refund',
    (WidgetTester tester) async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      await _pumpDetail(tester, env, bookingId: booking.id);

      await _tapKey(tester, 'booking_action_reject');
      expect(find.text('Reject request?'), findsOneWidget);
      await _tapKey(tester, 'booking_engine_reason_confirm');
      expect(find.text('Enter a reason to continue.'), findsOneWidget);
      expect(env.repo.performPhase3ActionCalls, 0);

      await tester.enterText(
        find.byKey(const Key('booking_engine_reason_field')),
        'no',
      );
      await _tapKey(tester, 'booking_engine_reason_confirm');
      expect(find.text('Enter at least 3 characters.'), findsOneWidget);
      expect(env.repo.performPhase3ActionCalls, 0);

      await tester.enterText(
        find.byKey(const Key('booking_engine_reason_field')),
        'Already booked at this time.',
      );
      await _tapKey(tester, 'booking_engine_reason_confirm');

      expect(env.repo.lastEngineAction, BookingEngineAction.reject);
      expect(env.repo.lastActionReason, 'Already booked at this time.');
      expect(_status(tester), WorkerBookingStatus.cancelled);
      expect(find.byKey(const Key('booking_status_reason')), findsOneWidget);
      expect(find.text('Already booked at this time.'), findsWidgets);
      expect(find.byKey(const Key('booking_actions_card')), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('booking_no_actions_hint')))
            .data,
        'This booking is closed. No further actions are available.',
      );

      expect(find.byKey(const Key('booking_refunds_card')), findsOneWidget);
      expect(find.text('Refund requested'), findsOneWidget);
      expect(find.text('The worker rejected the request.'), findsOneWidget);
      expect(
        find.byKey(const Key('booking_obligation_advance')),
        findsOneWidget,
      );
      expect(find.text('Advance · Refund pending'), findsOneWidget);
      expect(env.repo.isSlotReserved, isFalse);
      expect(env.repo.hasActiveReservationFor(booking.id), isFalse);
      expect(
        env.repo.timelineFor(booking.id).last.reasonCode,
        'WORKER_REJECTED',
      );
    },
  );

  testWidgets('worker opens a dispute with validation and the booking pauses', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = Phase3Env();
    final WorkBookingModel booking = await env.reserveAndPayAdvance();
    env.repo.currentUserId = kP3WorkerUserId;
    await env.act(
      bookingId: booking.id,
      action: BookingEngineAction.accept,
      requestKey: 'req_detail_dispute_accept',
    );
    await _pumpDetail(tester, env, bookingId: booking.id);

    expect(_status(tester), WorkerBookingStatus.confirmed);
    await _tapKey(tester, 'booking_action_open_dispute');
    expect(find.text('Open a dispute?'), findsOneWidget);
    await _tapKey(tester, 'booking_dispute_confirm');
    expect(
      find.text('Describe the issue (at least 5 characters).'),
      findsOneWidget,
    );
    expect(env.repo.performPhase3ActionCalls, 1);

    await tester.enterText(
      find.byKey(const Key('booking_dispute_details')),
      'Customer asked to reschedule after confirming.',
    );
    await _tapKey(tester, 'booking_dispute_confirm');

    expect(env.repo.lastEngineAction, BookingEngineAction.openDispute);
    expect(
      env.repo.lastActionReason,
      'Customer asked to reschedule after confirming.',
    );
    expect(_status(tester), WorkerBookingStatus.disputed);
    expect(find.byKey(const Key('booking_dispute_card')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('booking_dispute_status'))).data,
      'Open',
    );
    expect(find.byKey(const Key('booking_dispute_resolution')), findsNothing);
    expect(find.byKey(const Key('booking_actions_card')), findsNothing);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('booking_no_actions_hint')))
          .data,
      'Support is reviewing this dispute. Actions are paused until it is resolved.',
    );
    expect(env.repo.timelineFor(booking.id).last.reasonCode, 'DISPUTE_OPENED');
  });

  testWidgets(
    'stale version action shows conflict, refreshes and clears error',
    (WidgetTester tester) async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      await _pumpDetail(tester, env, bookingId: booking.id);
      expect(find.byKey(const Key('booking_action_accept')), findsOneWidget);

      // Someone else changes the booking after this screen loaded it.
      env.repo.currentUserId = kP3CustomerId;
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.cancel,
        requestKey: 'req_detail_stale_cancel_01',
      );
      env.repo.currentUserId = kP3WorkerUserId;

      await _tapKey(tester, 'booking_action_accept');

      expect(
        tester.widget<Text>(find.byKey(const Key('booking_action_error'))).data,
        'This booking changed. Refresh and try again.',
      );
      expect(_status(tester), WorkerBookingStatus.cancelled);
      expect(find.byKey(const Key('booking_action_accept')), findsNothing);
      expect(find.byKey(const Key('booking_action_refresh')), findsOneWidget);
      expect(env.repo.lastEngineAction, BookingEngineAction.accept);
      expect(env.repo.bookings.single.status, WorkerBookingStatus.cancelled);

      await _tapKey(tester, 'booking_action_refresh');
      expect(find.byKey(const Key('booking_action_error')), findsNothing);
      expect(find.byKey(const Key('booking_actions_card')), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('booking_no_actions_hint')))
            .data,
        'This booking is closed. No further actions are available.',
      );
    },
  );

  testWidgets(
    'customer confirms work, pays balance through checkout and completes booking',
    (WidgetTester tester) async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_e2e_accept_0001',
      );
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.start,
        requestKey: 'req_e2e_start_0001',
      );
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.markWorkDone,
        requestKey: 'req_e2e_done_0001',
      );
      env.repo.currentUserId = kP3CustomerId;
      await _pumpDetail(tester, env, bookingId: booking.id);

      expect(_status(tester), WorkerBookingStatus.workDone);
      expect(
        find.byKey(const Key('booking_action_confirm_work')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('booking_action_open_dispute')),
        findsOneWidget,
      );

      await _tapKey(tester, 'booking_action_confirm_work');
      expect(find.text('Confirm work completed?'), findsOneWidget);
      expect(
        find.textContaining('remaining balance of ₹400.00'),
        findsOneWidget,
      );
      await _tapKey(tester, 'booking_engine_confirm_work_confirm');

      expect(_status(tester), WorkerBookingStatus.balanceDue);
      expect(env.repo.lastEngineAction, BookingEngineAction.confirmWork);
      expect(
        find.byKey(const Key('booking_action_pay_balance')),
        findsOneWidget,
      );
      expect(
        find.text('Work confirmed. The remaining balance is now due.'),
        findsOneWidget,
      );
      expect(env.repo.bookings.single.completedAt, isNull);
      expect(find.text('Balance · Pending'), findsOneWidget);

      await _tapKey(tester, 'booking_action_pay_balance');
      expect(find.byType(AdvanceCheckoutScreen), findsOneWidget);
      expect(find.text('Pay balance'), findsWidgets);
      expect(
        tester
            .widget<PriceText>(find.byKey(const Key('checkout_amount')))
            .paise,
        40000,
      );

      await _tapKey(tester, 'checkout_pay_button');
      expect(env.repo.bookings.single.status, WorkerBookingStatus.completed);
      expect(find.byKey(const Key('checkout_success_card')), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('checkout_success_message')))
            .data,
        contains('Completed'),
      );

      await _tapKey(tester, 'checkout_view_booking');
      await tester.pumpAndSettle();

      expect(find.byType(BookingDetailScreen), findsOneWidget);
      expect(_status(tester), WorkerBookingStatus.completed);
      expect(find.byKey(const Key('booking_action_pay_balance')), findsNothing);
      expect(find.byKey(const Key('booking_actions_card')), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('booking_no_actions_hint')))
            .data,
        'This booking is complete. No further actions are available.',
      );
      expect(find.text('Balance · Paid'), findsOneWidget);
      expect(find.text('Advance · Paid'), findsOneWidget);
      expect(env.repo.isSlotReserved, isFalse);
      expect(env.repo.hasActiveReservationFor(booking.id), isFalse);
      expect(
        env.repo.timelineFor(booking.id).last.reasonCode,
        'BALANCE_CAPTURED_FAKE',
      );
    },
  );
}

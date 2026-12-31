import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lee_shop/app/router/app_routes.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/core/widgets/app_text_field.dart';
import 'package:lee_shop/core/widgets/price_text.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_time.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/advance_checkout_screen.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/booking_review_screen.dart';

import 'fake_worker_hiring_repository.dart';
import 'phase3_test_support.dart';

Future<void> _pumpReview(
  WidgetTester tester,
  Phase3Env env, {
  String workerId = kP3WorkerId,
  String serviceId = kP3ServiceId,
  String slotId = kP3SlotId,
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
    initialLocation: AppRoutes.workHireBookingReviewPath(
      workerId,
      serviceId: serviceId,
      slotId: slotId,
    ),
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.workHireBookingReview,
        builder: (_, GoRouterState state) {
          final Map<String, String> query = state.uri.queryParameters;
          return BookingReviewScreen(
            workerId: state.pathParameters['id'] ?? '',
            serviceId: query['serviceId'] ?? '',
            slotId: query['slotId'] ?? '',
          );
        },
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

String _fieldText(WidgetTester tester, String key) {
  final AppTextField field = tester.widget<AppTextField>(find.byKey(Key(key)));
  return field.controller?.text ?? '';
}

Future<void> _acceptPolicy(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('booking_review_policy_accept')));
  await tester.pump();
}

Future<void> _fillDetails(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const Key('booking_review_address')),
    kP3Address,
  );
  await tester.enterText(
    find.byKey(const Key('booking_review_contact')),
    kP3Contact,
  );
  await tester.enterText(
    find.byKey(const Key('booking_review_notes')),
    kP3Notes,
  );
  await tester.pump();
}

void main() {
  testWidgets('renders the server quote, prefills locality and shows policy', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = Phase3Env();
    await _pumpReview(tester, env);

    expect(find.byType(BookingReviewScreen), findsOneWidget);
    expect(env.repo.previewQuoteCalls, 1);
    expect(env.repo.lastPreviewWorkerId, kP3WorkerId);
    expect(env.repo.lastPreviewServiceId, kP3ServiceId);
    expect(env.repo.lastPreviewSlotId, kP3SlotId);

    expect(find.byKey(const Key('booking_review_body')), findsOneWidget);
    expect(find.text('Review booking'), findsOneWidget);
    expect(find.text('Ravi Kumar'), findsOneWidget);
    expect(find.text('Wiring check'), findsOneWidget);
    expect(find.text('90 min'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('booking_review_slot'))).data,
      formatIstRange(env.slotStart, env.slotEnd),
    );

    expect(
      tester
          .widget<PriceText>(find.byKey(const Key('booking_review_total')))
          .paise,
      50000,
    );
    expect(
      tester
          .widget<PriceText>(find.byKey(const Key('booking_review_advance')))
          .paise,
      10000,
    );
    expect(
      tester
          .widget<PriceText>(find.byKey(const Key('booking_review_balance')))
          .paise,
      40000,
    );
    expect(find.byKey(const Key('booking_review_policy_card')), findsOneWidget);
    expect(find.textContaining(kP3PolicyVersion), findsWidgets);
    expect(_fieldText(tester, 'booking_review_locality'), 'Chennai');
    expect(env.repo.createPhase3BookingCalls, 0);
  });

  testWidgets('requires policy acceptance and valid details before reserving', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = Phase3Env();
    await _pumpReview(tester, env);

    await tester.tap(find.byKey(const Key('booking_review_submit')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Accept the cancellation policy and the quoted total before reserving.',
      ),
      findsOneWidget,
    );
    expect(env.repo.createPhase3BookingCalls, 0);

    await _acceptPolicy(tester);
    expect(find.byKey(const Key('booking_review_error')), findsNothing);
    await tester.tap(find.byKey(const Key('booking_review_submit')));
    await tester.pumpAndSettle();

    expect(
      find.text('Enter the service address between 5 and 500 characters.'),
      findsOneWidget,
    );
    expect(
      find.text('Enter a valid 10-digit Indian mobile number.'),
      findsOneWidget,
    );
    expect(env.repo.createPhase3BookingCalls, 0);
    expect(env.repo.bookings, isEmpty);
    expect(find.byType(AdvanceCheckoutScreen), findsNothing);
  });

  testWidgets('reserves with the quoted values and opens advance checkout', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = Phase3Env();
    await _pumpReview(tester, env);

    await _acceptPolicy(tester);
    await _fillDetails(tester);
    await tester.tap(find.byKey(const Key('booking_review_submit')));
    await tester.pumpAndSettle();

    expect(env.repo.createPhase3BookingCalls, 1);
    final input = env.repo.lastReserveInput!;
    expect(input.workerId, kP3WorkerId);
    expect(input.serviceId, kP3ServiceId);
    expect(input.slotId, kP3SlotId);
    expect(input.expectedTotalPaise, 50000);
    expect(input.acceptedPolicyVersion, kP3PolicyVersion);
    expect(input.locality, 'Chennai');
    expect(input.serviceAddress, kP3Address);
    expect(input.contactNumber, kP3Contact);
    expect(input.taskNotes, kP3Notes);
    expect(input.requestKey, startsWith('req_'));
    expect(input.requestKey.length, greaterThanOrEqualTo(8));
    expect(input.requestKey.length, lessThanOrEqualTo(128));

    expect(env.repo.bookings.single.status.dbValue, 'PENDING_ADVANCE');
    expect(env.repo.isSlotReserved, isTrue);
    expect(find.byType(AdvanceCheckoutScreen), findsOneWidget);
    expect(find.byKey(const Key('checkout_success_card')), findsNothing);
    expect(find.byKey(const Key('checkout_body')), findsOneWidget);
  });

  testWidgets(
    'stale price conflict refreshes the quote and requires re-accept',
    (WidgetTester tester) async {
      final Phase3Env env = Phase3Env();
      await _pumpReview(tester, env);
      await _acceptPolicy(tester);
      await _fillDetails(tester);

      // The worker changes the price after the quote was shown.
      env.repo.publicServices[0] = fakeWorkerService(
        id: kP3ServiceId,
        workerId: kP3WorkerId,
        title: 'Wiring check',
        scopeDescription: 'Inspect and fix wiring faults in one room.',
        pricePaise: 60000,
        durationMinutes: 90,
      );

      await tester.tap(find.byKey(const Key('booking_review_submit')));
      await tester.pumpAndSettle();

      expect(env.repo.createPhase3BookingCalls, 1);
      expect(env.repo.bookings, isEmpty);
      expect(env.repo.isSlotReserved, isFalse);
      expect(find.byKey(const Key('booking_review_error')), findsOneWidget);
      expect(
        find.text(
          'The price changed. Review the updated quote before reserving.',
        ),
        findsOneWidget,
      );
      final Finder refreshButton = find.byKey(
        const Key('booking_review_refresh_quote'),
      );
      expect(refreshButton, findsOneWidget);

      await tester.ensureVisible(refreshButton);
      await tester.tap(refreshButton);
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<PriceText>(find.byKey(const Key('booking_review_total')))
            .paise,
        60000,
      );
      expect(
        tester
            .widget<PriceText>(find.byKey(const Key('booking_review_advance')))
            .paise,
        12000,
      );
      expect(
        find.byKey(const Key('booking_review_quote_changed')),
        findsOneWidget,
      );

      // Submitting without re-accepting the updated quote is blocked.
      await tester.ensureVisible(
        find.byKey(const Key('booking_review_submit')),
      );
      await tester.tap(find.byKey(const Key('booking_review_submit')));
      await tester.pumpAndSettle();
      expect(env.repo.createPhase3BookingCalls, 1);
      expect(
        find.descendant(
          of: find.byKey(const Key('booking_review_error')),
          matching: find.text(
            'The quote changed. Review the updated totals and accept the policy again.',
          ),
        ),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(const Key('booking_review_policy_accept')),
      );
      await _acceptPolicy(tester);
      await tester.ensureVisible(
        find.byKey(const Key('booking_review_submit')),
      );
      await tester.tap(find.byKey(const Key('booking_review_submit')));
      await tester.pumpAndSettle();

      expect(env.repo.createPhase3BookingCalls, 2);
      expect(env.repo.bookings.single.totalPaise, 60000);
      expect(env.repo.bookings.single.advancePaise, 12000);
      expect(env.repo.bookings.single.balancePaise, 48000);
      expect(env.repo.lastReserveInput!.expectedTotalPaise, 60000);
      expect(find.byType(AdvanceCheckoutScreen), findsOneWidget);
    },
  );

  testWidgets('retry after a transient failure reuses the same request key', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = Phase3Env();
    await _pumpReview(tester, env);
    await _acceptPolicy(tester);
    await _fillDetails(tester);

    env.repo.phase3Error = const NetworkException();
    await tester.tap(find.byKey(const Key('booking_review_submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('booking_review_error')), findsOneWidget);
    expect(env.repo.createPhase3BookingCalls, 1);
    expect(env.repo.bookings, isEmpty);
    final String firstKey = env.repo.lastReserveInput!.requestKey;

    env.repo.phase3Error = null;
    await tester.tap(find.byKey(const Key('booking_review_submit')));
    await tester.pumpAndSettle();

    expect(env.repo.createPhase3BookingCalls, 2);
    expect(env.repo.lastReserveInput!.requestKey, firstKey);
    expect(env.repo.reserveInputHistory.length, 2);
    expect(
      env.repo.reserveInputHistory.map((i) => i.requestKey).toSet().length,
      1,
    );
    expect(env.repo.bookings.length, 1);
    expect(find.byType(AdvanceCheckoutScreen), findsOneWidget);
  });

  testWidgets('duplicate taps while reserving submit only once', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = Phase3Env();
    env.repo.delay = const Duration(milliseconds: 40);
    await _pumpReview(tester, env);
    env.repo.delay = const Duration(milliseconds: 40);
    await _acceptPolicy(tester);
    await _fillDetails(tester);

    await tester.tap(find.byKey(const Key('booking_review_submit')));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('booking_review_submit')),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(find.byType(BookingReviewScreen), findsOneWidget);

    await tester.pumpAndSettle();

    expect(env.repo.createPhase3BookingCalls, 1);
    expect(env.repo.bookings.length, 1);
    expect(find.byType(AdvanceCheckoutScreen), findsOneWidget);
  });

  testWidgets('quote load error offers retry and recovers', (
    WidgetTester tester,
  ) async {
    final Phase3Env env = Phase3Env();
    env.repo.phase3Error = const NetworkException();
    await _pumpReview(tester, env);

    expect(find.byKey(const Key('booking_review_quote_error')), findsOneWidget);
    expect(find.text('Could not load quote'), findsOneWidget);
    expect(env.repo.previewQuoteCalls, greaterThanOrEqualTo(1));

    env.repo.phase3Error = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('booking_review_body')), findsOneWidget);
    expect(env.repo.previewQuoteCalls, greaterThanOrEqualTo(2));
    expect(env.repo.lastPreviewWorkerId, kP3WorkerId);
  });
}

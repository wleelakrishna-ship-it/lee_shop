import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lee_shop/app/router/app_routes.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/features/worker_hiring/data/models/public_worker_profile_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_service_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_slot_model.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/booking_review_screen.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/hire_worker_screen.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/worker_public_profile_screen.dart';

import 'fake_worker_hiring_repository.dart';

Future<void> _pumpProfile(
  WidgetTester tester,
  FakeWorkerHiringRepository repo,
) async {
  tester.view.physicalSize = const Size(1400, 6000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final ProviderContainer container = ProviderContainer(
    overrides: [workerHiringRepositoryProvider.overrideWithValue(repo)],
  );
  addTearDown(container.dispose);

  final GoRouter router = GoRouter(
    initialLocation: AppRoutes.workHireWorkerProfilePath('w1'),
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.workHireWorkerProfile,
        builder: (_, GoRouterState state) => WorkerPublicProfileScreen(
          workerId: state.pathParameters['id'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.workHireHireWorker,
        builder: (_, GoRouterState state) {
          final Map<String, String> query = state.uri.queryParameters;
          return HireWorkerScreen(
            workerId: state.pathParameters['id'] ?? '',
            selectedServiceId: query['serviceId'],
            selectedSlotId: query['slotId'],
            selectedSlotStartsAt: DateTime.tryParse(
              query['slotStartsAt'] ?? '',
            ),
            selectedSlotEndsAt: DateTime.tryParse(query['slotEndsAt'] ?? ''),
          );
        },
      ),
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

FakeWorkerHiringRepository _repo({required bool matchingSlotFirst}) {
  final DateTime start = DateTime.now().toUtc().add(const Duration(days: 2));
  final WorkerSlotModel mismatch = fakeWorkerSlot(
    id: 'sl_mismatch',
    workerId: 'w1',
    startsAt: start,
    endsAt: start.add(const Duration(hours: 2)),
  );
  final WorkerSlotModel match = fakeWorkerSlot(
    id: 'sl_match',
    workerId: 'w1',
    startsAt: start.add(const Duration(days: 1)),
    endsAt: start.add(const Duration(days: 1, minutes: 90)),
  );
  return FakeWorkerHiringRepository(
    publicWorkers: <PublicWorkerProfileModel>[
      fakePublicWorker(id: 'w1', fullName: 'Ravi Kumar', isAvailable: true),
    ],
    publicServices: <WorkerServiceModel>[
      fakeWorkerService(
        id: 's1',
        workerId: 'w1',
        title: 'Wiring check',
        pricePaise: 50000,
        durationMinutes: 90,
      ),
    ],
    publicSlots: <WorkerSlotModel>[
      if (matchingSlotFirst) ...<WorkerSlotModel>[match, mismatch],
      if (!matchingSlotFirst) ...<WorkerSlotModel>[mismatch, match],
    ],
  );
}

FilledButton _reviewButton(WidgetTester tester) {
  return tester.widget<FilledButton>(
    find.descendant(
      of: find.byKey(const Key('worker_review_reserve_button')),
      matching: find.byType(FilledButton),
    ),
  );
}

void main() {
  testWidgets(
    'review button is enabled only for a matching service and slot, then opens review',
    (WidgetTester tester) async {
      final FakeWorkerHiringRepository repo = _repo(matchingSlotFirst: false);
      await _pumpProfile(tester, repo);

      expect(
        find.byKey(const Key('worker_review_reserve_button')),
        findsOneWidget,
      );
      expect(_reviewButton(tester).onPressed, isNull);
      expect(
        find.text('Select a service and a time slot to review and reserve.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('worker_service_option_s1')));
      await tester.pump();
      expect(_reviewButton(tester).onPressed, isNull);
      expect(
        find.text('Select a service and a time slot to review and reserve.'),
        findsOneWidget,
      );

      // A 2-hour slot does not match the 90-minute service.
      await tester.tap(find.byKey(const Key('worker_slot_option_sl_mismatch')));
      await tester.pump();
      expect(_reviewButton(tester).onPressed, isNull);
      expect(
        find.text('The selected slot does not match the service duration.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('worker_slot_option_sl_match')));
      await tester.pump();
      expect(_reviewButton(tester).onPressed, isNotNull);
      expect(find.byKey(const Key('worker_review_reserve_hint')), findsNothing);

      await tester.ensureVisible(
        find.byKey(const Key('worker_review_reserve_button')),
      );
      await tester.tap(find.byKey(const Key('worker_review_reserve_button')));
      await tester.pumpAndSettle();

      expect(find.byType(BookingReviewScreen), findsOneWidget);
      expect(find.byKey(const Key('booking_review_body')), findsOneWidget);
      expect(repo.lastPreviewWorkerId, 'w1');
      expect(repo.lastPreviewServiceId, 's1');
      expect(repo.lastPreviewSlotId, 'sl_match');

      // Legacy hire CTA still routes to the legacy hire form.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(WorkerPublicProfileScreen), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('worker_hire_button')));
      await tester.tap(find.byKey(const Key('worker_hire_button')));
      await tester.pumpAndSettle();
      expect(find.byType(HireWorkerScreen), findsOneWidget);
    },
  );

  testWidgets(
    'own profile and unavailable workers do not show the review CTA',
    (WidgetTester tester) async {
      final FakeWorkerHiringRepository ownRepo = FakeWorkerHiringRepository(
        profile: fakeWorker(id: 'w1', userId: 'u1'),
        publicWorkers: <PublicWorkerProfileModel>[
          fakePublicWorker(id: 'w1', fullName: 'Ravi Kumar'),
        ],
      );
      await _pumpProfile(tester, ownRepo);
      expect(
        find.byKey(const Key('worker_review_reserve_button')),
        findsNothing,
      );

      final FakeWorkerHiringRepository unavailableRepo =
          FakeWorkerHiringRepository(
            publicWorkers: <PublicWorkerProfileModel>[
              fakePublicWorker(
                id: 'w1',
                fullName: 'Ravi Kumar',
                isAvailable: false,
              ),
            ],
          );
      await _pumpProfile(tester, unavailableRepo);
      expect(
        find.byKey(const Key('worker_review_reserve_button')),
        findsNothing,
      );
      expect(find.text('Currently unavailable'), findsWidgets);
    },
  );
}

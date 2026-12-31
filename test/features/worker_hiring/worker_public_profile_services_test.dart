import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lee_shop/app/router/app_routes.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/features/worker_hiring/data/models/public_worker_profile_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_service_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_slot_model.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/hire_worker_screen.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/worker_public_profile_screen.dart';

import 'fake_worker_hiring_repository.dart';

Future<GoRouter> _pumpProfile(
  WidgetTester tester,
  FakeWorkerHiringRepository repo, {
  String workerId = 'w1',
}) async {
  tester.view.physicalSize = const Size(1400, 6000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final ProviderContainer container = ProviderContainer(
    overrides: [workerHiringRepositoryProvider.overrideWithValue(repo)],
  );
  addTearDown(container.dispose);

  final GoRouter router = GoRouter(
    initialLocation: AppRoutes.workHireWorkerProfilePath(workerId),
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
  return router;
}

void main() {
  testWidgets(
    'shows public services and slots and carries selections to hire',
    (WidgetTester tester) async {
      final DateTime localStart = DateTime.now().add(const Duration(days: 2));
      final DateTime slotStart = DateTime(
        localStart.year,
        localStart.month,
        localStart.day,
        10,
        30,
      ).toUtc();
      final DateTime slotEnd = slotStart.add(const Duration(hours: 2));
      final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
        publicWorkers: <PublicWorkerProfileModel>[
          fakePublicWorker(id: 'w1', fullName: 'Ravi Kumar', isAvailable: true),
        ],
        publicServices: <WorkerServiceModel>[
          fakeWorkerService(
            id: 's1',
            workerId: 'w1',
            categoryId: 'c1',
            categoryName: 'Electrician',
            title: 'Wiring check',
            pricePaise: 50000,
            durationMinutes: 90,
          ),
          fakeWorkerService(
            id: 's2',
            workerId: 'w1',
            title: 'Hidden service',
            active: false,
          ),
        ],
        publicSlots: <WorkerSlotModel>[
          fakeWorkerSlot(
            id: 'sl1',
            workerId: 'w1',
            startsAt: slotStart,
            endsAt: slotEnd,
          ),
          fakeWorkerSlot(
            id: 'slr',
            workerId: 'w1',
            startsAt: slotStart.add(const Duration(days: 1)),
            endsAt: slotEnd.add(const Duration(days: 1)),
            reservationState: 'RESERVED',
          ),
        ],
      );
      await _pumpProfile(tester, repo);

      expect(find.byType(WorkerPublicProfileScreen), findsOneWidget);
      expect(repo.listPublicServicesCalls, 1);
      expect(repo.listPublicSlotsCalls, 1);
      expect(repo.lastPublicServicesWorkerId, 'w1');
      expect(repo.lastPublicSlotsWorkerId, 'w1');
      expect(find.text('Ravi Kumar'), findsOneWidget);
      expect(find.text('Available for work'), findsOneWidget);
      expect(find.text('9876543210'), findsNothing);

      expect(
        find.byKey(const Key('worker_profile_services_card')),
        findsOneWidget,
      );
      expect(find.text('Wiring check'), findsOneWidget);
      expect(find.text('Hidden service'), findsNothing);
      expect(find.text('90 min'), findsOneWidget);
      expect(find.text('₹500.00'), findsOneWidget);
      expect(find.byKey(const Key('worker_service_option_s1')), findsOneWidget);

      expect(
        find.byKey(const Key('worker_profile_slots_card')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('worker_slot_option_sl1')), findsOneWidget);
      expect(find.byKey(const Key('worker_slot_option_slr')), findsNothing);
      expect(
        find.byKey(const Key('worker_profile_selection_summary')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('worker_service_option_s1')));
      await tester.pump();
      expect(
        find.byKey(const Key('worker_profile_selected_service')),
        findsOneWidget,
      );
      expect(find.text('Selected service: Wiring check'), findsOneWidget);

      await tester.tap(find.byKey(const Key('worker_slot_option_sl1')));
      await tester.pump();
      expect(
        find.byKey(const Key('worker_profile_selected_slot')),
        findsOneWidget,
      );
      expect(find.textContaining('Selected slot:'), findsOneWidget);

      await tester.tap(find.byKey(const Key('worker_hire_button')));
      await tester.pumpAndSettle();

      expect(find.byType(HireWorkerScreen), findsOneWidget);
      expect(find.byKey(const Key('booking_work_description')), findsOneWidget);
      expect(
        find.byKey(const Key('hire_worker_preferred_selection')),
        findsOneWidget,
      );
      expect(find.text('Preferred service: Wiring check'), findsOneWidget);
      expect(find.textContaining('Preferred slot:'), findsOneWidget);
      expect(
        find.text(DateFormat('d MMM yyyy').format(slotStart.toLocal())),
        findsOneWidget,
      );
    },
  );

  testWidgets('own profile offers management instead of hiring', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      profile: fakeWorker(id: 'w1', userId: 'u1'),
      publicWorkers: <PublicWorkerProfileModel>[
        fakePublicWorker(id: 'w1', fullName: 'Ravi Kumar'),
      ],
    );
    await _pumpProfile(tester, repo);

    expect(find.text('This is your worker profile'), findsWidgets);
    expect(
      find.byKey(const Key('worker_manage_services_button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('worker_manage_availability_button')),
      findsOneWidget,
    );
    final Finder hireButton = find.byKey(const Key('worker_hire_button'));
    expect(
      tester
          .widget<FilledButton>(
            find.descendant(
              of: hireButton,
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('services and slots errors are inline while hire stays usable', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      publicWorkers: <PublicWorkerProfileModel>[fakePublicWorker(id: 'w1')],
      publicServiceError: const NetworkException(),
      publicSlotError: const RequestTimeoutException(),
    );
    await _pumpProfile(tester, repo);

    expect(
      find.byKey(const Key('worker_profile_services_error')),
      findsOneWidget,
    );
    expect(
      find.text(
        'Could not reach Lee_shop. Check your internet connection and try again.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('worker_profile_slots_error')), findsOneWidget);
    expect(
      find.text('The request took too long. Please try again.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('worker_hire_button')), findsOneWidget);
    expect(find.text('No fixed-price services listed yet.'), findsNothing);
    expect(find.text('No availability slots listed yet.'), findsNothing);
  });

  testWidgets('unavailable worker hides hire action and blocks selection', (
    WidgetTester tester,
  ) async {
    final DateTime future = DateTime.now().add(const Duration(days: 2));
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      publicWorkers: <PublicWorkerProfileModel>[
        fakePublicWorker(id: 'w1', isAvailable: false),
      ],
      publicServices: <WorkerServiceModel>[
        fakeWorkerService(id: 's1', workerId: 'w1', title: 'Wiring check'),
      ],
      publicSlots: <WorkerSlotModel>[
        fakeWorkerSlot(id: 'sl1', workerId: 'w1', startsAt: future),
      ],
    );
    await _pumpProfile(tester, repo);

    expect(find.text('Currently unavailable'), findsWidgets);
    await tester.tap(find.byKey(const Key('worker_service_option_s1')));
    await tester.pump();
    expect(
      find.byKey(const Key('worker_profile_selection_summary')),
      findsNothing,
    );
    expect(
      find.text('This worker is not accepting new hire requests right now.'),
      findsOneWidget,
    );
    final Finder hireButton = find.byKey(const Key('worker_hire_button'));
    expect(
      tester
          .widget<FilledButton>(
            find.descendant(
              of: hireButton,
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed,
      isNull,
    );
  });
}

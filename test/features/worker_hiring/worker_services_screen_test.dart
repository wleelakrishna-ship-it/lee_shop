import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_category_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_service_model.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/worker_services_screen.dart';

import 'fake_worker_hiring_repository.dart';

Future<void> _pumpServices(
  WidgetTester tester,
  FakeWorkerHiringRepository repo,
) async {
  tester.view.physicalSize = const Size(1400, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [workerHiringRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const WorkerServicesScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('empty state adds a fixed-price service in paise', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      categories: <WorkCategoryModel>[
        fakeWorkCategory(
          id: 'c1',
          slug: 'electrician',
          displayName: 'Electrician',
        ),
        fakeWorkCategory(id: 'c2', slug: 'plumber', displayName: 'Plumber'),
      ],
    );
    await _pumpServices(tester, repo);

    expect(find.byKey(const Key('worker_services_empty')), findsOneWidget);
    expect(find.text('No services yet'), findsOneWidget);

    await tester.tap(find.byKey(const Key('worker_service_add_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('worker_service_save')), findsOneWidget);
    expect(find.text('Duration (hours / minutes)'), findsOneWidget);
    expect(
      find.byKey(const Key('worker_service_duration_hours')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('worker_service_duration_minutes')),
      findsOneWidget,
    );
    expect(find.text('Duration (minutes)'), findsNothing);
    expect(find.byKey(const Key('worker_service_category')), findsNothing);
    expect(find.text('Category (optional)'), findsNothing);

    await tester.tap(find.byKey(const Key('worker_service_save')));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a service title between 3 and 100 characters.'),
      findsOneWidget,
    );
    expect(
      find.text('Describe the scope in 10 to 1000 characters.'),
      findsOneWidget,
    );
    expect(find.text('Enter a valid price in rupees.'), findsOneWidget);
    expect(
      find.text('Enter a duration between 15 minutes and 24 hours.'),
      findsOneWidget,
    );
    expect(repo.saveServiceCalls, 0);

    await tester.enterText(
      find.byKey(const Key('worker_service_title')),
      'Wiring check',
    );
    await tester.enterText(
      find.byKey(const Key('worker_service_scope')),
      'Inspect and fix wiring faults in one room.',
    );
    await tester.enterText(
      find.byKey(const Key('worker_service_price')),
      '500',
    );
    await tester.enterText(
      find.byKey(const Key('worker_service_duration_hours')),
      '1',
    );
    await tester.enterText(
      find.byKey(const Key('worker_service_duration_minutes')),
      '30',
    );

    await tester.tap(find.byKey(const Key('worker_service_save')));
    await tester.pumpAndSettle();

    expect(repo.saveServiceCalls, 1);
    final input = repo.lastServiceInput;
    expect(input, isNotNull);
    expect(input!.title, 'Wiring check');
    expect(
      input.scopeDescription,
      'Inspect and fix wiring faults in one room.',
    );
    expect(input.pricePaise, 50000);
    expect(input.durationMinutes, 90);
    expect(input.categoryId, isNull);
    expect(input.active, isTrue);
    expect(find.text('Wiring check'), findsOneWidget);
    expect(find.byKey(const Key('worker_service_row_s1')), findsOneWidget);
    expect(find.text('₹500.00'), findsOneWidget);
    expect(find.text('1 hr 30 min'), findsOneWidget);
  });

  testWidgets('duration accepts minutes-only and rejects invalid minutes', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository();
    await _pumpServices(tester, repo);
    await tester.tap(find.byKey(const Key('worker_service_add_button')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('worker_service_title')),
      'Switch repair',
    );
    await tester.enterText(
      find.byKey(const Key('worker_service_scope')),
      'Replace a damaged wall switch safely.',
    );
    await tester.enterText(
      find.byKey(const Key('worker_service_price')),
      '250',
    );
    await tester.enterText(
      find.byKey(const Key('worker_service_duration_minutes')),
      '75',
    );
    await tester.tap(find.byKey(const Key('worker_service_save')));
    await tester.pumpAndSettle();

    expect(repo.saveServiceCalls, 0);
    expect(find.text('Minutes must be between 0 and 59.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('worker_service_duration_minutes')),
      '45',
    );
    await tester.tap(find.byKey(const Key('worker_service_save')));
    await tester.pumpAndSettle();

    expect(repo.saveServiceCalls, 1);
    expect(repo.lastServiceInput!.durationMinutes, 45);
    expect(repo.lastServiceInput!.categoryId, isNull);
    expect(find.text('45 min'), findsOneWidget);
  });

  testWidgets('edits and toggles an existing service', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      myServices: <WorkerServiceModel>[
        fakeWorkerService(
          id: 's1',
          title: 'Old title',
          categoryId: 'c1',
          categoryName: 'Electrician',
          durationMinutes: 90,
        ),
      ],
    );
    await _pumpServices(tester, repo);

    expect(find.text('Old title'), findsOneWidget);
    expect(find.text('1 hr 30 min'), findsOneWidget);
    await tester.tap(find.byKey(const Key('worker_service_edit_s1')));
    await tester.pumpAndSettle();
    expect(find.text('Edit service'), findsOneWidget);
    expect(find.byKey(const Key('worker_service_category')), findsNothing);
    expect(find.text('Category (optional)'), findsNothing);
    final TextFormField hoursField = tester.widget<TextFormField>(
      find.descendant(
        of: find.byKey(const Key('worker_service_duration_hours')),
        matching: find.byType(TextFormField),
      ),
    );
    final TextFormField minutesField = tester.widget<TextFormField>(
      find.descendant(
        of: find.byKey(const Key('worker_service_duration_minutes')),
        matching: find.byType(TextFormField),
      ),
    );
    expect(hoursField.controller!.text, '1');
    expect(minutesField.controller!.text, '30');

    await tester.enterText(
      find.byKey(const Key('worker_service_title')),
      'New title',
    );
    await tester.enterText(
      find.byKey(const Key('worker_service_price')),
      '750.50',
    );
    await tester.enterText(
      find.byKey(const Key('worker_service_duration_hours')),
      '2',
    );
    await tester.enterText(
      find.byKey(const Key('worker_service_duration_minutes')),
      '0',
    );
    await tester.tap(find.byKey(const Key('worker_service_save')));
    await tester.pumpAndSettle();

    expect(repo.saveServiceCalls, 1);
    expect(repo.lastServiceId, 's1');
    expect(repo.lastServiceInput!.title, 'New title');
    expect(repo.lastServiceInput!.pricePaise, 75050);
    expect(repo.lastServiceInput!.durationMinutes, 120);
    expect(repo.lastServiceInput!.categoryId, 'c1');
    expect(find.text('New title'), findsOneWidget);
    expect(find.text('2 hrs'), findsOneWidget);

    await tester.tap(find.byKey(const Key('worker_service_toggle_s1')));
    await tester.pumpAndSettle();
    expect(repo.saveServiceCalls, 2);
    expect(repo.lastServiceInput!.active, isFalse);
    expect(repo.lastServiceInput!.categoryId, 'c1');
    expect(repo.myServices.single.active, isFalse);
    expect(find.text('Service deactivated.'), findsOneWidget);
    expect(find.text('Inactive'), findsOneWidget);
  });

  testWidgets('load error shows a safe message', (WidgetTester tester) async {
    final FakeWorkerHiringRepository failing = FakeWorkerHiringRepository(
      serviceError: const NetworkException(),
    );
    await _pumpServices(tester, failing);
    expect(find.byKey(const Key('worker_services_error')), findsOneWidget);
    expect(
      find.text(
        'Could not reach Lee_shop. Check your internet connection and try again.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('signed-out asks to sign in without loading services', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository signedOut = FakeWorkerHiringRepository(
      currentUserId: null,
    );
    await _pumpServices(tester, signedOut);
    expect(find.text('Sign in to continue'), findsOneWidget);
    expect(find.byKey(const Key('worker_service_add_button')), findsNothing);
    expect(signedOut.listMyServicesCalls, 0);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_verification_status.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/worker_registration_screen.dart';

import 'fake_worker_hiring_repository.dart';

Future<void> _pumpRegistration(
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
        home: const WorkerRegistrationScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _selectPrimarySkill(WidgetTester tester, String skill) async {
  await tester.tap(find.byKey(const Key('worker_primary_skill')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(skill).last);
  await tester.pumpAndSettle();
}

Future<void> _selectWorkingType(WidgetTester tester, String type) async {
  await tester.tap(find.byKey(const Key('worker_working_type')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(type).last);
  await tester.pumpAndSettle();
}

Future<void> _fillForm(
  WidgetTester tester, {
  bool includeDescription = true,
}) async {
  await tester.enterText(
    find.byKey(const Key('worker_full_name')),
    'Ravi Kumar',
  );
  await tester.enterText(find.byKey(const Key('worker_mobile')), '9876543210');
  await _selectPrimarySkill(tester, 'Electrician');
  await _selectWorkingType(tester, 'Full Time');
  if (includeDescription) {
    await tester.enterText(
      find.byKey(const Key('worker_description')),
      'Wiring and electrical repairs.',
    );
  }
  await tester.enterText(find.byKey(const Key('worker_daily_salary')), '800');
  await tester.enterText(find.byKey(const Key('worker_location')), 'Chennai');
  await tester.enterText(find.byKey(const Key('worker_experience')), '5');
}

void main() {
  testWidgets('empty save shows validation errors and calls nothing', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository();
    await _pumpRegistration(tester, repo);

    await tester.tap(find.byKey(const Key('worker_save_profile')));
    await tester.pumpAndSettle();

    expect(find.text('Enter at least 2 characters'), findsOneWidget);
    expect(find.text('Enter your phone number'), findsOneWidget);
    expect(find.text('Select your primary skill'), findsOneWidget);
    expect(find.text('Select your working type'), findsOneWidget);
    expect(find.text('Enter at least 5 characters'), findsNothing);
    expect(find.text('Enter a valid daily salary'), findsOneWidget);
    expect(find.text('Enter your work location'), findsOneWidget);
    expect(repo.saveCalls, 0);
  });

  testWidgets('creates a pending profile with paise salary and availability', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository();
    await _pumpRegistration(tester, repo);

    await _fillForm(tester);
    await tester.tap(find.byKey(const Key('worker_save_profile')));
    await tester.pumpAndSettle();

    expect(repo.saveCalls, 1);
    final input = repo.lastInput;
    expect(input, isNotNull);
    expect(input!.fullName, 'Ravi Kumar');
    expect(input.mobileNumber, '9876543210');
    expect(input.primarySkill, 'Electrician');
    expect(input.workingType, 'Full Time');
    expect(input.additionalSkills, isEmpty);
    expect(input.description, 'Wiring and electrical repairs.');
    expect(input.expectedDailySalaryPaise, 80000);
    expect(input.workLocation, 'Chennai');
    expect(input.yearsExperience, 5);
    expect(input.isAvailable, isTrue);
    expect(
      find.text('Profile saved. It is waiting for administrator verification.'),
      findsOneWidget,
    );
    expect(find.text('Pending'), findsOneWidget);
  });

  testWidgets('editing an approved profile resets it to pending on save', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      profile: fakeWorker(
        status: WorkerVerificationStatus.approved,
        workingType: 'Full Time',
      ),
    );
    await _pumpRegistration(tester, repo);

    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('Ravi Kumar'), findsOneWidget);
    expect(find.text('800'), findsOneWidget);
    expect(find.text('Full Time'), findsOneWidget);
    expect(find.byKey(const Key('additional_skill_Plumber')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('worker_location')),
      'Coimbatore',
    );
    await tester.tap(find.byKey(const Key('worker_save_profile')));
    await tester.pumpAndSettle();

    expect(repo.saveCalls, 1);
    expect(repo.lastInput!.workLocation, 'Coimbatore');
    expect(repo.storedProfile!.status, WorkerVerificationStatus.pending);
    expect(find.text('Pending'), findsOneWidget);
    expect(
      find.text('Profile saved and sent for verification again.'),
      findsOneWidget,
    );
  });

  testWidgets('availability switch updates the server and keeps status', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      profile: fakeWorker(status: WorkerVerificationStatus.approved),
    );
    await _pumpRegistration(tester, repo);

    final Finder switchFinder = find.byKey(
      const Key('worker_availability_switch'),
    );
    expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();

    expect(repo.availabilityCalls, 1);
    expect(repo.storedProfile!.isAvailable, isFalse);
    expect(repo.storedProfile!.status, WorkerVerificationStatus.approved);
    expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);
    expect(find.text('You are now marked unavailable.'), findsOneWidget);
  });

  testWidgets('suspended profile is locked and shows the reviewer reason', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      profile: fakeWorker(
        status: WorkerVerificationStatus.suspended,
        statusReason: 'Safety review pending',
      ),
    );
    await _pumpRegistration(tester, repo);

    expect(find.text('This worker profile cannot be edited.'), findsOneWidget);
    expect(find.byKey(const Key('worker_save_profile')), findsNothing);
    expect(find.byKey(const Key('worker_availability_switch')), findsNothing);
    expect(find.text('Suspended'), findsOneWidget);
    expect(find.text('Safety review pending'), findsOneWidget);
  });

  testWidgets('rejected profile shows the reviewer reason and stays editable', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      profile: fakeWorker(
        fullName: 'Meena S',
        status: WorkerVerificationStatus.rejected,
        statusReason: 'Add a clearer profile photo',
      ),
    );
    await _pumpRegistration(tester, repo);

    expect(find.text('Add a clearer profile photo'), findsOneWidget);
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.text('Meena S'), findsOneWidget);
    expect(find.byKey(const Key('worker_save_profile')), findsOneWidget);
  });

  testWidgets('invalid mobile and salary show validation errors', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository();
    await _pumpRegistration(tester, repo);

    await _fillForm(tester);
    await tester.enterText(find.byKey(const Key('worker_mobile')), '12345');
    await tester.enterText(
      find.byKey(const Key('worker_daily_salary')),
      '100001',
    );
    await tester.tap(find.byKey(const Key('worker_save_profile')));
    await tester.pumpAndSettle();

    expect(find.text('Enter a valid 10-digit mobile number'), findsOneWidget);
    expect(find.text('Maximum daily salary is ₹1,00,000'), findsOneWidget);
    expect(repo.saveCalls, 0);
  });

  testWidgets('duplicate save taps while in flight only save once', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      delay: const Duration(milliseconds: 200),
    );
    await _pumpRegistration(tester, repo);

    await _fillForm(tester);
    await tester.tap(find.byKey(const Key('worker_save_profile')));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.tap(find.byKey(const Key('worker_save_profile')));
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pumpAndSettle();

    expect(repo.saveCalls, 1);
  });

  testWidgets('shows a user-safe error when saving fails', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      saveError: const ValidationFailureException(
        'Invalid profile photo path.',
      ),
    );
    await _pumpRegistration(tester, repo);

    await _fillForm(tester);
    await tester.tap(find.byKey(const Key('worker_save_profile')));
    await tester.pumpAndSettle();

    expect(repo.saveCalls, 1);
    final Finder errorText = find.byKey(const Key('worker_form_error'));
    expect(errorText, findsOneWidget);
    expect(tester.widget<Text>(errorText).data, 'Invalid profile photo path.');
    expect(find.byKey(const Key('worker_save_profile')), findsOneWidget);
  });

  testWidgets('signed-out account is asked to sign in', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      currentUserId: null,
    );
    await _pumpRegistration(tester, repo);

    expect(find.text('Sign in to continue'), findsOneWidget);
    expect(find.byKey(const Key('worker_save_profile')), findsNothing);
  });

  testWidgets('description is optional and working type choices are shown', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository();
    await _pumpRegistration(tester, repo);

    expect(find.text('Description (optional)'), findsOneWidget);
    expect(find.text('Additional skills (optional)'), findsNothing);
    expect(find.byType(FilterChip), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('worker_working_type')),
        matching: find.text('Working type'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('worker_working_type')));
    await tester.pumpAndSettle();
    expect(find.text('Part Time'), findsOneWidget);
    expect(find.text('Full Time'), findsOneWidget);
    await tester.tap(find.text('Part Time').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('worker_working_type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Full Time').last);
    await tester.pumpAndSettle();

    await _fillForm(tester, includeDescription: false);
    await tester.tap(find.byKey(const Key('worker_save_profile')));
    await tester.pumpAndSettle();

    expect(repo.saveCalls, 1);
    expect(repo.lastInput!.description, '');
    expect(repo.lastInput!.workingType, 'Full Time');
    expect(repo.storedProfile!.status, WorkerVerificationStatus.pending);
  });

  testWidgets('primary skill list uses Construction Worker instead of Mason', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      profile: fakeWorker(primarySkill: 'Mason', workingType: 'Part Time'),
    );
    await _pumpRegistration(tester, repo);

    // Legacy Mason profiles are seeded as Construction Worker.
    expect(find.text('Construction Worker'), findsOneWidget);
    expect(find.text('Mason'), findsNothing);

    await tester.tap(find.byKey(const Key('worker_primary_skill')));
    await tester.pumpAndSettle();
    expect(find.text('Construction Worker'), findsWidgets);
    expect(find.text('Mason'), findsNothing);

    await tester.tap(find.text('Construction Worker').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('worker_save_profile')));
    await tester.pumpAndSettle();

    expect(repo.saveCalls, 1);
    expect(repo.lastInput!.primarySkill, 'Construction Worker');
  });
}

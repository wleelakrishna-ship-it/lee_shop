import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_slot_model.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/worker_availability_screen.dart';

import 'fake_worker_hiring_repository.dart';

Future<void> _pumpAvailability(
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
        home: const WorkerAvailabilityScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

DateTime _tomorrowAt(int hour) {
  final DateTime now = DateTime.now();
  return DateTime(
    now.year,
    now.month,
    now.day,
    hour,
  ).add(const Duration(days: 1));
}

void main() {
  testWidgets(
    'lists slot states and only deactivates future unreserved slots',
    (WidgetTester tester) async {
      final DateTime future = DateTime.now().add(const Duration(days: 3));
      final DateTime past = DateTime.now().subtract(const Duration(days: 1));
      final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
        mySlots: <WorkerSlotModel>[
          fakeWorkerSlot(id: 'sl1', startsAt: future),
          fakeWorkerSlot(
            id: 'slr',
            startsAt: future.add(const Duration(days: 1)),
            reservationState: 'RESERVED',
          ),
          fakeWorkerSlot(id: 'sli', startsAt: future, active: false),
          fakeWorkerSlot(id: 'slp', startsAt: past),
        ],
      );
      await _pumpAvailability(tester, repo);

      expect(find.text('Available'), findsOneWidget);
      expect(find.text('Reserved'), findsOneWidget);
      expect(find.text('Inactive'), findsOneWidget);
      expect(find.text('Past'), findsOneWidget);
      expect(
        find.byKey(const Key('worker_slot_deactivate_sl1')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('worker_slot_deactivate_slr')), findsNothing);
      expect(find.byKey(const Key('worker_slot_deactivate_sli')), findsNothing);
      expect(find.byKey(const Key('worker_slot_deactivate_slp')), findsNothing);
      expect(find.text('A customer has reserved this slot.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('worker_slot_deactivate_sl1')));
      await tester.pumpAndSettle();
      expect(find.text('Deactivate this slot?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('worker_slot_confirm_deactivate')));
      await tester.pumpAndSettle();

      expect(repo.deactivateSlotCalls, 1);
      expect(repo.lastSlotId, 'sl1');
      expect(
        repo.mySlots.firstWhere((WorkerSlotModel s) => s.id == 'sl1').active,
        isFalse,
      );
      expect(find.text('Slot deactivated.'), findsOneWidget);
    },
  );

  testWidgets('adds a default future 1-hour slot', (WidgetTester tester) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository();
    await _pumpAvailability(tester, repo);

    expect(find.byKey(const Key('worker_slots_empty')), findsOneWidget);
    await tester.tap(find.byKey(const Key('worker_slot_add_button')));
    await tester.pumpAndSettle();
    expect(find.text('Add availability slot'), findsOneWidget);

    await tester.tap(find.byKey(const Key('worker_slot_save')));
    await tester.pumpAndSettle();

    expect(repo.createSlotCalls, 1);
    final input = repo.lastSlotInput;
    expect(input, isNotNull);
    expect(input!.startsAt.isUtc, isTrue);
    expect(input.endsAt.isUtc, isTrue);
    expect(input.startsAt.isAfter(DateTime.now().toUtc()), isTrue);
    expect(input.endsAt.difference(input.startsAt), const Duration(hours: 1));
    expect(repo.mySlots, hasLength(1));
    expect(find.text('Available'), findsOneWidget);
    expect(find.byKey(const Key('worker_slot_row_sl1')), findsOneWidget);
  });

  testWidgets('overlapping slot shows server validation message', (
    WidgetTester tester,
  ) async {
    final DateTime start = _tomorrowAt(9).toUtc();
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      mySlots: <WorkerSlotModel>[
        fakeWorkerSlot(
          id: 'sl1',
          startsAt: start,
          endsAt: start.add(const Duration(hours: 1)),
        ),
      ],
    );
    await _pumpAvailability(tester, repo);

    await tester.tap(find.byKey(const Key('worker_slot_add_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('worker_slot_save')));
    await tester.pumpAndSettle();

    expect(repo.createSlotCalls, 1);
    expect(repo.mySlots, hasLength(1));
    expect(find.byKey(const Key('worker_slot_form_error')), findsOneWidget);
    expect(
      find.text('This slot overlaps another active slot.'),
      findsOneWidget,
    );
    expect(find.text('Add availability slot'), findsOneWidget);
  });

  testWidgets('load error is safe', (WidgetTester tester) async {
    final FakeWorkerHiringRepository failing = FakeWorkerHiringRepository(
      slotError: const RequestTimeoutException(),
    );
    await _pumpAvailability(tester, failing);
    expect(find.byKey(const Key('worker_slots_error')), findsOneWidget);
    expect(
      find.text('The request took too long. Please try again.'),
      findsOneWidget,
    );
  });

  testWidgets('signed-out asks to sign in without loading slots', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository signedOut = FakeWorkerHiringRepository(
      currentUserId: null,
    );
    await _pumpAvailability(tester, signedOut);
    expect(find.text('Sign in to continue'), findsOneWidget);
    expect(find.byKey(const Key('worker_slot_add_button')), findsNothing);
    expect(signedOut.listMySlotsCalls, 0);
  });
}

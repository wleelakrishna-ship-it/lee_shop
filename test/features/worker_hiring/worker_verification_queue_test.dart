import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/features/admin/presentation/worker_verification_queue_screen.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_profile_model.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_profile_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_verification_status.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';

import 'fake_worker_hiring_repository.dart';

Future<void> _pumpQueue(
  WidgetTester tester,
  FakeWorkerHiringRepository repo,
) async {
  tester.view.physicalSize = const Size(1200, 2200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [workerHiringRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const WorkerVerificationQueueScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('admin approves a pending worker profile', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      pending: <WorkerProfileModel>[fakeWorker(fullName: 'Ravi Kumar')],
    );
    await _pumpQueue(tester, repo);

    expect(find.text('No pending profiles'), findsNothing);
    expect(find.text('Ravi Kumar'), findsOneWidget);

    await tester.tap(find.text('Ravi Kumar'));
    await tester.pumpAndSettle();
    expect(find.text('Electrician'), findsOneWidget);
    expect(find.byKey(const Key('moderation_approve')), findsOneWidget);
    expect(find.byKey(const Key('moderation_reject')), findsOneWidget);

    await tester.tap(find.byKey(const Key('moderation_approve')));
    await tester.pumpAndSettle();

    expect(repo.moderationCalls, hasLength(1));
    expect(repo.moderationCalls.single.workerId, 'w1');
    expect(repo.moderationCalls.single.action, WorkerAdminAction.approve);
    expect(repo.moderationCalls.single.reason, isNull);
    expect(find.text('Ravi Kumar: approved'), findsOneWidget);
    expect(find.text('No pending profiles'), findsOneWidget);
  });

  testWidgets('rejecting requires a reason before calling the server', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      pending: <WorkerProfileModel>[fakeWorker(fullName: 'Meena S')],
    );
    await _pumpQueue(tester, repo);

    await tester.tap(find.text('Meena S'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('moderation_reject')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('moderation_confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Add a short reason for the worker.'), findsOneWidget);
    expect(repo.moderationCalls, isEmpty);

    await tester.enterText(
      find.byKey(const Key('moderation_reason')),
      'Add a clearer profile photo',
    );
    await tester.tap(find.byKey(const Key('moderation_confirm')));
    await tester.pumpAndSettle();

    expect(repo.moderationCalls, hasLength(1));
    expect(repo.moderationCalls.single.action, WorkerAdminAction.reject);
    expect(repo.moderationCalls.single.reason, 'Add a clearer profile photo');
  });

  testWidgets('admin suspends an approved worker with a reason', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      approved: <WorkerProfileModel>[
        fakeWorker(
          id: 'w2',
          fullName: 'Arun P',
          status: WorkerVerificationStatus.approved,
        ),
      ],
    );
    await _pumpQueue(tester, repo);

    await tester.tap(find.text('Approved'));
    await tester.pumpAndSettle();
    expect(find.text('Arun P'), findsOneWidget);

    await tester.tap(find.text('Arun P'));
    await tester.pumpAndSettle();
    // Approved workers cannot be approved/rejected again, only suspended.
    expect(find.byKey(const Key('moderation_approve')), findsNothing);
    await tester.tap(find.byKey(const Key('moderation_suspend')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('moderation_reason')),
      'Temporary safety suspension',
    );
    await tester.tap(find.byKey(const Key('moderation_confirm')));
    await tester.pumpAndSettle();

    expect(repo.moderationCalls, hasLength(1));
    expect(repo.moderationCalls.single.workerId, 'w2');
    expect(repo.moderationCalls.single.action, WorkerAdminAction.suspend);
    expect(repo.moderationCalls.single.reason, 'Temporary safety suspension');
  });

  testWidgets('permission failure from the server is shown safely', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      pending: <WorkerProfileModel>[fakeWorker(fullName: 'Ravi Kumar')],
      moderationError: const PermissionDeniedException(),
    );
    await _pumpQueue(tester, repo);

    await tester.tap(find.text('Ravi Kumar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('moderation_approve')));
    await tester.pumpAndSettle();

    expect(find.text('You do not have permission to do that.'), findsOneWidget);
    // The profile stays in the queue.
    expect(find.text('Ravi Kumar'), findsOneWidget);
  });
}

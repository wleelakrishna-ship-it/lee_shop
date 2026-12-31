import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lee_shop/app/router/app_routes.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/features/admin/presentation/admin_home_screen.dart';
import 'package:lee_shop/features/admin/presentation/work_hire_admin_payments_screen.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_admin_models.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/marketplace_home_screen.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/work_hire_payments_screen.dart';

import 'fake_worker_hiring_repository.dart';

void _configureView(WidgetTester tester, {Size size = const Size(1200, 3600)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

FakeWorkerHiringRepository _adminRepo({
  Set<String>? permissions,
  String? userId,
}) {
  final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
    currentUserId: userId ?? (permissions == null ? 'u1' : 'admin1'),
    isAdmin: permissions != null,
  );
  if (permissions != null) repo.adminPermissions = permissions.toSet();
  return repo;
}

Future<void> _pumpHome(
  WidgetTester tester,
  FakeWorkerHiringRepository repo, {
  bool settle = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [workerHiringRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const WorkHireHomeScreen(),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _pumpAdminHome(
  WidgetTester tester,
  FakeWorkerHiringRepository repo, {
  bool settle = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [workerHiringRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(theme: AppTheme.light, home: const AdminHomeScreen()),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<GoRouter> _pumpWorkHireRouter(
  WidgetTester tester,
  FakeWorkerHiringRepository repo,
) async {
  final ProviderContainer container = ProviderContainer(
    overrides: [workerHiringRepositoryProvider.overrideWithValue(repo)],
  );
  addTearDown(container.dispose);

  final GoRouter router = GoRouter(
    initialLocation: AppRoutes.workHire,
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.workHire,
        builder: (_, _) => const WorkHireHomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.workHirePayments,
        builder: (_, _) => const WorkHirePaymentsScreen(),
      ),
      GoRoute(
        path: AppRoutes.workHireAdminPayments,
        builder: (_, _) => const WorkHireAdminPaymentsScreen(),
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
  group('Work Hire home discoverability', () {
    testWidgets('shows Payments & Receipts and opens the tracking screen', (
      WidgetTester tester,
    ) async {
      _configureView(tester);
      final FakeWorkerHiringRepository repo = _adminRepo();
      await _pumpWorkHireRouter(tester, repo);

      expect(find.byKey(const Key('work_hire_payments_card')), findsOneWidget);
      expect(find.text('Payments & Receipts'), findsOneWidget);

      await tester.tap(find.byKey(const Key('work_hire_payments_card')));
      await tester.pumpAndSettle();

      expect(find.byType(WorkHirePaymentsScreen), findsOneWidget);
      expect(
        find.byKey(const Key('work_hire_payments_test_mode_notice')),
        findsOneWidget,
      );
      expect(repo.adminContextCalls, 1);
    });

    testWidgets('paymentReconcile admin opens Payments & Reconciliation', (
      WidgetTester tester,
    ) async {
      _configureView(tester);
      final FakeWorkerHiringRepository repo = _adminRepo(
        permissions: <String>{AdminPermissions.paymentReconcile},
      );
      await _pumpWorkHireRouter(tester, repo);

      final Finder card = find.byKey(
        const Key('work_hire_admin_payments_card'),
      );
      expect(card, findsOneWidget);
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();

      expect(find.byType(WorkHireAdminPaymentsScreen), findsOneWidget);
    });

    testWidgets('hides Admin & security for non-admins and empty permissions', (
      WidgetTester tester,
    ) async {
      _configureView(tester);

      await _pumpHome(tester, _adminRepo());
      expect(find.byKey(const Key('work_hire_admin_section')), findsNothing);
      expect(
        find.byKey(const Key('work_hire_admin_payments_card')),
        findsNothing,
      );

      await _pumpHome(tester, _adminRepo(permissions: const <String>{}));
      expect(find.byKey(const Key('work_hire_admin_section')), findsNothing);
      expect(find.text('Admin & security'), findsNothing);
    });

    testWidgets('gates each Admin & security card by its permission', (
      WidgetTester tester,
    ) async {
      _configureView(tester);
      const List<String> allAdminCards = <String>[
        'work_hire_admin_verification_card',
        'work_hire_admin_categories_card',
        'work_hire_admin_bookings_card',
        'work_hire_admin_disputes_card',
        'work_hire_admin_payments_card',
        'work_hire_admin_payouts_card',
        'work_hire_admin_refunds_card',
        'work_hire_admin_audit_card',
      ];

      Future<void> pumpWith(Set<String> permissions) =>
          _pumpHome(tester, _adminRepo(permissions: permissions));

      Future<void> expectVisible(Set<String> visible) async {
        for (final String key in allAdminCards) {
          expect(
            find.byKey(Key(key)),
            visible.contains(key) ? findsOneWidget : findsNothing,
            reason: key,
          );
        }
      }

      await pumpWith(<String>{AdminPermissions.verificationReview});
      expect(find.byKey(const Key('work_hire_admin_section')), findsOneWidget);
      expect(find.text('Admin & security'), findsOneWidget);
      await expectVisible(<String>{'work_hire_admin_verification_card'});

      await pumpWith(<String>{AdminPermissions.categoryManage});
      await expectVisible(<String>{'work_hire_admin_categories_card'});

      await pumpWith(<String>{AdminPermissions.bookingSupport});
      await expectVisible(<String>{
        'work_hire_admin_bookings_card',
        'work_hire_admin_disputes_card',
      });

      await pumpWith(<String>{AdminPermissions.paymentReconcile});
      await expectVisible(<String>{
        'work_hire_admin_payments_card',
        'work_hire_admin_payouts_card',
        'work_hire_admin_refunds_card',
      });

      await pumpWith(<String>{AdminPermissions.refundRequest});
      await expectVisible(<String>{'work_hire_admin_refunds_card'});

      await pumpWith(<String>{AdminPermissions.refundApprove});
      await expectVisible(<String>{'work_hire_admin_refunds_card'});

      await pumpWith(<String>{AdminPermissions.auditRead});
      await expectVisible(<String>{'work_hire_admin_audit_card'});

      await pumpWith(AdminPermissions.all.toSet());
      await expectVisible(allAdminCards.toSet());
    });

    testWidgets('shows admin-context loading while the server check runs', (
      WidgetTester tester,
    ) async {
      _configureView(tester);
      final FakeWorkerHiringRepository repo = _adminRepo(
        permissions: AdminPermissions.all.toSet(),
      );
      repo.delay = const Duration(seconds: 1);

      await _pumpHome(tester, repo, settle: false);
      expect(
        find.byKey(const Key('work_hire_admin_context_loading')),
        findsOneWidget,
      );
      expect(find.text('Checking admin access...'), findsOneWidget);
      expect(find.byKey(const Key('work_hire_admin_section')), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('work_hire_admin_context_loading')),
        findsNothing,
      );
      expect(find.byKey(const Key('work_hire_admin_section')), findsOneWidget);
      expect(repo.adminContextCalls, 1);
    });

    testWidgets('admin-context failure shows safe copy and retry recovers', (
      WidgetTester tester,
    ) async {
      _configureView(tester);
      final FakeWorkerHiringRepository repo = _adminRepo(
        permissions: AdminPermissions.all.toSet(),
      );
      repo.adminContextError = const NetworkException(
        cause: 'internal-host-secret',
      );

      await _pumpHome(tester, repo);
      expect(
        find.byKey(const Key('work_hire_admin_context_error')),
        findsOneWidget,
      );
      expect(find.text('Could not verify admin access.'), findsOneWidget);
      expect(find.textContaining('internal-host-secret'), findsNothing);
      expect(
        find.text(
          'Could not reach Lee_shop. Check your internet connection and '
          'try again.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('work_hire_admin_section')), findsNothing);
      expect(repo.adminContextCalls, 1);

      repo.adminContextError = null;
      await tester.tap(find.byKey(const Key('work_hire_admin_context_retry')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('work_hire_admin_context_error')),
        findsNothing,
      );
      expect(find.byKey(const Key('work_hire_admin_section')), findsOneWidget);
      expect(repo.adminContextCalls, 2);
    });
  });

  group('Admin home admin-context states', () {
    testWidgets('shows loading while the server check runs', (
      WidgetTester tester,
    ) async {
      _configureView(tester);
      final FakeWorkerHiringRepository repo = _adminRepo(
        permissions: AdminPermissions.all.toSet(),
      );
      repo.delay = const Duration(seconds: 1);

      await _pumpAdminHome(tester, repo, settle: false);
      expect(find.byKey(const Key('admin_context_loading')), findsOneWidget);
      expect(find.text('Checking admin access...'), findsOneWidget);
      expect(find.text('Manage Categories'), findsOneWidget);
      expect(
        find.byKey(const Key('admin_work_hire_payments_button')),
        findsNothing,
      );

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('admin_context_loading')), findsNothing);
      expect(
        find.byKey(const Key('admin_work_hire_payments_button')),
        findsOneWidget,
      );
      expect(repo.adminContextCalls, 1);
    });

    testWidgets('shows safe error and retry recovers Work Hire links', (
      WidgetTester tester,
    ) async {
      _configureView(tester);
      final FakeWorkerHiringRepository repo = _adminRepo(
        permissions: AdminPermissions.all.toSet(),
      );
      repo.adminContextError = const NetworkException(
        cause: 'admin-host-secret',
      );

      await _pumpAdminHome(tester, repo);
      expect(find.byKey(const Key('admin_context_error')), findsOneWidget);
      expect(find.text('Could not verify admin access'), findsOneWidget);
      expect(find.textContaining('admin-host-secret'), findsNothing);
      expect(find.text('Manage Categories'), findsOneWidget);
      expect(
        find.byKey(const Key('admin_work_hire_payments_button')),
        findsNothing,
      );
      expect(repo.adminContextCalls, 1);

      repo.adminContextError = null;
      await tester.ensureVisible(find.byKey(const Key('admin_context_retry')));
      await tester.tap(find.byKey(const Key('admin_context_retry')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('admin_context_error')), findsNothing);
      expect(
        find.byKey(const Key('admin_work_hire_bookings_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('admin_work_hire_payments_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('admin_work_hire_audit_log_button')),
        findsOneWidget,
      );
      expect(repo.adminContextCalls, 2);
    });
  });
}

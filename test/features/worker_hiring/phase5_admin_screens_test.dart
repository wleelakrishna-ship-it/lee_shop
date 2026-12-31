import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/core/format/money.dart';
import 'package:lee_shop/features/admin/presentation/admin_home_screen.dart';
import 'package:lee_shop/features/admin/presentation/work_hire_admin_audit_log_screen.dart';
import 'package:lee_shop/features/admin/presentation/work_hire_admin_booking_detail_screen.dart';
import 'package:lee_shop/features/admin/presentation/work_hire_admin_bookings_screen.dart';
import 'package:lee_shop/features/admin/presentation/work_hire_admin_disputes_screen.dart';
import 'package:lee_shop/features/admin/presentation/work_hire_admin_payments_screen.dart';
import 'package:lee_shop/features/admin/presentation/work_hire_admin_payout_readiness_screen.dart';
import 'package:lee_shop/features/admin/presentation/work_hire_admin_refunds_screen.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_admin_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_payment_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';

import 'fake_worker_hiring_repository.dart';
import 'phase3_test_support.dart';

void _configureView(WidgetTester tester, {Size size = const Size(1400, 4000)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpScreen(
  WidgetTester tester,
  FakeWorkerHiringRepository repo,
  Widget home, {
  Size size = const Size(1400, 4000),
  Key? scopeKey,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  await tester.pumpWidget(
    ProviderScope(
      key: scopeKey ?? UniqueKey(),
      overrides: [workerHiringRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(theme: AppTheme.light, home: home),
    ),
  );
  await tester.pumpAndSettle();
}

void _asAdmin(
  FakeWorkerHiringRepository repo, {
  String userId = 'admin1',
  Set<String>? permissions,
}) {
  repo.currentUserId = userId;
  repo.isAdmin = true;
  repo.adminPermissions = permissions ?? AdminPermissions.all.toSet();
}

Future<WorkBookingModel> _bookAndPayAdvance(
  Phase3Env env, {
  String requestKey = 'req_p5_ui_reserve_0001',
}) async {
  final WorkBookingModel created = await env.reserve(requestKey: requestKey);
  final PaymentOrderModel order = await env.createOrder(created.id);
  await env.confirm(created.id, order.attemptId);
  return (await env.repo.getBooking(created.id))!;
}

Future<WorkBookingModel> _completeBooking(Phase3Env env) async {
  final WorkBookingModel booking = await _bookAndPayAdvance(env);
  env.repo.currentUserId = kP3WorkerUserId;
  await env.act(
    bookingId: booking.id,
    action: BookingEngineAction.accept,
    requestKey: 'req_p5_ui_accept_0001',
    expectedVersion: 2,
  );
  await env.act(
    bookingId: booking.id,
    action: BookingEngineAction.start,
    requestKey: 'req_p5_ui_start_0001',
    expectedVersion: 3,
  );
  await env.act(
    bookingId: booking.id,
    action: BookingEngineAction.markWorkDone,
    requestKey: 'req_p5_ui_done_0001',
    expectedVersion: 4,
  );
  env.repo.currentUserId = kP3CustomerId;
  await env.act(
    bookingId: booking.id,
    action: BookingEngineAction.confirmWork,
    requestKey: 'req_p5_ui_confirm_0001',
    expectedVersion: 5,
  );
  final PaymentOrderModel balanceOrder = await env.createOrder(
    booking.id,
    purpose: PaymentPurpose.balance,
    requestKey: 'req_p5_ui_balance_order',
  );
  await env.confirm(
    booking.id,
    balanceOrder.attemptId,
    requestKey: 'req_p5_ui_balance_confirm',
  );
  return (await env.repo.getBooking(booking.id))!;
}

Future<WorkBookingModel> _disputedBooking(Phase3Env env) async {
  final WorkBookingModel booking = await _bookAndPayAdvance(env);
  env.repo.currentUserId = kP3WorkerUserId;
  await env.act(
    bookingId: booking.id,
    action: BookingEngineAction.accept,
    requestKey: 'req_p5_ui_accept_0001',
    expectedVersion: 2,
  );
  env.repo.currentUserId = kP3CustomerId;
  await env.act(
    bookingId: booking.id,
    action: BookingEngineAction.openDispute,
    reason: 'Worker did not arrive on time',
    requestKey: 'req_p5_ui_dispute_0001',
    expectedVersion: 3,
    disputeCategory: DisputeCategory.noShow,
  );
  return (await env.repo.getBooking(booking.id))!;
}

AdminReconciliationCase _case({
  required String id,
  required String status,
  required DateTime createdAt,
  String bookingId = 'b1',
}) {
  return AdminReconciliationCase(
    id: id,
    bookingId: bookingId,
    provider: 'razorpay',
    kind: 'CAPTURE_MISMATCH',
    amountPaise: 5000,
    details: 'Provider reported a capture after a timeout.',
    status: status,
    resolutionNote: status == 'RESOLVED' ? 'Checked with provider' : null,
    resolvedBy: status == 'RESOLVED' ? 'admin2' : null,
    resolvedAt: status == 'RESOLVED' ? createdAt : null,
    createdAt: createdAt,
    updatedAt: createdAt,
    bookingStatus: 'CONFIRMED',
    customerName: 'Ravi Customer',
    workerName: 'Ravi Kumar',
  );
}

void main() {
  group('Phase 5 admin home gating', () {
    testWidgets('keeps legacy tools and gates Work Hire links by permission', (
      WidgetTester tester,
    ) async {
      _configureView(tester, size: const Size(1200, 3200));
      final Phase3Env env = Phase3Env(currentUserId: 'admin1', isAdmin: true);
      final FakeWorkerHiringRepository repo = env.repo;

      Future<void> pumpHome(Set<String> permissions) async {
        _asAdmin(repo, permissions: permissions);
        await _pumpScreen(
          tester,
          repo,
          const AdminHomeScreen(),
          size: const Size(1200, 3200),
        );
      }

      Future<void> expectLegacyTools() async {
        expect(find.byType(ListView), findsOneWidget);
        for (final String label in <String>[
          'Manage Categories',
          'Manage Products',
          'Manage Orders',
          'Worker Verification',
          'Work Hire Categories',
          'Store Settings',
        ]) {
          expect(find.text(label), findsOneWidget, reason: label);
        }
        expect(
          find.byKey(const Key('admin_work_hire_categories_button')),
          findsOneWidget,
        );
        expect(find.byTooltip('Notifications'), findsOneWidget);
      }

      await pumpHome(<String>{AdminPermissions.bookingSupport});
      await expectLegacyTools();
      expect(
        find.byKey(const Key('admin_work_hire_bookings_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('admin_work_hire_disputes_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('admin_work_hire_payments_button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('admin_work_hire_payout_readiness_button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('admin_work_hire_refunds_button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('admin_work_hire_audit_log_button')),
        findsNothing,
      );

      await pumpHome(<String>{AdminPermissions.paymentReconcile});
      await expectLegacyTools();
      expect(
        find.byKey(const Key('admin_work_hire_bookings_button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('admin_work_hire_disputes_button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('admin_work_hire_payments_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('admin_work_hire_payout_readiness_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('admin_work_hire_refunds_button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('admin_work_hire_audit_log_button')),
        findsNothing,
      );

      await pumpHome(<String>{AdminPermissions.auditRead});
      await expectLegacyTools();
      expect(
        find.byKey(const Key('admin_work_hire_bookings_button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('admin_work_hire_payments_button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('admin_work_hire_refunds_button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('admin_work_hire_audit_log_button')),
        findsOneWidget,
      );

      await pumpHome(<String>{});
      await expectLegacyTools();
      expect(
        find.byKey(const Key('admin_work_hire_audit_log_button')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('admin_work_hire_bookings_button')),
        findsNothing,
      );
    });
  });

  group('Phase 5 admin support screens', () {
    testWidgets('bookings screen filters, searches and opens detail', (
      WidgetTester tester,
    ) async {
      _configureView(tester, size: const Size(1400, 3000));
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _bookAndPayAdvance(env);
      _asAdmin(
        env.repo,
        permissions: <String>{AdminPermissions.bookingSupport},
      );

      await _pumpScreen(
        tester,
        env.repo,
        const WorkHireAdminBookingsScreen(),
        size: const Size(1400, 3000),
      );

      expect(find.byKey(const Key('admin_bookings_screen')), findsOneWidget);
      expect(
        find.byKey(Key('admin_booking_row_${booking.id}')),
        findsOneWidget,
      );
      expect(find.text('Wiring check'), findsOneWidget);
      expect(find.text('Booking ${booking.id}'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('admin_bookings_query')),
        'Ravi',
      );
      await tester.tap(find.byKey(const Key('admin_bookings_search')));
      await tester.pumpAndSettle();
      expect(env.repo.lastAdminQuery, 'Ravi');
      expect(
        find.byKey(Key('admin_booking_row_${booking.id}')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const Key('admin_bookings_status_COMPLETED')),
      );
      await tester.pumpAndSettle();
      expect(env.repo.lastAdminStatus, 'COMPLETED');
      expect(find.byKey(const Key('admin_bookings_empty')), findsOneWidget);

      await tester.tap(find.byKey(const Key('admin_bookings_status_ALL')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(Key('admin_booking_row_${booking.id}')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(Key('admin_booking_row_${booking.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin_booking_detail_screen')), findsOne);
      expect(env.repo.adminGetBookingDetailCalls, 1);
      expect(env.repo.auditEntries.last.action, 'booking.detail.view');
    });

    testWidgets('support detail shows private fields and requests refunds', (
      WidgetTester tester,
    ) async {
      _configureView(tester, size: const Size(1400, 5200));
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _bookAndPayAdvance(env);
      _asAdmin(
        env.repo,
        permissions: <String>{
          AdminPermissions.bookingSupport,
          AdminPermissions.refundRequest,
        },
      );

      await _pumpScreen(
        tester,
        env.repo,
        WorkHireAdminBookingDetailScreen(bookingId: booking.id),
        size: const Size(1400, 5200),
      );

      expect(
        find.byKey(const Key('admin_booking_private_details')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('admin_booking_private_restricted')),
        findsNothing,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('admin_booking_service_address')),
            )
            .data,
        kP3Address,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('admin_booking_contact_number')))
            .data,
        kP3Contact,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('admin_booking_task_notes')))
            .data,
        kP3Notes,
      );
      expect(find.text('Money snapshot (integer paise)'), findsOneWidget);
      expect(find.byKey(const Key('admin_booking_flags')), findsOneWidget);

      await tester.tap(find.byKey(const Key('admin_refund_request_submit')));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a valid refund amount in rupees.'),
        findsOneWidget,
      );
      expect(env.repo.requestAdminRefundCalls, 0);

      await tester.enterText(
        find.byKey(const Key('admin_refund_amount')),
        '999999',
      );
      await tester.enterText(
        find.byKey(const Key('admin_refund_reason')),
        'Too large',
      );
      await tester.tap(find.byKey(const Key('admin_refund_request_submit')));
      await tester.pumpAndSettle();
      expect(
        find.text('Refund cannot exceed the booking total.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('admin_refund_amount')),
        '100',
      );
      await tester.enterText(
        find.byKey(const Key('admin_refund_reason')),
        'no',
      );
      await tester.tap(find.byKey(const Key('admin_refund_request_submit')));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a reason (at least 3 characters).'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('admin_refund_reason')),
        'Service not completed',
      );
      await tester.tap(find.byKey(const Key('admin_refund_request_submit')));
      await tester.pumpAndSettle();

      expect(env.repo.requestAdminRefundCalls, 1);
      expect(env.repo.lastAdminRefundAmountPaise, 10000);
      expect(env.repo.lastAdminRefundReason, 'Service not completed');
      expect(
        find.text(
          'Refund requested. A different administrator must approve it '
          'before processing.',
        ),
        findsOneWidget,
      );
      final stored = env.repo.refundsFor(booking.id).single;
      expect(stored.status, 'REQUESTED');
      expect(stored.requestedBy, 'admin1');
      expect(stored.approvedBy, isNull);
    });

    testWidgets('non-support detail masks private fields and hides refunds', (
      WidgetTester tester,
    ) async {
      _configureView(tester, size: const Size(1400, 5200));
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _bookAndPayAdvance(env);
      _asAdmin(
        env.repo,
        permissions: <String>{AdminPermissions.paymentReconcile},
      );

      await _pumpScreen(
        tester,
        env.repo,
        WorkHireAdminBookingDetailScreen(bookingId: booking.id),
        size: const Size(1400, 5200),
      );

      expect(
        find.byKey(const Key('admin_booking_private_restricted')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('admin_booking_private_details')),
        findsNothing,
      );
      expect(find.textContaining(kP3Address), findsNothing);
      expect(find.textContaining(kP3Contact), findsNothing);
      expect(find.textContaining(kP3Notes), findsNothing);
      expect(
        find.byKey(const Key('admin_refund_request_submit')),
        findsNothing,
      );
      expect(find.text('Money snapshot (integer paise)'), findsOneWidget);
      final AdminAuditLogEntry audit = env.repo.auditEntries.last;
      expect(audit.action, 'booking.detail.view');
      expect(audit.metadata['private_details_included'], isFalse);
      expect(audit.metadata['support_scope'], isFalse);
    });

    testWidgets('admin screens surface safe permission and server errors', (
      WidgetTester tester,
    ) async {
      _configureView(tester, size: const Size(1400, 3000));
      final Phase3Env env = Phase3Env();
      _asAdmin(env.repo, permissions: <String>{AdminPermissions.auditRead});

      await _pumpScreen(
        tester,
        env.repo,
        const WorkHireAdminBookingsScreen(),
        size: const Size(1400, 3000),
      );
      expect(find.byKey(const Key('admin_bookings_error')), findsOneWidget);
      expect(
        find.text('You do not have permission to view support bookings.'),
        findsOneWidget,
      );
      expect(env.repo.lastAdminQuery, isNull);

      env.repo.phase3Error = const ValidationFailureException(
        'Server denied access.',
      );
      _asAdmin(
        env.repo,
        permissions: <String>{AdminPermissions.paymentReconcile},
      );
      await _pumpScreen(
        tester,
        env.repo,
        const WorkHireAdminPayoutReadinessScreen(),
        size: const Size(1400, 3000),
      );
      expect(env.repo.adminListPayoutReadinessCalls, greaterThanOrEqualTo(1));
      expect(
        find.byKey(const Key('admin_payout_readiness_error')),
        findsOneWidget,
      );
      expect(find.text('Server denied access.'), findsOneWidget);
    });
  });

  group('Phase 5 payments and refunds screens', () {
    testWidgets('payments screen resolves open reconciliation cases', (
      WidgetTester tester,
    ) async {
      _configureView(tester, size: const Size(1400, 3200));
      final Phase3Env env = Phase3Env();
      final WorkBookingModel created = await env.reserve(
        requestKey: 'req_p5_ui_pay_reserve',
      );
      final PaymentOrderModel order = await env.createOrder(created.id);
      await env.confirm(created.id, order.attemptId);
      env.repo.reconciliationCases.add(
        _case(
          id: 'rc_open',
          status: 'OPEN',
          createdAt: DateTime.utc(2026, 6, 1, 9),
          bookingId: created.id,
        ),
      );
      _asAdmin(
        env.repo,
        permissions: <String>{AdminPermissions.paymentReconcile},
      );

      await _pumpScreen(
        tester,
        env.repo,
        const WorkHireAdminPaymentsScreen(),
        size: const Size(1400, 3200),
      );

      expect(find.byKey(const Key('admin_payments_screen')), findsOneWidget);
      expect(
        find.byKey(Key('admin_payment_row_${order.attemptId}')),
        findsOneWidget,
      );
      expect(find.textContaining('Payment mode: test'), findsOneWidget);
      expect(find.textContaining('payouts disabled'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('admin_payments_tab_reconciliation')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('admin_reconciliation_row_rc_open')),
        findsOneWidget,
      );
      expect(find.textContaining('CAPTURE_MISMATCH'), findsOneWidget);

      await tester.tap(find.byKey(const Key('admin_reconcile_case_rc_open')));
      await tester.pumpAndSettle();
      expect(find.text('Resolve reconciliation case'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('admin_reconcile_note')),
        'no',
      );
      await tester.tap(find.byKey(const Key('admin_reconcile_submit')));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a note explaining how this case was checked.'),
        findsOneWidget,
      );
      expect(env.repo.adminResolveReconciliationCaseCalls, 0);

      await tester.enterText(
        find.byKey(const Key('admin_reconcile_note')),
        'Checked provider dashboard',
      );
      await tester.tap(find.byKey(const Key('admin_reconcile_submit')));
      await tester.pumpAndSettle();

      expect(env.repo.lastResolvedCaseId, 'rc_open');
      expect(
        env.repo.auditEntries.last.action,
        'payment.reconciliation.resolve',
      );
      expect(find.text('Reconciliation case resolved.'), findsOneWidget);
      expect(
        find.byKey(const Key('admin_reconciliation_empty')),
        findsOneWidget,
      );
    });

    testWidgets('refunds screen enforces two-person approval UI', (
      WidgetTester tester,
    ) async {
      _configureView(tester, size: const Size(1400, 3200));
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _bookAndPayAdvance(env);
      _asAdmin(
        env.repo,
        userId: 'admin1',
        permissions: <String>{AdminPermissions.refundRequest},
      );
      final RefundRequestResult requested = await env.repo.requestAdminRefund(
        bookingId: booking.id,
        amountPaise: 2000,
        reason: 'Service issue',
        requestKey: 'req_p5_ui_refund_0001',
      );

      await _pumpScreen(
        tester,
        env.repo,
        const WorkHireAdminRefundsScreen(),
        size: const Size(1400, 3200),
      );
      expect(find.byKey(const Key('admin_refunds_screen')), findsOneWidget);
      expect(
        find.byKey(const Key('admin_refunds_policy_notice')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('admin_refund_row_${requested.refundId}')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('admin_refund_waiting_${requested.refundId}')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('admin_refund_approve_${requested.refundId}')),
        findsNothing,
      );
      expect(find.text('Requested by admin1'), findsOneWidget);

      _asAdmin(
        env.repo,
        userId: 'admin2',
        permissions: <String>{AdminPermissions.refundApprove},
      );
      await _pumpScreen(
        tester,
        env.repo,
        const WorkHireAdminRefundsScreen(),
        size: const Size(1400, 3200),
      );
      expect(
        find.byKey(Key('admin_refund_approve_${requested.refundId}')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('admin_refund_waiting_${requested.refundId}')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(Key('admin_refund_approve_${requested.refundId}')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.byKey(const Key('admin_refund_approve_note')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('admin_refund_approve_note')),
        'Verified provider refund',
      );
      await tester.tap(find.byKey(const Key('admin_refund_approve_submit')));
      await tester.pumpAndSettle();

      expect(env.repo.adminApproveRefundCalls, 1);
      expect(env.repo.auditEntries.last.action, 'refund.approve');
      expect(env.repo.auditEntries.last.actorId, 'admin2');
      final stored = env.repo.refundsFor(booking.id).single;
      expect(stored.approvedBy, 'admin2');
      expect(stored.approvalNote, 'Verified provider refund');
      expect(
        find.text(
          'Refund approved. It can now be processed by an authorized admin.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('admin_refund_approve_${requested.refundId}')),
        findsNothing,
      );
    });
  });

  group('Phase 5 disputes, payout readiness and audit screens', () {
    testWidgets('disputes screen assigns and resolves with validation', (
      WidgetTester tester,
    ) async {
      _configureView(tester, size: const Size(1400, 3200));
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _disputedBooking(env);
      _asAdmin(
        env.repo,
        permissions: <String>{AdminPermissions.bookingSupport},
      );
      final AdminDisputeItem dispute =
          (await env.repo.adminListDisputes()).items.single;
      expect(dispute.bookingId, booking.id);

      await _pumpScreen(
        tester,
        env.repo,
        const WorkHireAdminDisputesScreen(),
        size: const Size(1400, 3200),
      );
      expect(find.byKey(const Key('admin_disputes_screen')), findsOneWidget);
      expect(
        find.byKey(Key('admin_dispute_row_${dispute.id}')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(Key('admin_dispute_assign_${dispute.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Assign dispute'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('admin_dispute_assignee')),
        'admin3',
      );
      await tester.tap(find.byKey(const Key('admin_dispute_assign_submit')));
      await tester.pumpAndSettle();

      expect(env.repo.adminAssignDisputeCalls, 1);
      expect(env.repo.auditEntries.last.action, 'dispute.assign');
      expect(find.text('Dispute assigned.'), findsOneWidget);
      expect(find.textContaining('Assigned to Admin admin3'), findsOneWidget);
      // Let the assignment snackbar dismiss before the next action's message.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(Key('admin_dispute_resolve_${dispute.id}')));
      await tester.pumpAndSettle();
      expect(find.text('Resolve dispute'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('dispute_resolution_note')),
        'no',
      );
      await tester.tap(find.byKey(const Key('dispute_resolve_submit')));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a resolution note (at least 5 characters).'),
        findsOneWidget,
      );
      expect(env.repo.resolveDisputeCalls, 0);

      await tester.enterText(
        find.byKey(const Key('dispute_resolution_note')),
        'Resolved in support',
      );
      await tester.tap(find.byKey(const Key('dispute_resolve_submit')));
      await tester.pumpAndSettle();

      expect(env.repo.resolveDisputeCalls, 1);
      expect(env.repo.lastResolveDisputeId, dispute.id);
      final AdminAuditLogEntry audit = env.repo.auditEntries.last;
      expect(audit.action, 'dispute.resolve');
      expect(audit.metadata['outcome'], 'CANCEL');
      expect(find.text('Dispute resolved.'), findsOneWidget);
      expect(
        find.byKey(Key('admin_dispute_assign_${dispute.id}')),
        findsNothing,
      );
      expect(
        find.byKey(Key('admin_dispute_resolve_${dispute.id}')),
        findsNothing,
      );
    });

    testWidgets('payout readiness shows planning-only test estimates', (
      WidgetTester tester,
    ) async {
      _configureView(tester, size: const Size(1400, 3200));
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _completeBooking(env);
      _asAdmin(
        env.repo,
        permissions: <String>{AdminPermissions.paymentReconcile},
      );

      await _pumpScreen(
        tester,
        env.repo,
        const WorkHireAdminPayoutReadinessScreen(),
        size: const Size(1400, 3200),
      );

      expect(
        find.byKey(const Key('admin_payout_readiness_screen')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('admin_payout_settings')), findsOneWidget);
      expect(
        find.byKey(const Key('admin_payout_privacy_notice')),
        findsOneWidget,
      );
      expect(find.textContaining('Planning only'), findsOneWidget);
      expect(find.textContaining('payouts disabled'), findsOneWidget);
      expect(find.text('Not collected'), findsNWidgets(2));
      expect(find.text('DEFERRED_NO_DOCUMENT_COLLECTION'), findsNWidgets(2));
      expect(find.byKey(Key('admin_payout_row_${booking.id}')), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(Key('admin_payout_estimate_${booking.id}')),
            )
            .data,
        Money.formatPaise(45000),
      );
      expect(find.text('NOT_ELIGIBLE'), findsOneWidget);
      expect(find.text('estimate_only'), findsOneWidget);
      expect(env.repo.adminListPayoutReadinessCalls, 1);
    });

    testWidgets('audit log paginates older entries and resets on refresh', (
      WidgetTester tester,
    ) async {
      _configureView(tester, size: const Size(1400, 18000));
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _bookAndPayAdvance(env);
      _asAdmin(
        env.repo,
        permissions: <String>{
          AdminPermissions.bookingSupport,
          AdminPermissions.auditRead,
        },
      );
      for (int i = 0; i < 51; i++) {
        await env.repo.adminGetBookingDetail(booking.id);
      }
      expect(env.repo.auditEntries, hasLength(51));

      await _pumpScreen(
        tester,
        env.repo,
        const WorkHireAdminAuditLogScreen(),
        size: const Size(1400, 18000),
      );

      expect(find.byKey(const Key('admin_audit_log_screen')), findsOneWidget);
      expect(find.byKey(const Key('admin_audit_row_51')), findsOneWidget);
      expect(find.byKey(const Key('admin_audit_row_2')), findsOneWidget);
      expect(find.byKey(const Key('admin_audit_row_1')), findsNothing);
      final Finder loadMore = find.byKey(
        const Key('admin_audit_log_load_more'),
      );
      expect(loadMore, findsOneWidget);

      await tester.ensureVisible(loadMore);
      await tester.pumpAndSettle();
      await tester.tap(loadMore);
      await tester.pumpAndSettle();
      expect(env.repo.adminListAuditLogCalls, 2);
      expect(find.byKey(const Key('admin_audit_row_1')), findsOneWidget);
      expect(loadMore, findsNothing);
      expect(find.textContaining('admin1'), findsWidgets);
      expect(find.textContaining('booking.detail.view'), findsWidgets);

      await tester.tap(find.byKey(const Key('admin_audit_log_refresh')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('admin_audit_row_1')), findsNothing);
      expect(find.byKey(const Key('admin_audit_row_51')), findsOneWidget);
      expect(loadMore, findsOneWidget);
    });
  });
}

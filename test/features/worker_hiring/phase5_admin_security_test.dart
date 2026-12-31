import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_admin_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_category_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_payment_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_profile_model.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/work_category_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_booking_status.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_profile_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_verification_status.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';

import 'fake_worker_hiring_repository.dart';
import 'phase3_test_support.dart';

ProviderContainer _container(Phase3Env env) {
  final ProviderContainer container = ProviderContainer(
    overrides: [workerHiringRepositoryProvider.overrideWithValue(env.repo)],
  );
  addTearDown(container.dispose);
  return container;
}

void _asAdmin(
  FakeWorkerHiringRepository repo, {
  String userId = 'admin1',
  Set<String>? permissions,
}) {
  repo.currentUserId = userId;
  repo.isAdmin = true;
  if (permissions != null) repo.adminPermissions = permissions;
}

Future<WorkBookingModel> _bookAndPayAdvance(
  Phase3Env env, {
  String requestKey = 'req_p5_reserve_0001',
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
    requestKey: 'req_p5_accept_0001',
    expectedVersion: 2,
  );
  await env.act(
    bookingId: booking.id,
    action: BookingEngineAction.start,
    requestKey: 'req_p5_start_0001',
    expectedVersion: 3,
  );
  await env.act(
    bookingId: booking.id,
    action: BookingEngineAction.markWorkDone,
    requestKey: 'req_p5_done_0001',
    expectedVersion: 4,
  );
  env.repo.currentUserId = kP3CustomerId;
  await env.act(
    bookingId: booking.id,
    action: BookingEngineAction.confirmWork,
    requestKey: 'req_p5_confirm_0001',
    expectedVersion: 5,
  );
  final PaymentOrderModel balanceOrder = await env.createOrder(
    booking.id,
    purpose: PaymentPurpose.balance,
    requestKey: 'req_p5_balance_order',
  );
  await env.confirm(
    booking.id,
    balanceOrder.attemptId,
    requestKey: 'req_p5_balance_confirm',
  );
  return (await env.repo.getBooking(booking.id))!;
}

Future<WorkBookingModel> _disputedBooking(Phase3Env env) async {
  final WorkBookingModel booking = await _bookAndPayAdvance(env);
  env.repo.currentUserId = kP3WorkerUserId;
  await env.act(
    bookingId: booking.id,
    action: BookingEngineAction.accept,
    requestKey: 'req_p5_accept_0001',
    expectedVersion: 2,
  );
  env.repo.currentUserId = kP3CustomerId;
  await env.act(
    bookingId: booking.id,
    action: BookingEngineAction.openDispute,
    reason: 'Worker did not arrive on time',
    requestKey: 'req_p5_dispute_0001',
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
    amountPaise: 4500,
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

Matcher _throwsAppException<T extends AppException>([String? message]) {
  if (message == null) return throwsA(isA<T>());
  return throwsA(
    isA<T>().having((T e) => e.userMessage, 'userMessage', message),
  );
}

void main() {
  group('Phase 5 admin models', () {
    test('permission catalog and context parsing are least-privilege', () {
      expect(AdminPermissions.all, <String>[
        'verification.review',
        'booking.support',
        'refund.request',
        'refund.approve',
        'payment.reconcile',
        'category.manage',
        'audit.read',
      ]);

      final AdminContext parsed = AdminContext.fromJson(<String, dynamic>{
        'is_admin': true,
        'permissions': <dynamic>[
          'audit.read',
          ' booking.support ',
          '',
          123,
          null,
          'audit.read',
        ],
      });
      expect(parsed.isAdmin, isTrue);
      expect(parsed.permissions, <String>{'audit.read', 'booking.support'});
      expect(parsed.sortedPermissions, <String>[
        'audit.read',
        'booking.support',
      ]);
      expect(parsed.can(AdminPermissions.auditRead), isTrue);
      expect(parsed.can(AdminPermissions.bookingSupport), isTrue);
      expect(parsed.can(AdminPermissions.refundApprove), isFalse);
      expect(parsed.hasAnyAdminPermission, isTrue);

      final AdminContext notAdmin = AdminContext.fromJson(<String, dynamic>{
        'is_admin': false,
        'permissions': <dynamic>['audit.read'],
      });
      expect(notAdmin.isAdmin, isFalse);
      expect(notAdmin.permissions, isEmpty);
      expect(notAdmin.can(AdminPermissions.auditRead), isFalse);
      expect(notAdmin.hasAnyAdminPermission, isFalse);
      expect(AdminContext.signedOut.hasAnyAdminPermission, isFalse);
    });

    test('parses refund, reconciliation and payout readiness payloads', () {
      final AdminRefundItem refund = AdminRefundItem.fromJson(<String, dynamic>{
        'id': 'r1',
        'booking_id': 'b1',
        'amount_paise': 5000,
        'reason': 'Goodwill',
        'status': 'REQUESTED',
        'provider': 'razorpay',
        'created_at': '2026-12-20T10:00:00.000Z',
        'updated_at': '2026-12-20T10:05:00.000Z',
        'requested_by': 'admin1',
        'needs_approval': true,
        'can_approve': false,
      });
      expect(refund.amountPaise, 5000);
      expect(refund.statusLabel, 'Refund requested');
      expect(refund.requestedBy, 'admin1');
      expect(refund.approvedBy, isNull);
      expect(refund.needsApproval, isTrue);
      expect(refund.canApprove, isFalse);
      expect(refund.createdAt, DateTime.utc(2026, 12, 20, 10));

      final AdminPayoutReadiness defaults = AdminPayoutReadiness.fromJson(
        const <String, dynamic>{},
      );
      expect(defaults.settings.provider, 'razorpay');
      expect(defaults.settings.paymentMode, 'test');
      expect(defaults.settings.livePaymentsEnabled, isFalse);
      expect(defaults.settings.payoutsEnabled, isFalse);
      expect(defaults.privacyNotice.identityDocumentsCollected, isFalse);
      expect(defaults.privacyNotice.bankDocumentsCollected, isFalse);
      expect(
        defaults.privacyNotice.onboardingStatus,
        'DEFERRED_NO_DOCUMENT_COLLECTION',
      );
      expect(defaults.items, isEmpty);
      expect(defaults.hasMore, isFalse);

      final AdminPayoutReadiness full = AdminPayoutReadiness.fromJson(
        <String, dynamic>{
          'settings': <String, dynamic>{
            'provider': 'razorpay',
            'payment_mode': 'test',
            'live_payments_enabled': false,
            'payouts_enabled': false,
          },
          'privacy_notice': <String, dynamic>{
            'identity_documents_collected': false,
            'bank_documents_collected': false,
            'onboarding_status': 'DEFERRED_NO_DOCUMENT_COLLECTION',
          },
          'items': <dynamic>[
            <String, dynamic>{
              'booking_id': 'b1',
              'booking_status': 'COMPLETED',
              'worker_name': 'Ravi Kumar',
              'customer_name': 'Meena',
              'captured_paise': 50000,
              'refunded_paise': 0,
              'commission_paise': 5000,
              'estimated_worker_share_paise': 45000,
              'transfer_status': 'NOT_ELIGIBLE',
              'note': 'estimate_only',
            },
          ],
          'has_more': true,
        },
      );
      expect(full.items.single.bookingId, 'b1');
      expect(full.items.single.estimatedWorkerSharePaise, 45000);
      expect(full.items.single.transferStatus, 'NOT_ELIGIBLE');
      expect(full.items.single.note, 'estimate_only');
      expect(
        full.items.single.onboardingStatus,
        'DEFERRED_NO_DOCUMENT_COLLECTION',
      );
      expect(full.hasMore, isTrue);

      final AdminReconciliationCaseListResult cases =
          AdminReconciliationCaseListResult.fromJson(<String, dynamic>{
            'items': <dynamic>[
              <String, dynamic>{
                'id': 'rc1',
                'booking_id': 'b1',
                'provider': 'razorpay',
                'kind': 'CAPTURE_MISMATCH',
                'amount_paise': 5000,
                'status': 'OPEN',
                'created_at': '2026-12-20T10:00:00.000Z',
                'updated_at': '2026-12-20T10:00:00.000Z',
              },
            ],
            'has_more': false,
          });
      expect(cases.items.single.isOpen, isTrue);
      expect(cases.items.single.amountPaise, 5000);
    });

    test('parses booking detail, dispute and audit log payloads', () {
      final AdminBookingDetail detail = AdminBookingDetail.fromJson(
        <String, dynamic>{
          'booking': <String, dynamic>{
            'id': 'b1',
            'status': 'DISPUTED',
            'engine_version': 'phase3',
            'customer_name': 'Meena',
            'worker_name': 'Ravi Kumar',
            'work_location': 'Masked locality',
            'work_date': '2026-06-03',
            'exact_details_visible': false,
            'flags': <String, dynamic>{
              'disputed': true,
              'reconciliation_required': false,
              'refund_pending': true,
              'is_own_booking': false,
            },
          },
          'timeline': <dynamic>[
            <String, dynamic>{
              'id': 1,
              'from_status': 'CONFIRMED',
              'to_status': 'DISPUTED',
              'actor_type': 'customer',
              'actor_id': 'u1',
              'reason_code': 'DISPUTE_OPENED',
              'reason': 'Late arrival',
              'created_at': '2026-12-20T10:00:00.000Z',
            },
          ],
          'disputes': <dynamic>[
            <String, dynamic>{
              'id': 'd1',
              'booking_id': 'b1',
              'opened_by': 'u1',
              'category': 'NO_SHOW',
              'details': 'Worker did not arrive',
              'status': 'OPEN',
              'previous_status': 'CONFIRMED',
              'created_at': '2026-12-20T10:00:00.000Z',
              'updated_at': '2026-12-20T10:00:00.000Z',
            },
          ],
          'permissions': <String, dynamic>{
            'is_admin': true,
            'permissions': <String>['booking.support'],
          },
        },
      );
      expect(detail.booking.id, 'b1');
      expect(detail.exactDetailsVisible, isFalse);
      expect(detail.privateDetails, isNull);
      expect(detail.flags.disputed, isTrue);
      expect(detail.flags.refundPending, isTrue);
      expect(detail.timeline.single.reasonCode, 'DISPUTE_OPENED');
      expect(detail.disputes.single.isResolved, isFalse);
      expect(detail.disputes.single.details, 'Worker did not arrive');
      expect(detail.permissions.can(AdminPermissions.bookingSupport), isTrue);
      expect(
        detail.permissions.can(AdminPermissions.paymentReconcile),
        isFalse,
      );

      final AdminAuditLogResult log = AdminAuditLogResult.fromJson(
        <String, dynamic>{
          'items': <dynamic>[
            <String, dynamic>{
              'id': 9,
              'actor_id': 'admin1',
              'actor_name': 'Admin',
              'action': 'refund.approve',
              'target_type': 'refund_obligation',
              'target_id': 'r1',
              'reason': 'Verified with provider',
              'correlation_id': 'corr-1',
              'metadata': <String, dynamic>{
                'booking_id': 'b1',
                'amount_paise': 5000,
              },
              'created_at': '2026-12-20T10:00:00.000Z',
            },
          ],
          'has_more': true,
          'next_before_id': 9,
        },
      );
      expect(log.items.single.id, 9);
      expect(log.items.single.action, 'refund.approve');
      expect(log.items.single.metadata, <String, dynamic>{
        'booking_id': 'b1',
        'amount_paise': 5000,
      });
      expect(log.hasMore, isTrue);
      expect(log.nextBeforeId, 9);

      final AdminDisputeItem resolved = AdminDisputeItem.fromJson(
        <String, dynamic>{
          'id': 'd2',
          'booking_id': 'b1',
          'opened_by': 'u1',
          'category': 'QUALITY',
          'details': 'Unfinished work',
          'status': 'RESOLVED',
          'previous_status': 'CONFIRMED',
          'resolution': 'Partial refund approved',
          'resolved_by': 'admin1',
          'resolved_at': '2026-12-21T10:00:00.000Z',
          'created_at': '2026-12-20T10:00:00.000Z',
          'updated_at': '2026-12-21T10:00:00.000Z',
          'assigned_name': 'Admin Two',
        },
      );
      expect(resolved.isResolved, isTrue);
      expect(resolved.statusLabel, 'Resolved');
      expect(resolved.resolvedAt, DateTime.utc(2026, 12, 21, 10));
    });

    test('legacy BookingRefundModel copyWith keeps approval fields', () {
      final DateTime now = DateTime.utc(2026, 12, 20, 10);
      final BookingRefundModel refund = BookingRefundModel(
        id: 'r1',
        amountPaise: 1000,
        reason: 'Test',
        status: 'REQUESTED',
        provider: 'razorpay',
        requestedBy: 'admin1',
        createdAt: now,
        updatedAt: now,
      );
      final BookingRefundModel approved = refund.copyWith(
        approvedBy: 'admin2',
        approvedAt: now,
        approvalNote: 'Checked',
        updatedAt: now,
      );
      expect(approved.requestedBy, 'admin1');
      expect(approved.approvedBy, 'admin2');
      expect(approved.approvedAt, now);
      expect(approved.approvalNote, 'Checked');
      expect(approved.status, 'REQUESTED');
      expect(refund.approvedBy, isNull);
    });
  });

  group('Phase 5 admin permissions', () {
    test('signed-out and non-admin callers are denied server-side', () async {
      final Phase3Env env = Phase3Env();
      final FakeWorkerHiringRepository repo = env.repo;

      repo.currentUserId = null;
      final AdminContext signedOut = await repo.getAdminContext();
      expect(signedOut.isAdmin, isFalse);
      expect(signedOut.permissions, isEmpty);
      await expectLater(
        repo.adminListBookings(),
        _throwsAppException<PermissionDeniedException>(
          'You must be signed in.',
        ),
      );

      repo.currentUserId = kP3CustomerId;
      repo.isAdmin = false;
      final AdminContext customerContext = await repo.getAdminContext();
      expect(customerContext.isAdmin, isFalse);
      expect(customerContext.hasAnyAdminPermission, isFalse);

      await expectLater(
        repo.adminListBookings(),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to view support bookings.',
        ),
      );
      await expectLater(
        repo.adminGetBookingDetail('b1'),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to view booking support details.',
        ),
      );
      await expectLater(
        repo.adminListPayments(),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to view payments.',
        ),
      );
      await expectLater(
        repo.adminListReconciliationCases(),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to view payment reconciliation.',
        ),
      );
      await expectLater(
        repo.adminResolveReconciliationCase(caseId: 'rc1', note: 'Checked'),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to resolve reconciliation cases.',
        ),
      );
      await expectLater(
        repo.adminListRefunds(),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to view refunds.',
        ),
      );
      await expectLater(
        repo.requestAdminRefund(
          bookingId: 'b1',
          amountPaise: 1000,
          reason: 'Test',
          requestKey: 'req_p5_denied_0001',
        ),
        _throwsAppException<PermissionDeniedException>(
          'Only an administrator can request refunds.',
        ),
      );
      await expectLater(
        repo.adminApproveRefund(refundId: 'r1'),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to approve refunds.',
        ),
      );
      await expectLater(
        repo.adminListDisputes(),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to view disputes.',
        ),
      );
      await expectLater(
        repo.adminAssignDispute(disputeId: 'd1'),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to assign dispute cases.',
        ),
      );
      await expectLater(
        repo.resolveDispute(
          disputeId: 'd1',
          outcome: DisputeResolutionOutcome.cancel,
          resolution: 'Not applicable',
        ),
        _throwsAppException<PermissionDeniedException>(
          'Only an administrator can resolve disputes.',
        ),
      );
      await expectLater(
        repo.adminListPayoutReadiness(),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to view payout readiness.',
        ),
      );
      await expectLater(
        repo.adminListAuditLog(),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to view the audit log.',
        ),
      );
    });

    test('admin with all permissions gets the full context', () async {
      final Phase3Env env = Phase3Env(isAdmin: true);
      _asAdmin(env.repo);
      final AdminContext context = await env.repo.getAdminContext();
      expect(context.isAdmin, isTrue);
      expect(context.permissions, AdminPermissions.all.toSet());
      expect(env.repo.adminContextCalls, 1);
    });

    test('booking.support grants support queues but not money, audit or '
        'category tools', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _bookAndPayAdvance(env);
      _asAdmin(
        env.repo,
        permissions: <String>{AdminPermissions.bookingSupport},
      );

      final AdminBookingListResult list = await env.repo.adminListBookings(
        query: 'Ravi',
      );
      expect(list.items, hasLength(1));
      expect(list.items.single.id, booking.id);
      final AdminBookingDetail detail = await env.repo.adminGetBookingDetail(
        booking.id,
      );
      expect(detail.exactDetailsVisible, isTrue);
      expect(detail.privateDetails?.serviceAddress, kP3Address);
      expect((await env.repo.adminListDisputes()).items, isEmpty);
      await expectLater(
        env.repo.adminListRefunds(status: 'PROCESSED'),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to view refunds.',
        ),
      );

      await expectLater(
        env.repo.adminListPayments(),
        _throwsAppException<PermissionDeniedException>(),
      );
      await expectLater(
        env.repo.adminListPayoutReadiness(),
        _throwsAppException<PermissionDeniedException>(),
      );
      await expectLater(
        env.repo.adminListAuditLog(),
        _throwsAppException<PermissionDeniedException>(),
      );
      await expectLater(
        env.repo.requestAdminRefund(
          bookingId: booking.id,
          amountPaise: 1000,
          reason: 'Test',
          requestKey: 'req_p5_support_refund',
        ),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to request refunds.',
        ),
      );
      await expectLater(
        env.repo.createWorkCategory(
          const WorkCategoryInput(
            slug: 'painter',
            displayName: 'Painter',
            ordering: 10,
            active: true,
          ),
        ),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to manage Work Hire categories.',
        ),
      );
      await expectLater(
        env.repo.setWorkerStatus(
          workerId: 'w1',
          action: WorkerAdminAction.approve,
        ),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to review worker verification.',
        ),
      );
    });

    test(
      'payment.reconcile grants money views with masked booking details',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await _bookAndPayAdvance(env);
        _asAdmin(
          env.repo,
          permissions: <String>{AdminPermissions.paymentReconcile},
        );

        final AdminBookingDetail detail = await env.repo.adminGetBookingDetail(
          booking.id,
        );
        expect(detail.exactDetailsVisible, isFalse);
        expect(detail.privateDetails, isNull);
        expect(detail.booking.serviceAddress, isNull);
        expect(detail.booking.contactNumber, isEmpty);

        final AdminPaymentListResult payments = await env.repo
            .adminListPayments();
        expect(payments.paymentMode, 'test');
        expect(payments.payoutsEnabled, isFalse);
        expect(payments.items.single.status, 'CAPTURED');
        expect(payments.items.single.amountPaise, 10000);

        final AdminPayoutReadiness readiness = await env.repo
            .adminListPayoutReadiness();
        expect(readiness.settings.payoutsEnabled, isFalse);

        // Refund view is available with payment.reconcile, mutation is not.
        expect((await env.repo.adminListRefunds()).items, isEmpty);
        await expectLater(
          env.repo.requestAdminRefund(
            bookingId: booking.id,
            amountPaise: 1000,
            reason: 'Test',
            requestKey: 'req_p5_reconcile_refund',
          ),
          _throwsAppException<PermissionDeniedException>(
            'You do not have permission to request refunds.',
          ),
        );
        await expectLater(
          env.repo.adminListBookings(),
          _throwsAppException<PermissionDeniedException>(
            'You do not have permission to view support bookings.',
          ),
        );
        await expectLater(
          env.repo.adminListDisputes(),
          _throwsAppException<PermissionDeniedException>(
            'You do not have permission to view disputes.',
          ),
        );
        await expectLater(
          env.repo.adminListAuditLog(),
          _throwsAppException<PermissionDeniedException>(
            'You do not have permission to view the audit log.',
          ),
        );
      },
    );

    test(
      'refund.request and refund.approve are separate permissions',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await _bookAndPayAdvance(env);
        _asAdmin(
          env.repo,
          userId: 'admin1',
          permissions: <String>{AdminPermissions.refundRequest},
        );

        final RefundRequestResult requested = await env.repo.requestAdminRefund(
          bookingId: booking.id,
          amountPaise: 3000,
          reason: 'Goodwill adjustment',
          requestKey: 'req_p5_sep_request',
        );
        expect(requested.status, 'REQUESTED');
        expect(requested.approvalRequired, isTrue);
        expect(requested.requestedBy, 'admin1');

        await expectLater(
          env.repo.adminApproveRefund(refundId: requested.refundId),
          _throwsAppException<PermissionDeniedException>(
            'You do not have permission to approve refunds.',
          ),
        );
        await expectLater(
          env.repo.processDueGatewayRefunds(),
          _throwsAppException<PermissionDeniedException>(
            'You do not have permission to approve refunds.',
          ),
        );
        await expectLater(
          env.repo.adminListPayments(),
          _throwsAppException<PermissionDeniedException>(
            'You do not have permission to view payments.',
          ),
        );

        _asAdmin(
          env.repo,
          userId: 'admin2',
          permissions: <String>{AdminPermissions.refundApprove},
        );
        await expectLater(
          env.repo.requestAdminRefund(
            bookingId: booking.id,
            amountPaise: 1000,
            reason: 'Second attempt',
            requestKey: 'req_p5_sep_request_2',
          ),
          _throwsAppException<PermissionDeniedException>(
            'You do not have permission to request refunds.',
          ),
        );
        final AdminRefundListResult queue = await env.repo.adminListRefunds();
        expect(queue.items.single.id, requested.refundId);
        expect(queue.items.single.needsApproval, isTrue);
        expect(queue.items.single.canApprove, isTrue);
        final AdminRefundApprovalResult approved = await env.repo
            .adminApproveRefund(
              refundId: requested.refundId,
              note: 'Checked with provider',
            );
        expect(approved.approvedBy, 'admin2');
        expect(approved.requestedBy, 'admin1');
      },
    );

    test(
      'audit.read only exposes the audit log, and empty grants deny all',
      () async {
        final Phase3Env env = Phase3Env();
        _asAdmin(env.repo, permissions: <String>{AdminPermissions.auditRead});
        final AdminAuditLogResult log = await env.repo.adminListAuditLog();
        expect(log.items, isEmpty);
        await expectLater(
          env.repo.adminListBookings(),
          _throwsAppException<PermissionDeniedException>(),
        );
        await expectLater(
          env.repo.adminListPayments(),
          _throwsAppException<PermissionDeniedException>(),
        );

        _asAdmin(env.repo, permissions: <String>{});
        final AdminContext context = await env.repo.getAdminContext();
        expect(context.isAdmin, isTrue);
        expect(context.hasAnyAdminPermission, isFalse);
        await expectLater(
          env.repo.adminListAuditLog(),
          _throwsAppException<PermissionDeniedException>(),
        );
        await expectLater(
          env.repo.adminListBookings(),
          _throwsAppException<PermissionDeniedException>(),
        );
        await expectLater(
          env.repo.adminListPayments(),
          _throwsAppException<PermissionDeniedException>(),
        );
      },
    );

    test(
      'legacy non-admin fake behavior stays compatible for old screens',
      () async {
        final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
          currentUserId: 'legacy-admin',
          isAdmin: false,
          pending: <WorkerProfileModel>[
            fakeWorker(id: 'w1', userId: 'worker_u1', fullName: 'Ravi Kumar'),
          ],
        );
        final WorkCategoryModel created = await repo.createWorkCategory(
          const WorkCategoryInput(
            slug: 'painter',
            displayName: 'Painter',
            ordering: 10,
            active: true,
          ),
        );
        expect(created.slug, 'painter');
        expect(repo.auditEntries, isEmpty);
        final WorkerProfileModel approved = await repo.setWorkerStatus(
          workerId: 'w1',
          action: WorkerAdminAction.approve,
        );
        expect(approved.status, WorkerVerificationStatus.approved);
        expect(repo.auditEntries, isEmpty);
      },
    );
  });

  group('Phase 5 booking support privacy', () {
    test(
      'support sees exact details while non-support gets sanitized data',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await _disputedBooking(env);

        _asAdmin(
          env.repo,
          permissions: <String>{AdminPermissions.bookingSupport},
        );
        final AdminBookingDetail support = await env.repo.adminGetBookingDetail(
          booking.id,
        );
        expect(support.exactDetailsVisible, isTrue);
        expect(support.booking.serviceAddress, kP3Address);
        expect(support.booking.contactNumber, kP3Contact);
        expect(support.booking.locality, kP3Locality);
        expect(support.booking.taskNotes, kP3Notes);
        expect(support.privateDetails, isNotNull);
        expect(support.privateDetails!.serviceAddress, kP3Address);
        expect(support.privateDetails!.contactNumber, kP3Contact);
        expect(support.privateDetails!.taskNotes, kP3Notes);
        expect(support.privateDetails!.locality, kP3Locality);
        expect(support.flags.disputed, isTrue);
        expect(
          support.disputes.single.details,
          'Worker did not arrive on time',
        );
        expect(
          support.permissions.can(AdminPermissions.bookingSupport),
          isTrue,
        );

        _asAdmin(
          env.repo,
          userId: 'refund-admin',
          permissions: <String>{AdminPermissions.refundRequest},
        );
        final AdminBookingDetail restricted = await env.repo
            .adminGetBookingDetail(booking.id);
        expect(restricted.exactDetailsVisible, isFalse);
        expect(restricted.privateDetails, isNull);
        expect(restricted.booking.serviceAddress, isNull);
        expect(restricted.booking.contactNumber, isEmpty);
        expect(restricted.booking.locality, isEmpty);
        expect(restricted.booking.workLocation, isEmpty);
        expect(restricted.booking.taskNotes, isNull);
        expect(restricted.booking.additionalInstructions, isNull);
        expect(restricted.booking.serviceScope, isEmpty);
        expect(restricted.booking.cancellationTerms, isEmpty);
        expect(restricted.booking.privateDetailsVisible, isFalse);
        expect(restricted.booking.workDescription, isEmpty);
        expect(restricted.disputes.single.details, isEmpty);
        expect(restricted.disputes.single.resolution, isNull);
        expect(restricted.disputes.single.category, 'NO_SHOW');
        expect(
          restricted.timeline.every(
            (BookingTimelineEntry entry) => entry.reason == null,
          ),
          isTrue,
        );

        // The original stored booking is not mutated by the sanitized view.
        _asAdmin(
          env.repo,
          permissions: <String>{AdminPermissions.bookingSupport},
        );
        final AdminBookingDetail again = await env.repo.adminGetBookingDetail(
          booking.id,
        );
        expect(again.booking.serviceAddress, kP3Address);
        expect(again.booking.contactNumber, kP3Contact);
      },
    );

    test('detail views are audited with redacted metadata only', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _disputedBooking(env);
      _asAdmin(
        env.repo,
        permissions: <String>{AdminPermissions.bookingSupport},
      );
      await env.repo.adminGetBookingDetail(booking.id);
      _asAdmin(
        env.repo,
        userId: 'refund-admin',
        permissions: <String>{AdminPermissions.refundRequest},
      );
      await env.repo.adminGetBookingDetail(booking.id);

      final List<AdminAuditLogEntry> entries = env.repo.auditEntries;
      expect(entries, hasLength(2));
      expect(entries.first.action, 'booking.detail.view');
      expect(entries.first.targetType, 'booking');
      expect(entries.first.targetId, booking.id);
      expect(entries.first.metadata, <String, dynamic>{
        'private_details_included': true,
        'support_scope': true,
      });
      expect(entries.last.action, 'booking.detail.view');
      expect(entries.last.metadata, <String, dynamic>{
        'private_details_included': false,
        'support_scope': false,
      });

      final String auditDump = jsonEncode(
        entries.map((AdminAuditLogEntry e) => e.metadata).toList(),
      );
      expect(auditDump, isNot(contains(kP3Address)));
      expect(auditDump, isNot(contains(kP3Contact)));
      expect(auditDump, isNot(contains(kP3Notes)));
      expect(auditDump, isNot(contains(kP3Locality)));
    });
  });

  group('Phase 5 two-person refund approval', () {
    test('requester cannot approve own provider refund or bypass approval', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _bookAndPayAdvance(env);
      _asAdmin(env.repo, userId: 'admin1');

      final RefundRequestResult requested = await env.repo.requestAdminRefund(
        bookingId: booking.id,
        amountPaise: 4000,
        reason: 'Service not delivered cleanly',
        requestKey: 'req_p5_refund_0001',
      );
      expect(requested.status, 'REQUESTED');
      expect(requested.amountPaise, 4000);
      expect(requested.provider, 'razorpay');
      expect(requested.requestedBy, 'admin1');
      expect(requested.approvalRequired, isTrue);
      final BookingRefundModel stored = env.repo.refundsFor(booking.id).single;
      expect(stored.status, 'REQUESTED');
      expect(stored.requestedBy, 'admin1');
      expect(stored.approvedBy, isNull);

      // The requester sees the pending approval but cannot approve it.
      final AdminRefundListResult ownQueue = await env.repo.adminListRefunds();
      expect(ownQueue.items.single.needsApproval, isTrue);
      expect(ownQueue.items.single.canApprove, isFalse);
      await expectLater(
        env.repo.adminApproveRefund(
          refundId: requested.refundId,
          note: 'Self approval attempt',
        ),
        _throwsAppException<PermissionDeniedException>(
          'A different administrator must approve this refund.',
        ),
      );

      // Processing before approval leaves the refund REQUESTED.
      final GatewayBatchSummary blocked = await env.repo
          .processDueGatewayRefunds();
      expect(blocked.okCount, 0);
      expect(env.repo.refundsFor(booking.id).single.status, 'REQUESTED');

      // A different approver sees canApprove and approves the refund.
      _asAdmin(env.repo, userId: 'admin2');
      final AdminRefundListResult approvalQueue = await env.repo
          .adminListRefunds();
      expect(approvalQueue.items.single.canApprove, isTrue);
      final AdminRefundApprovalResult approved = await env.repo
          .adminApproveRefund(
            refundId: requested.refundId,
            note: 'Verified with provider',
          );
      expect(approved.status, 'REQUESTED');
      expect(approved.requestedBy, 'admin1');
      expect(approved.approvedBy, 'admin2');
      expect(approved.approvedAt, isNotNull);
      expect(approved.approvalNote, 'Verified with provider');
      final BookingRefundModel approvedModel = env.repo
          .refundsFor(booking.id)
          .single;
      expect(approvedModel.approvedBy, 'admin2');
      expect(approvedModel.status, 'REQUESTED');

      // Repeating the approval as the same approver is idempotent.
      final AdminRefundApprovalResult repeated = await env.repo
          .adminApproveRefund(refundId: requested.refundId);
      expect(repeated.approvedBy, 'admin2');

      // A third admin cannot re-approve an already approved refund.
      _asAdmin(env.repo, userId: 'admin3');
      await expectLater(
        env.repo.adminApproveRefund(refundId: requested.refundId),
        _throwsAppException<ConflictException>(
          'This refund has already been approved by another administrator.',
        ),
      );

      // A different approver can process the approved refund once.
      final GatewayBatchSummary processed = await env.repo
          .processDueGatewayRefunds();
      expect(processed.okCount, 1);
      final BookingRefundModel processedModel = env.repo
          .refundsFor(booking.id)
          .single;
      expect(processedModel.status, 'PROCESSED');
      expect(processedModel.processedAt, isNotNull);
      expect(processedModel.operationKey, isNull);
      expect(processedModel.attemptCount, 0);

      // Re-running the sweep does nothing once processed.
      final GatewayBatchSummary second = await env.repo
          .processDueGatewayRefunds();
      expect(second.okCount, 0);

      // The same request key replays idempotently without a second obligation.
      _asAdmin(env.repo, userId: 'admin1');
      final RefundRequestResult replay = await env.repo.requestAdminRefund(
        bookingId: booking.id,
        amountPaise: 4000,
        reason: 'Service not delivered cleanly',
        requestKey: 'req_p5_refund_0001',
      );
      expect(replay.refundId, requested.refundId);
      expect(env.repo.refundsFor(booking.id), hasLength(1));
    });

    test(
      'refund request validates amounts, reason, booking and keys',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await _bookAndPayAdvance(env);
        _asAdmin(
          env.repo,
          permissions: <String>{AdminPermissions.refundRequest},
        );

        await expectLater(
          env.repo.requestAdminRefund(
            bookingId: booking.id,
            amountPaise: 10001,
            reason: 'Too much',
            requestKey: 'req_p5_over_0001',
          ),
          _throwsAppException<ConflictException>(
            'Refund amount exceeds the captured amount.',
          ),
        );
        await expectLater(
          env.repo.requestAdminRefund(
            bookingId: booking.id,
            amountPaise: 0,
            reason: 'Zero',
            requestKey: 'req_p5_zero_0001',
          ),
          _throwsAppException<ConflictException>(
            'Refund amount exceeds the captured amount.',
          ),
        );
        await expectLater(
          env.repo.requestAdminRefund(
            bookingId: booking.id,
            amountPaise: 1000,
            reason: 'no',
            requestKey: 'req_p5_short_0001',
          ),
          _throwsAppException<ValidationFailureException>(
            'Enter a reason for this refund.',
          ),
        );
        await expectLater(
          env.repo.requestAdminRefund(
            bookingId: 'missing-booking',
            amountPaise: 1000,
            reason: 'Valid reason',
            requestKey: 'req_p5_missing_0001',
          ),
          _throwsAppException<NotFoundException>('Booking not found.'),
        );
        await expectLater(
          env.repo.requestAdminRefund(
            bookingId: booking.id,
            amountPaise: 1000,
            reason: 'Valid reason',
            requestKey: 'short',
          ),
          _throwsAppException<ValidationFailureException>(
            'A valid request key is required.',
          ),
        );

        _asAdmin(
          env.repo,
          permissions: <String>{AdminPermissions.refundApprove},
        );
        await expectLater(
          env.repo.adminApproveRefund(refundId: 'missing-refund'),
          _throwsAppException<NotFoundException>('Refund not found.'),
        );
      },
    );

    test(
      'audit records refund request and approval without sensitive data',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await _bookAndPayAdvance(env);
        _asAdmin(env.repo, userId: 'admin1');
        final RefundRequestResult requested = await env.repo.requestAdminRefund(
          bookingId: booking.id,
          amountPaise: 2500,
          reason: 'Customer reported late start',
          requestKey: 'req_p5_audit_refund',
        );
        _asAdmin(env.repo, userId: 'admin2');
        await env.repo.adminApproveRefund(
          refundId: requested.refundId,
          note: 'Provider statement checked',
        );

        final List<AdminAuditLogEntry> entries = env.repo.auditEntries;
        expect(entries, hasLength(2));
        final AdminAuditLogEntry requestEntry = entries.first;
        expect(requestEntry.action, 'refund.request');
        expect(requestEntry.actorId, 'admin1');
        expect(requestEntry.targetType, 'refund_obligation');
        expect(requestEntry.targetId, requested.refundId);
        expect(requestEntry.reason, 'Customer reported late start');
        expect(requestEntry.metadata.keys.toSet(), <String>{
          'booking_id',
          'amount_paise',
          'provider',
          'requested_by',
          'approval_required',
        });
        expect(requestEntry.metadata['amount_paise'], 2500);
        expect(requestEntry.metadata['requested_by'], 'admin1');
        expect(requestEntry.metadata['approval_required'], true);

        final AdminAuditLogEntry approveEntry = entries.last;
        expect(approveEntry.action, 'refund.approve');
        expect(approveEntry.actorId, 'admin2');
        expect(approveEntry.targetId, requested.refundId);
        expect(approveEntry.reason, 'Provider statement checked');
        expect(approveEntry.metadata.keys.toSet(), <String>{
          'booking_id',
          'amount_paise',
          'requested_by',
          'provider',
        });

        final String dump = jsonEncode(
          entries.map((AdminAuditLogEntry e) => e.metadata).toList(),
        );
        expect(dump, isNot(contains(kP3Address)));
        expect(dump, isNot(contains(kP3Contact)));
        expect(dump, isNot(contains(kP3Notes)));
      },
    );
  });

  group('Phase 5 reconciliation cases', () {
    test(
      'lists by status and resolves open cases with an audit trail',
      () async {
        final Phase3Env env = Phase3Env();
        final DateTime base = DateTime.utc(2026, 12, 20, 10);
        env.repo.reconciliationCases.addAll(<AdminReconciliationCase>[
          _case(id: 'rc_open', status: 'OPEN', createdAt: base),
          _case(
            id: 'rc_resolved',
            status: 'RESOLVED',
            createdAt: base.subtract(const Duration(hours: 1)),
          ),
        ]);
        _asAdmin(
          env.repo,
          permissions: <String>{AdminPermissions.paymentReconcile},
        );

        final AdminReconciliationCaseListResult open = await env.repo
            .adminListReconciliationCases();
        expect(open.items.map((AdminReconciliationCase c) => c.id), <String>[
          'rc_open',
        ]);
        final AdminReconciliationCaseListResult all = await env.repo
            .adminListReconciliationCases(status: 'ALL');
        expect(all.items.map((AdminReconciliationCase c) => c.id), <String>[
          'rc_open',
          'rc_resolved',
        ]);
        final AdminReconciliationCaseListResult resolved = await env.repo
            .adminListReconciliationCases(status: 'RESOLVED');
        expect(resolved.items.single.id, 'rc_resolved');

        await expectLater(
          env.repo.adminResolveReconciliationCase(
            caseId: 'rc_open',
            note: 'no',
          ),
          _throwsAppException<ValidationFailureException>(
            'Enter a note explaining how this case was checked (at least 3 characters).',
          ),
        );
        await expectLater(
          env.repo.adminResolveReconciliationCase(
            caseId: 'missing',
            note: 'Checked with provider',
          ),
          _throwsAppException<NotFoundException>(
            'Reconciliation case not found.',
          ),
        );

        final AdminReconciliationCase updated = await env.repo
            .adminResolveReconciliationCase(
              caseId: 'rc_open',
              note: 'Provider confirmed capture',
            );
        expect(updated.status, 'RESOLVED');
        expect(updated.resolutionNote, 'Provider confirmed capture');
        expect(updated.resolvedBy, 'admin1');
        expect(updated.resolvedAt, isNotNull);
        expect(updated.isOpen, isFalse);

        final AdminAuditLogEntry audit = env.repo.auditEntries.single;
        expect(audit.action, 'payment.reconciliation.resolve');
        expect(audit.targetType, 'reconciliation_case');
        expect(audit.targetId, 'rc_open');
        expect(audit.reason, 'Provider confirmed capture');
        expect(audit.metadata, <String, dynamic>{
          'booking_id': 'b1',
          'kind': 'CAPTURE_MISMATCH',
          'provider': 'razorpay',
        });

        // Re-resolving a closed case returns it unchanged without new audit.
        final AdminReconciliationCase again = await env.repo
            .adminResolveReconciliationCase(
              caseId: 'rc_open',
              note: 'Duplicate resolution',
            );
        expect(again.status, 'RESOLVED');
        expect(again.resolutionNote, 'Provider confirmed capture');
        expect(env.repo.auditEntries, hasLength(1));

        final AdminReconciliationCaseListResult openAfter = await env.repo
            .adminListReconciliationCases();
        expect(openAfter.items, isEmpty);
      },
    );
  });

  group('Phase 5 disputes', () {
    test('assigns, filters, resolves and guards disputes', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _disputedBooking(env);
      _asAdmin(
        env.repo,
        permissions: <String>{AdminPermissions.bookingSupport},
      );

      final AdminDisputeListResult open = await env.repo.adminListDisputes(
        status: 'OPEN',
      );
      expect(open.items, hasLength(1));
      final AdminDisputeItem dispute = open.items.single;
      expect(dispute.bookingId, booking.id);
      expect(dispute.category, 'NO_SHOW');
      expect(dispute.status, 'OPEN');
      expect(dispute.assignedTo, isNull);
      expect(
        (await env.repo.adminListDisputes(status: 'RESOLVED')).items,
        isEmpty,
      );

      // Assignee must be allowed to have booking.support permission.
      env.repo.usersWithoutSupportPermission.add('admin2');
      await expectLater(
        env.repo.adminAssignDispute(
          disputeId: dispute.id,
          assigneeId: 'admin2',
        ),
        _throwsAppException<ValidationFailureException>(
          'Choose an administrator with booking support permission.',
        ),
      );
      await expectLater(
        env.repo.adminAssignDispute(disputeId: 'missing', assigneeId: 'admin2'),
        _throwsAppException<NotFoundException>('Dispute not found.'),
      );

      final AdminDisputeItem assigned = await env.repo.adminAssignDispute(
        disputeId: dispute.id,
        assigneeId: 'admin3',
      );
      expect(assigned.status, 'UNDER_REVIEW');
      expect(assigned.assignedTo, 'admin3');
      expect(assigned.assignedName, 'Admin admin3');
      expect(
        (await env.repo.adminListDisputes(status: 'UNDER_REVIEW'))
            .items
            .single
            .id,
        dispute.id,
      );
      expect((await env.repo.adminListDisputes(status: 'OPEN')).items, isEmpty);

      // Clearing the assignee keeps the dispute under review.
      final AdminDisputeItem unassigned = await env.repo.adminAssignDispute(
        disputeId: dispute.id,
        assigneeId: '   ',
      );
      expect(unassigned.assignedTo, isNull);
      expect(unassigned.status, 'UNDER_REVIEW');

      // A note shorter than 5 characters is rejected by resolve.
      await expectLater(
        env.repo.resolveDispute(
          disputeId: dispute.id,
          outcome: DisputeResolutionOutcome.cancel,
          resolution: '1234',
        ),
        _throwsAppException<ValidationFailureException>(
          'Enter a resolution note (at least 5 characters).',
        ),
      );
      await expectLater(
        env.repo.resolveDispute(
          disputeId: 'missing',
          outcome: DisputeResolutionOutcome.cancel,
          resolution: 'Valid note',
        ),
        _throwsAppException<NotFoundException>('Dispute not found.'),
      );

      final WorkBookingModel resolvedBooking = await env.repo.resolveDispute(
        disputeId: dispute.id,
        outcome: DisputeResolutionOutcome.cancel,
        resolution: 'Full refund approved for no-show',
      );
      expect(resolvedBooking.status, WorkerBookingStatus.cancelled);
      expect(resolvedBooking.isPhase3, isTrue);

      final AdminDisputeItem resolved = (await env.repo.adminListDisputes(
        status: 'RESOLVED',
      )).items.single;
      expect(resolved.status, 'RESOLVED');
      expect(resolved.resolution, 'Full refund approved for no-show');
      expect(resolved.resolvedBy, 'admin1');
      expect(resolved.resolvedAt, isNotNull);

      final AdminAuditLogEntry audit = env.repo.auditEntries.last;
      expect(audit.action, 'dispute.resolve');
      expect(audit.targetId, dispute.id);
      expect(audit.metadata, <String, dynamic>{
        'booking_id': booking.id,
        'outcome': 'CANCEL',
      });

      await expectLater(
        env.repo.resolveDispute(
          disputeId: dispute.id,
          outcome: DisputeResolutionOutcome.cancel,
          resolution: 'Second resolution',
        ),
        _throwsAppException<ConflictException>(
          'This dispute has already been resolved.',
        ),
      );
      await expectLater(
        env.repo.adminAssignDispute(
          disputeId: dispute.id,
          assigneeId: 'admin3',
        ),
        _throwsAppException<ConflictException>(
          'Resolved disputes cannot be reassigned.',
        ),
      );
    });
  });

  group('Phase 5 payout readiness', () {
    test(
      'shows test-mode estimate only with payouts disabled and no documents',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await _completeBooking(env);
        _asAdmin(
          env.repo,
          permissions: <String>{AdminPermissions.paymentReconcile},
        );

        final AdminPayoutReadiness readiness = await env.repo
            .adminListPayoutReadiness();
        expect(readiness.settings.provider, 'razorpay');
        expect(readiness.settings.paymentMode, 'test');
        expect(readiness.settings.livePaymentsEnabled, isFalse);
        expect(readiness.settings.payoutsEnabled, isFalse);
        expect(readiness.privacyNotice.identityDocumentsCollected, isFalse);
        expect(readiness.privacyNotice.bankDocumentsCollected, isFalse);
        expect(
          readiness.privacyNotice.onboardingStatus,
          'DEFERRED_NO_DOCUMENT_COLLECTION',
        );
        expect(readiness.hasMore, isFalse);
        expect(readiness.items, hasLength(1));

        final AdminPayoutReadinessItem item = readiness.items.single;
        expect(item.bookingId, booking.id);
        expect(item.bookingStatus, 'COMPLETED');
        expect(item.customerName, 'Test Customer');
        expect(item.workerName, 'Ravi Kumar');
        expect(item.completedAt, isNotNull);
        expect(item.capturedPaise, 50000);
        expect(item.refundedPaise, 0);
        expect(item.commissionPaise, 5000);
        expect(item.estimatedWorkerSharePaise, 45000);
        expect(item.onboardingRef, isNull);
        expect(item.onboardingStatus, 'DEFERRED_NO_DOCUMENT_COLLECTION');
        expect(item.transferStatus, 'NOT_ELIGIBLE');
        expect(item.note, 'estimate_only');
      },
    );
  });

  group('Phase 5 audit log', () {
    test('is newest-first, cursor paginated and permission-gated', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _bookAndPayAdvance(env);
      _asAdmin(
        env.repo,
        permissions: <String>{
          AdminPermissions.bookingSupport,
          AdminPermissions.auditRead,
        },
      );
      for (int i = 0; i < 5; i++) {
        await env.repo.adminGetBookingDetail(booking.id);
      }

      final AdminAuditLogResult first = await env.repo.adminListAuditLog(
        limit: 2,
      );
      expect(first.items.map((AdminAuditLogEntry e) => e.id), <int>[5, 4]);
      expect(first.hasMore, isTrue);
      expect(first.nextBeforeId, 4);

      final AdminAuditLogResult second = await env.repo.adminListAuditLog(
        limit: 2,
        beforeId: first.nextBeforeId,
      );
      expect(second.items.map((AdminAuditLogEntry e) => e.id), <int>[3, 2]);
      expect(second.hasMore, isTrue);
      expect(second.nextBeforeId, 2);

      final AdminAuditLogResult last = await env.repo.adminListAuditLog(
        limit: 2,
        beforeId: second.nextBeforeId,
      );
      expect(last.items.map((AdminAuditLogEntry e) => e.id), <int>[1]);
      expect(last.hasMore, isFalse);
      expect(last.nextBeforeId, isNull);

      for (final AdminAuditLogEntry entry in <AdminAuditLogEntry>[
        ...first.items,
        ...second.items,
        ...last.items,
      ]) {
        expect(entry.action, 'booking.detail.view');
        expect(entry.actorId, 'admin1');
        expect(entry.actorName, 'Admin');
        expect(entry.targetType, 'booking');
        expect(entry.targetId, booking.id);
        expect(entry.correlationId, isNotEmpty);
        expect(entry.metadata.keys.toSet(), <String>{
          'private_details_included',
          'support_scope',
        });
      }

      _asAdmin(
        env.repo,
        permissions: <String>{AdminPermissions.paymentReconcile},
      );
      await expectLater(
        env.repo.adminListAuditLog(),
        _throwsAppException<PermissionDeniedException>(
          'You do not have permission to view the audit log.',
        ),
      );
    });

    test('admin mutations append audit entries in order', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _disputedBooking(env);
      _asAdmin(
        env.repo,
        permissions: <String>{
          AdminPermissions.bookingSupport,
          AdminPermissions.auditRead,
        },
      );
      await env.repo.adminGetBookingDetail(booking.id);
      final AdminDisputeItem dispute =
          (await env.repo.adminListDisputes()).items.single;
      await env.repo.adminAssignDispute(
        disputeId: dispute.id,
        assigneeId: 'admin3',
      );
      await env.repo.resolveDispute(
        disputeId: dispute.id,
        outcome: DisputeResolutionOutcome.cancel,
        resolution: 'Support decision recorded',
      );

      final AdminAuditLogResult log = await env.repo.adminListAuditLog();
      expect(log.items.map((AdminAuditLogEntry e) => e.action), <String>[
        'dispute.resolve',
        'dispute.assign',
        'booking.detail.view',
      ]);
      expect(log.items[1].metadata, <String, dynamic>{
        'booking_id': booking.id,
        'previous_assignee': null,
        'assigned_to': 'admin3',
      });
      expect(log.hasMore, isFalse);
    });
  });

  group('Phase 5 admin action controller', () {
    test('runs refund request, reconciliation and dispute actions with invalidation', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _disputedBooking(env);
      final DateTime base = DateTime.utc(2026, 12, 20, 10);
      env.repo.reconciliationCases.add(
        _case(
          id: 'rc1',
          status: 'OPEN',
          createdAt: base,
          bookingId: booking.id,
        ),
      );
      _asAdmin(env.repo, userId: 'admin1');
      final ProviderContainer container = _container(env);
      final WorkHireAdminActionController controller = container.read(
        workHireAdminActionControllerProvider.notifier,
      );

      final RefundRequestResult? refund = await controller.requestRefund(
        bookingId: booking.id,
        amountPaise: 2000,
        reason: 'Controller refund request',
        requestKey: 'req_ctrl_refund_0001',
      );
      expect(refund, isNotNull);
      expect(refund!.status, 'REQUESTED');
      expect(refund.approvalRequired, isTrue);
      expect(
        container.read(workHireAdminActionControllerProvider).value,
        same(refund),
      );

      // Same requester cannot approve: controller surfaces a denied state.
      final AdminRefundApprovalResult? denied = await controller.approveRefund(
        refundId: refund.refundId,
      );
      expect(denied, isNull);
      expect(
        container.read(workHireAdminActionControllerProvider).error,
        isA<PermissionDeniedException>(),
      );

      _asAdmin(env.repo, userId: 'admin2');
      final AdminRefundApprovalResult? approved = await controller
          .approveRefund(refundId: refund.refundId, note: 'Second admin');
      expect(approved, isNotNull);
      expect(approved!.approvedBy, 'admin2');

      _asAdmin(env.repo, userId: 'admin1');
      final AdminReconciliationCase? resolvedCase = await controller
          .resolveReconciliationCase(
            caseId: 'rc1',
            note: 'Checked provider dashboard',
          );
      expect(resolvedCase, isNotNull);
      expect(resolvedCase!.status, 'RESOLVED');
      expect(
        container.read(workHireAdminActionControllerProvider).value,
        same(resolvedCase),
      );

      final AdminDisputeItem dispute =
          (await env.repo.adminListDisputes()).items.single;
      final AdminDisputeItem? assigned = await controller.assignDispute(
        disputeId: dispute.id,
        assigneeId: 'admin3',
      );
      expect(assigned, isNotNull);
      expect(assigned!.assignedTo, 'admin3');
      expect(assigned.status, 'UNDER_REVIEW');

      final WorkBookingModel? resolvedBooking = await controller.resolveDispute(
        disputeId: dispute.id,
        outcome: DisputeResolutionOutcome.cancel,
        resolution: 'Controller resolved dispute',
      );
      expect(resolvedBooking, isNotNull);
      expect(resolvedBooking!.status, WorkerBookingStatus.cancelled);

      final AdminDisputeItem? missing = await controller.assignDispute(
        disputeId: 'missing-dispute',
      );
      expect(missing, isNull);
      expect(
        container.read(workHireAdminActionControllerProvider).error,
        isA<NotFoundException>(),
      );
    });

    test('blocks duplicate taps while a request is in flight', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await _bookAndPayAdvance(env);
      env.repo.delay = const Duration(milliseconds: 30);
      _asAdmin(env.repo);
      final ProviderContainer container = _container(env);
      final WorkHireAdminActionController controller = container.read(
        workHireAdminActionControllerProvider.notifier,
      );

      final Future<RefundRequestResult?> first = controller.requestRefund(
        bookingId: booking.id,
        amountPaise: 1000,
        reason: 'First request',
        requestKey: 'req_ctrl_refund_0001',
      );
      final RefundRequestResult? duplicate = await controller.requestRefund(
        bookingId: booking.id,
        amountPaise: 1000,
        reason: 'Duplicate request',
        requestKey: 'req_ctrl_refund_0002',
      );
      expect(duplicate, isNull);
      final RefundRequestResult? result = await first;
      expect(result, isNotNull);
      expect(env.repo.requestAdminRefundCalls, 1);
    });
  });
}

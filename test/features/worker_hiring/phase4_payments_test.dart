import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lee_shop/app/router/app_routes.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/core/errors/error_mapper.dart';
import 'package:lee_shop/core/widgets/price_text.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_admin_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_payment_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/payment_gateway.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_booking_status.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/advance_checkout_screen.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/booking_detail_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'phase3_test_support.dart';

class _FakeSdk implements RazorpayCheckoutSdk {
  void Function(Object? payload)? success;
  void Function(Object? payload)? error;
  void Function(Object? payload)? wallet;
  int successRegistrations = 0;
  int clearCalls = 0;
  int openCalls = 0;
  Map<String, dynamic>? lastOptions;

  @override
  void open(Map<String, dynamic> options) {
    openCalls++;
    lastOptions = Map<String, dynamic>.from(options);
  }

  @override
  void onSuccess(void Function(Object? payload) handler) {
    successRegistrations++;
    success = handler;
  }

  @override
  void onError(void Function(Object? payload) handler) {
    error = handler;
  }

  @override
  void onExternalWallet(void Function(Object? payload) handler) {
    wallet = handler;
  }

  @override
  void clear() {
    clearCalls++;
  }
}

PaymentOrderModel _razorpayOrder({
  String status = 'ORDER_READY',
  String keyId = 'rzp_test_public_key',
  bool testMode = true,
  String provider = 'razorpay',
  String gatewayOrderId = 'order_test_1',
  String currency = 'INR',
  int amountPaise = 20000,
}) {
  return PaymentOrderModel(
    attemptId: 'att-1',
    bookingId: 'b1',
    purpose: PaymentPurpose.advance,
    gatewayOrderId: gatewayOrderId,
    gatewayKeyId: keyId,
    amountPaise: amountPaise,
    currency: currency,
    status: status,
    provider: provider,
    testMode: testMode,
    bookingStatus: 'PENDING_ADVANCE',
  );
}

Future<({ProviderContainer container, FakeCheckoutGateway gateway})>
_pumpFakeCheckout(
  WidgetTester tester,
  Phase3Env env, {
  required String bookingId,
}) async {
  tester.view.physicalSize = const Size(1400, 6000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final FakeCheckoutGateway gateway = FakeCheckoutGateway();
  final ProviderContainer container = ProviderContainer(
    overrides: [workerHiringRepositoryProvider.overrideWithValue(env.repo)],
  );
  addTearDown(container.dispose);
  final GoRouter router = GoRouter(
    initialLocation: AppRoutes.workHireBookingDetailPath(bookingId),
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.workHireBookingDetail,
        builder: (_, GoRouterState state) =>
            BookingDetailScreen(bookingId: state.pathParameters['id'] ?? ''),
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
  return (container: container, gateway: gateway);
}

Future<
  ({ProviderContainer container, RazorpayCheckoutGateway gateway, _FakeSdk sdk})
>
_pumpRazorpayCheckout(
  WidgetTester tester,
  Phase3Env env, {
  required String bookingId,
}) async {
  tester.view.physicalSize = const Size(1400, 6000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final _FakeSdk sdk = _FakeSdk();
  final RazorpayCheckoutGateway gateway = RazorpayCheckoutGateway(sdk: sdk);
  addTearDown(gateway.dispose);
  final ProviderContainer container = ProviderContainer(
    overrides: [
      workerHiringRepositoryProvider.overrideWithValue(env.repo),
      workPaymentGatewayProvider.overrideWithValue(gateway),
    ],
  );
  addTearDown(container.dispose);
  final GoRouter router = GoRouter(
    initialLocation: AppRoutes.workHireAdvanceCheckoutPath(bookingId),
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.workHireAdvanceCheckout,
        builder: (_, GoRouterState state) => AdvanceCheckoutScreen(
          bookingId: state.pathParameters['id'] ?? '',
          purpose: PaymentPurpose.advance,
        ),
      ),
      GoRoute(
        path: AppRoutes.workHireBookingDetail,
        builder: (_, GoRouterState state) =>
            BookingDetailScreen(bookingId: state.pathParameters['id'] ?? ''),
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
  return (container: container, gateway: gateway, sdk: sdk);
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final Finder finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('Phase 4 payment models', () {
    test(
      'order and confirmation statuses never treat callbacks as capture',
      () {
        final PaymentOrderModel ready = _razorpayOrder();
        expect(ready.isRazorpay, isTrue);
        expect(ready.canLaunchRazorpayCheckout, isTrue);
        expect(
          _razorpayOrder(status: 'CAPTURED').canLaunchRazorpayCheckout,
          isFalse,
        );
        expect(
          _razorpayOrder(status: 'RECONCILIATION_REQUIRED')
              .canLaunchRazorpayCheckout,
          isFalse,
        );
        expect(
          _razorpayOrder(keyId: 'rzp_live_key').canLaunchRazorpayCheckout,
          isFalse,
        );
        expect(
          _razorpayOrder(testMode: false).canLaunchRazorpayCheckout,
          isFalse,
        );
        expect(
          _razorpayOrder(provider: 'fake').canLaunchRazorpayCheckout,
          isFalse,
        );
        expect(
          _razorpayOrder(currency: 'USD').canLaunchRazorpayCheckout,
          isFalse,
        );
        expect(
          _razorpayOrder(amountPaise: 0).canLaunchRazorpayCheckout,
          isFalse,
        );

        final PaymentConfirmationResult recon = PaymentConfirmationResult(
          booking: WorkBookingModel.fromJson(<String, dynamic>{
            'id': 'b1',
            'customer_id': 'u1',
            'customer_name': 'Customer',
            'worker_profile_id': 'w1',
            'worker_user_id': 'wu1',
            'worker_name': 'Worker',
            'status': 'PENDING_ADVANCE',
            'total_amount_paise': 50000,
            'advance_amount_paise': 20000,
            'balance_amount_paise': 30000,
            'created_at': '2026-06-01T08:00:00Z',
            'updated_at': '2026-06-01T08:00:00Z',
          }),
          attemptId: 'a1',
          attemptStatus: 'RECONCILIATION_REQUIRED',
          purpose: PaymentPurpose.advance,
          reconciliationRequired: true,
        );
        expect(recon.isReconciliationRequired, isTrue);
        expect(recon.isCaptured, isFalse);
        expect(recon.isPending, isFalse);

        final PaymentConfirmationResult authorized = PaymentConfirmationResult(
          booking: recon.booking,
          attemptId: 'a1',
          attemptStatus: 'AUTHORIZED',
          purpose: PaymentPurpose.advance,
        );
        expect(authorized.isPending, isTrue);
        expect(authorized.isAuthorized, isTrue);
        expect(authorized.isCaptured, isFalse);
      },
    );

    test('refund and attempt labels cover Phase 4 lifecycle states', () {
      BookingRefundModel refund(String status) => BookingRefundModel(
        id: 'r1',
        amountPaise: 100,
        reason: 'LATE_CAPTURE',
        status: status,
        createdAt: DateTime.utc(2026, 6, 1),
        updatedAt: DateTime.utc(2026, 6, 1),
      );
      expect(refund('REQUESTED').statusLabel, 'Refund requested');
      expect(refund('PROCESSING').statusLabel, 'Refund processing');
      expect(refund('PROCESSED').statusLabel, 'Refund processed');
      expect(refund('PROCESSED').isProcessed, isTrue);
      expect(refund('RECONCILIATION_REQUIRED').isFinal, isFalse);
      expect(refund('FAILED').statusDetail, contains('rejected'));
      expect(refund('PROCESSING').statusDetail, contains('processing'));

      BookingAttemptModel attempt(String status, String provider) =>
          BookingAttemptModel(
            id: 'a1',
            purpose: 'ADVANCE',
            amountPaise: 100,
            currency: 'INR',
            status: status,
            provider: provider,
            createdAt: DateTime.utc(2026, 6, 1),
            updatedAt: DateTime.utc(2026, 6, 1),
          );
      expect(attempt('CAPTURED', 'fake').statusLabel, 'Captured (test)');
      expect(attempt('CAPTURED', 'razorpay').statusLabel, 'Captured');
      expect(attempt('ORDER_READY', 'razorpay').isOrderReady, isTrue);
      expect(
        attempt('AUTHORIZED', 'razorpay').statusLabel,
        contains('Authorized'),
      );
      expect(
        attempt('PENDING', 'razorpay').statusLabel,
        'Pending server verification',
      );
      expect(
        attempt('RECONCILIATION_REQUIRED', 'razorpay').statusLabel,
        'Reconciliation required',
      );
      expect(
        attempt('LATE_UNRECONCILED', 'razorpay').statusDetail,
        contains('refund'),
      );
    });
  });

  group('RazorpayCheckoutGateway', () {
    test(
      'opens test checkout with only public order data and listeners once',
      () async {
        final _FakeSdk sdk = _FakeSdk();
        final RazorpayCheckoutGateway gateway = RazorpayCheckoutGateway(
          sdk: sdk,
        );
        expect(sdk.successRegistrations, 1);
        final Future<PaymentGatewayCallback> pending = gateway.checkout(
          _razorpayOrder(),
          simulatedOutcome: FakePaymentOutcome.failure,
        );
        expect(sdk.openCalls, 1);
        final Map<String, dynamic> options = sdk.lastOptions!;
        expect(options['key'], 'rzp_test_public_key');
        expect(options['amount'], 20000);
        expect(options['currency'], 'INR');
        expect(options['order_id'], 'order_test_1');
        expect(
          options.keys.where((String k) => k.toLowerCase().contains('secret')),
          isEmpty,
        );
        expect(options['amount'], isA<int>());
        sdk.success!(<String, dynamic>{
          'razorpay_order_id': 'order_test_1',
          'razorpay_payment_id': 'pay_test_1',
          'razorpay_signature': 'sig_valid',
        });
        final PaymentGatewayCallback callback = await pending;
        expect(callback.outcome, FakePaymentOutcome.success);
        expect(callback.razorpayOrderId, 'order_test_1');
        expect(callback.razorpayPaymentId, 'pay_test_1');
        expect(callback.razorpaySignature, 'sig_valid');
        expect(callback.hasVerificationProof, isTrue);
        expect(callback.requiresReconciliation, isFalse);
        expect(sdk.successRegistrations, 1);
        gateway.dispose();
        expect(sdk.clearCalls, 1);
        gateway.dispose();
        expect(sdk.clearCalls, 1);
        expect(gateway.isDisposed, isTrue);
      },
    );

    test(
      'missing fields, errors and external wallet require reconciliation',
      () async {
        final _FakeSdk sdk = _FakeSdk();
        final RazorpayCheckoutGateway gateway = RazorpayCheckoutGateway(
          sdk: sdk,
        );

        final Future<PaymentGatewayCallback> missing = gateway.checkout(
          _razorpayOrder(),
          simulatedOutcome: FakePaymentOutcome.success,
        );
        sdk.success!(<String, dynamic>{
          'razorpay_order_id': 'order_test_1',
          'razorpay_payment_id': 'pay_test_1',
        });
        final PaymentGatewayCallback missingResult = await missing;
        expect(missingResult.hasVerificationProof, isFalse);
        expect(missingResult.requiresReconciliation, isTrue);

        final Future<PaymentGatewayCallback> failed = gateway.checkout(
          _razorpayOrder(),
          simulatedOutcome: FakePaymentOutcome.success,
        );
        sdk.error!(<String, dynamic>{
          'code': RazorpayCheckoutGateway.failureCancelled,
          'message': 'Payment cancelled',
        });
        final PaymentGatewayCallback failedResult = await failed;
        expect(failedResult.outcome, FakePaymentOutcome.failure);
        expect(
          failedResult.failureCode,
          RazorpayCheckoutGateway.failureCancelled,
        );
        expect(failedResult.requiresReconciliation, isTrue);

        final Future<PaymentGatewayCallback> wallet = gateway.checkout(
          _razorpayOrder(),
          simulatedOutcome: FakePaymentOutcome.success,
        );
        sdk.wallet!(<String, dynamic>{'external_wallet': 'phonepe'});
        final PaymentGatewayCallback walletResult = await wallet;
        expect(walletResult.externalWallet, 'phonepe');
        expect(walletResult.requiresReconciliation, isTrue);

        final Future<PaymentGatewayCallback> cancelled = gateway.checkout(
          _razorpayOrder(),
          simulatedOutcome: FakePaymentOutcome.success,
        );
        gateway.cancelPendingCheckout();
        final PaymentGatewayCallback cancelledResult = await cancelled;
        expect(cancelledResult.outcome, FakePaymentOutcome.pending);
        expect(cancelledResult.requiresReconciliation, isTrue);
        gateway.dispose();
      },
    );

    test('ignores stale or mismatched success events', () async {
      final _FakeSdk sdk = _FakeSdk();
      final RazorpayCheckoutGateway gateway = RazorpayCheckoutGateway(sdk: sdk);
      final Future<PaymentGatewayCallback> pending = gateway.checkout(
        _razorpayOrder(),
        simulatedOutcome: FakePaymentOutcome.success,
      );
      sdk.success!(<String, dynamic>{
        'razorpay_order_id': 'order_other',
        'razorpay_payment_id': 'pay_other',
        'razorpay_signature': 'sig_other',
      });
      expect(gateway.ignoredEvents, 1);
      sdk.success!(<String, dynamic>{
        'razorpay_order_id': 'order_test_1',
        'razorpay_payment_id': 'pay_test_1',
        'razorpay_signature': 'sig_valid',
      });
      final PaymentGatewayCallback callback = await pending;
      expect(callback.razorpayPaymentId, 'pay_test_1');
      // Late duplicate after completion is ignored, never throws.
      sdk.success!(<String, dynamic>{
        'razorpay_order_id': 'order_test_1',
        'razorpay_payment_id': 'pay_test_1',
        'razorpay_signature': 'sig_valid',
      });
      expect(gateway.ignoredEvents, 2);
      gateway.dispose();
    });

    test(
      'refuses live, non-test-key, non-razorpay and settled orders',
      () async {
        final _FakeSdk sdk = _FakeSdk();
        final RazorpayCheckoutGateway gateway = RazorpayCheckoutGateway(
          sdk: sdk,
        );
        void rejects(PaymentOrderModel order) {
          expect(
            () => gateway.checkout(
              order,
              simulatedOutcome: FakePaymentOutcome.success,
            ),
            throwsStateError,
          );
        }

        rejects(_razorpayOrder(testMode: false));
        rejects(_razorpayOrder(keyId: 'rzp_live_abc'));
        rejects(_razorpayOrder(provider: 'fake'));
        rejects(_razorpayOrder(status: 'CAPTURED'));
        rejects(_razorpayOrder(amountPaise: 0));
        rejects(_razorpayOrder(currency: 'USD'));
        expect(sdk.openCalls, 0);
        gateway.dispose();
        await expectLater(
          gateway.checkout(
            _razorpayOrder(),
            simulatedOutcome: FakePaymentOutcome.success,
          ),
          throwsStateError,
        );
      },
    );
  });

  group('Phase 4 error mapping', () {
    test(
      'maps Edge Function codes safely without leaking provider details',
      () {
        final AppException invalidSig = mapError(
          const FunctionsHttpException(
            status: 422,
            details: <String, dynamic>{
              'error': <String, dynamic>{
                'code': 'PAYMENT_SIGNATURE_INVALID',
                'message': 'We could not verify this payment. Check status before retrying.',
              },
            },
          ),
        );
        expect(invalidSig, isA<ConflictException>());
        expect(invalidSig.userMessage, contains('verify this payment'));

        final AppException ambiguous = mapError(
          const FunctionsHttpException(
            status: 503,
            details: <String, dynamic>{
              'error': <String, dynamic>{
                'code': 'PROVIDER_AMBIGUOUS',
                'message': 'Payment status is unclear. Check status.',
              },
            },
          ),
        );
        expect(ambiguous, isA<PaymentUnavailableException>());
        expect(ambiguous.userMessage, contains('unclear'));

        final AppException unknown = mapError(
          const FunctionsHttpException(
            status: 500,
            details: 'internal secret rzp_test_should_not_leak',
          ),
        );
        expect(unknown, isA<PaymentUnavailableException>());
        expect(unknown.userMessage.toLowerCase(), isNot(contains('rzp_')));
        expect(unknown.userMessage, isNot(contains('secret')));

        final AppException network = mapError(
          const FunctionsFetchException(reasonPhrase: 'offline'),
        );
        expect(network, isA<NetworkException>());

        final AppException conflict409 = mapError(
          const FunctionsHttpException(
            status: 409,
            details: <String, dynamic>{
              'error': <String, dynamic>{
                'code': 'RECONCILIATION_PENDING',
                'message': 'Payment is still being confirmed.',
              },
            },
          ),
        );
        expect(conflict409, isA<ConflictException>());
      },
    );
  });

  group('Phase 4 fake repository and controllers', () {
    test(
      'gateway order, verification, reconciliation and admin refunds',
      () async {
        final Phase3Env env = Phase3Env(isAdmin: true);
        final WorkBookingModel booking = await env.reserve();
        final ProviderContainer container = ProviderContainer(
          overrides: [
            workerHiringRepositoryProvider.overrideWithValue(env.repo),
          ],
        );
        addTearDown(container.dispose);

        final PaymentOrderModel? order = await container
            .read(workPaymentOrderControllerProvider.notifier)
            .createGatewayOrder(
              bookingId: booking.id,
              purpose: PaymentPurpose.advance,
              requestKey: 'req_p4_gateway_order_1',
            );
        expect(order, isNotNull);
        expect(order!.provider, 'razorpay');
        expect(order.gatewayKeyId, startsWith('rzp_test_'));
        expect(order.status, 'ORDER_READY');
        expect(env.repo.createGatewayOrderCalls, 1);
        expect(env.repo.createPaymentOrderCalls, 0);

        // Invalid signature is rejected by the server and nothing is captured.
        final PaymentConfirmationResult? invalid = await container
            .read(workPaymentEngineControllerProvider.notifier)
            .verify(
              bookingId: booking.id,
              attemptId: order.attemptId,
              razorpayOrderId: order.gatewayOrderId,
              razorpayPaymentId: 'pay_bad',
              razorpaySignature: 'invalid',
              requestKey: 'req_p4_verify_bad_1',
            );
        expect(invalid, isNull);
        expect(
          container.read(workPaymentEngineControllerProvider).error,
          isA<ConflictException>(),
        );
        expect(
          env.repo.attemptsFor(booking.id).single.status,
          isNot('CAPTURED'),
        );

        // Valid verification captures the advance through server confirmation.
        final PaymentConfirmationResult? verified = await container
            .read(workPaymentEngineControllerProvider.notifier)
            .verify(
              bookingId: booking.id,
              attemptId: order.attemptId,
              razorpayOrderId: order.gatewayOrderId,
              razorpayPaymentId: 'pay_test_1',
              razorpaySignature: 'sig_valid',
              requestKey: 'req_p4_verify_ok_1',
            );
        expect(verified, isNotNull);
        expect(verified!.isCaptured, isTrue);
        expect(verified.booking.status, WorkerBookingStatus.awaitingWorker);
        expect(verified.booking.obligationFor('ADVANCE')?.capturedPaise, 10000);
        expect(env.repo.confirmFakePaymentCalls, 0);
        expect(env.repo.verifyGatewayPaymentCalls, 2);

        // Admin refund workflow: non-admin rejected, admin request processed.
        final RefundRequestResult refund = await env.repo.requestAdminRefund(
          bookingId: booking.id,
          amountPaise: 5000,
          reason: 'Partial goodwill refund',
          requestKey: 'req_p4_admin_refund_1',
        );
        expect(refund.status, 'REQUESTED');
        expect(refund.amountPaise, 5000);
        expect(refund.approvalRequired, isTrue);
        expect(env.repo.refundsFor(booking.id).single.status, 'REQUESTED');
        // Phase 5 two-person rule: the requester cannot process their own
        // provider refund before a different admin approves it.
        final GatewayBatchSummary blocked = await env.repo
            .processDueGatewayRefunds();
        expect(blocked.okCount, 0);
        expect(env.repo.refundsFor(booking.id).single.status, 'REQUESTED');
        // A different administrator approves; then it can be processed.
        env.repo.currentUserId = 'admin2';
        final AdminRefundApprovalResult approved = await env.repo
            .adminApproveRefund(
              refundId: refund.refundId,
              note: 'Checked with provider',
            );
        expect(approved.approvedBy, 'admin2');
        final GatewayBatchSummary processed = await env.repo
            .processDueGatewayRefunds();
        expect(processed.okCount, 1);
        expect(env.repo.refundsFor(booking.id).single.status, 'PROCESSED');
        expect(env.repo.refundsFor(booking.id).single.isProcessed, isTrue);
        // Repeating with same key is idempotent.
        final RefundRequestResult repeated = await env.repo.requestAdminRefund(
          bookingId: booking.id,
          amountPaise: 5000,
          reason: 'Partial goodwill refund',
          requestKey: 'req_p4_admin_refund_1',
        );
        expect(repeated.refundId, refund.refundId);

        final Phase3Env customerEnv = Phase3Env();
        final WorkBookingModel other = await customerEnv.reserve();
        await expectLater(
          customerEnv.repo.requestAdminRefund(
            bookingId: other.id,
            amountPaise: 1000,
            reason: 'Not allowed',
            requestKey: 'req_p4_admin_refund_2',
          ),
          throwsA(isA<PermissionDeniedException>()),
        );
      },
    );

    test(
      'reconciliation resolves ambiguous verification and duplicate keys',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await env.reserve();
        final PaymentOrderModel order = await env.repo.createGatewayOrder(
          bookingId: booking.id,
          purpose: PaymentPurpose.advance,
          requestKey: 'req_p4_recon_order_1',
        );
        env.repo.gatewayForceReconcileSignature = 'sig_reconcile';
        final PaymentConfirmationResult recon = await env.repo
            .verifyGatewayPayment(
              bookingId: booking.id,
              attemptId: order.attemptId,
              razorpayOrderId: order.gatewayOrderId,
              razorpayPaymentId: 'pay_1',
              razorpaySignature: 'sig_reconcile',
              requestKey: 'req_p4_recon_verify_1',
            );
        expect(recon.isReconciliationRequired, isTrue);
        expect(recon.isCaptured, isFalse);
        expect(
          env.repo.attemptsFor(booking.id).single.status,
          'RECONCILIATION_REQUIRED',
        );

        // Pending reconcile does not capture and stays non-final.
        final PaymentConfirmationResult pending = await env.repo
            .reconcileGatewayPayment(
              bookingId: booking.id,
              attemptId: order.attemptId,
              requestKey: 'req_p4_recon_check_1',
            );
        expect(pending.isCaptured, isFalse);
        expect(pending.isReconciliationRequired, isTrue);

        env.repo.gatewayReconcileOutcome = 'success';
        final PaymentConfirmationResult resolved = await env.repo
            .reconcileGatewayPayment(
              bookingId: booking.id,
              attemptId: order.attemptId,
              requestKey: 'req_p4_recon_check_2',
            );
        expect(resolved.isCaptured, isTrue);
        expect(resolved.booking.status, WorkerBookingStatus.awaitingWorker);
        expect(env.repo.lastReconcileAttemptId, order.attemptId);
      },
    );
  });

  group('Phase 4 checkout screen', () {
    testWidgets(
      'Razorpay success calls server verify and shows verified card',
      (WidgetTester tester) async {
        final Phase3Env env = Phase3Env(now: DateTime.now().toUtc());
        final WorkBookingModel booking = await env.reserve();
        final ({
          ProviderContainer container,
          RazorpayCheckoutGateway gateway,
          _FakeSdk sdk,
        })
        harness = await _pumpRazorpayCheckout(
          tester,
          env,
          bookingId: booking.id,
        );
        expect(
          find.byKey(const Key('checkout_razorpay_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('checkout_outcome_selector')),
          findsNothing,
        );
        expect(find.textContaining('with Razorpay (test)'), findsOneWidget);
        expect(env.repo.createGatewayOrderCalls, 1);
        expect(env.repo.createPaymentOrderCalls, 0);

        await tester.tap(find.byKey(const Key('checkout_pay_button')));
        await tester.pump();
        expect(harness.gateway.checkoutCalls, 1);
        final BookingAttemptModel attempt = env.repo
            .attemptsFor(booking.id)
            .single;
        harness.sdk.success!(<String, dynamic>{
          'razorpay_order_id': attempt.providerOrderId,
          'razorpay_payment_id': 'pay_test_1',
          'razorpay_signature': 'sig_valid',
        });
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('checkout_success_card')), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('checkout_success_message')))
              .data,
          contains('Awaiting worker'),
        );
        expect(env.repo.verifyGatewayPaymentCalls, 1);
        expect(env.repo.confirmFakePaymentCalls, 0);
        final WorkBookingModel? fresh = await harness.container.read(
          workBookingProvider(booking.id).future,
        );
        expect(fresh?.status, WorkerBookingStatus.awaitingWorker);
      },
    );

    testWidgets(
      'ambiguous verification shows reconciliation, then resolves on check status',
      (WidgetTester tester) async {
        final Phase3Env env = Phase3Env(now: DateTime.now().toUtc());
        final WorkBookingModel booking = await env.reserve();
        final harness = await _pumpRazorpayCheckout(
          tester,
          env,
          bookingId: booking.id,
        );
        await tester.tap(find.byKey(const Key('checkout_pay_button')));
        await tester.pump();
        final BookingAttemptModel attempt = env.repo
            .attemptsFor(booking.id)
            .single;
        harness.sdk.success!(<String, dynamic>{
          'razorpay_order_id': attempt.providerOrderId,
          'razorpay_payment_id': 'pay_test_1',
          'razorpay_signature': 'reconcile',
        });
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('checkout_success_card')), findsNothing);
        expect(
          find.byKey(const Key('checkout_reconciliation_card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('checkout_pay_button')), findsNothing);

        env.repo.gatewayReconcileOutcome = 'success';
        await _tapKey(tester, 'checkout_check_status');
        expect(find.byKey(const Key('checkout_success_card')), findsOneWidget);
        expect(env.repo.attemptsFor(booking.id).single.status, 'CAPTURED');
      },
    );

    testWidgets(
      'provider failure callback reconciles with server before showing UI',
      (WidgetTester tester) async {
        final Phase3Env env = Phase3Env(now: DateTime.now().toUtc());
        final WorkBookingModel booking = await env.reserve();
        final harness = await _pumpRazorpayCheckout(
          tester,
          env,
          bookingId: booking.id,
        );
        await tester.tap(find.byKey(const Key('checkout_pay_button')));
        await tester.pump();
        harness.sdk.error!(<String, dynamic>{
          'code': RazorpayCheckoutGateway.failureCancelled,
          'message': 'Payment cancelled',
        });
        await tester.pumpAndSettle();

        expect(env.repo.verifyGatewayPaymentCalls, 0);
        expect(env.repo.reconcileGatewayPaymentCalls, 1);
        expect(find.byKey(const Key('checkout_success_card')), findsNothing);
        expect(find.byKey(const Key('checkout_failed_card')), findsNothing);
        // Server confirmed no payment was captured for this order yet.
        expect(find.byKey(const Key('checkout_pay_button')), findsOneWidget);
        expect(
          env.repo.attemptsFor(booking.id).single.status,
          isNot('CAPTURED'),
        );
      },
    );

    testWidgets(
      'recreated screen reconciles an unresolved provider attempt before retry',
      (WidgetTester tester) async {
        final Phase3Env env = Phase3Env(now: DateTime.now().toUtc());
        final WorkBookingModel booking = await env.reserve();
        final harness = await _pumpRazorpayCheckout(
          tester,
          env,
          bookingId: booking.id,
        );
        await tester.tap(find.byKey(const Key('checkout_pay_button')));
        await tester.pump();
        final BookingAttemptModel attempt = env.repo
            .attemptsFor(booking.id)
            .single;
        harness.sdk.success!(<String, dynamic>{
          'razorpay_order_id': attempt.providerOrderId,
          'razorpay_payment_id': 'pay_test_1',
          'razorpay_signature': 'reconcile',
        });
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('checkout_reconciliation_card')),
          findsOneWidget,
        );

        // Recreate the checkout screen with the same repository/attempt.
        final _FakeSdk sdk2 = _FakeSdk();
        final RazorpayCheckoutGateway gateway2 = RazorpayCheckoutGateway(
          sdk: sdk2,
        );
        addTearDown(gateway2.dispose);
        final ProviderContainer container2 = ProviderContainer(
          overrides: [
            workerHiringRepositoryProvider.overrideWithValue(env.repo),
            workPaymentGatewayProvider.overrideWithValue(gateway2),
          ],
        );
        addTearDown(container2.dispose);
        final GoRouter router2 = GoRouter(
          initialLocation: AppRoutes.workHireAdvanceCheckoutPath(booking.id),
          routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.workHireAdvanceCheckout,
              builder: (_, GoRouterState state) => AdvanceCheckoutScreen(
                bookingId: state.pathParameters['id'] ?? '',
                purpose: PaymentPurpose.advance,
              ),
            ),
            GoRoute(
              path: AppRoutes.workHireBookingDetail,
              builder: (_, GoRouterState state) => BookingDetailScreen(
                bookingId: state.pathParameters['id'] ?? '',
              ),
            ),
          ],
        );
        addTearDown(router2.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container2,
            child: MaterialApp.router(
              theme: AppTheme.light,
              routerConfig: router2,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // On recreation, pending reconcile keeps reconciliation visible and
        // does not offer a fresh payment.
        expect(env.repo.reconcileGatewayPaymentCalls, 1);
        expect(
          find.byKey(const Key('checkout_reconciliation_card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('checkout_pay_button')), findsNothing);

        env.repo.gatewayReconcileOutcome = 'success';
        await _tapKey(tester, 'checkout_check_status');
        expect(find.byKey(const Key('checkout_success_card')), findsOneWidget);
        expect(sdk2.openCalls, 0);
      },
    );
  });

  group('Phase 4 booking detail UI', () {
    testWidgets('shows refund progress and test-only estimated worker share', (
      WidgetTester tester,
    ) async {
      final Phase3Env env = Phase3Env(isAdmin: true);
      final WorkBookingModel booking = await env.reserve();
      final PaymentOrderModel order = await env.createOrder(booking.id);
      await env.confirm(booking.id, order.attemptId);
      await env.repo.requestAdminRefund(
        bookingId: booking.id,
        amountPaise: 5000,
        reason: 'Partial goodwill refund',
        requestKey: 'req_p4_detail_refund_1',
      );
      final harness = await _pumpFakeCheckout(
        tester,
        env,
        bookingId: booking.id,
      );
      expect(harness.gateway.checkoutCalls, 0);
      expect(find.byKey(const Key('booking_refunds_card')), findsOneWidget);
      expect(find.text('Refund requested'), findsOneWidget);
      expect(
        find.byKey(const Key('booking_payout_disabled_note')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<PriceText>(
              find.byKey(const Key('booking_estimated_worker_share')),
            )
            .paise,
        45000,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('booking_payout_disabled_note')))
            .data,
        contains('Payouts are disabled'),
      );

      // Still awaiting second-admin approval, so processing is blocked.
      await env.repo.processDueGatewayRefunds();
      expect(env.repo.refundsFor(booking.id).single.status, 'REQUESTED');
      env.repo.currentUserId = 'admin2';
      await env.repo.adminApproveRefund(
        refundId: env.repo.refundsFor(booking.id).single.id,
        note: 'Approved after provider check',
      );
      await env.repo.processDueGatewayRefunds();
      harness.container.invalidate(workBookingProvider(booking.id));
      await tester.pumpAndSettle();
      expect(find.text('Refund processed'), findsOneWidget);
    });
  });
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_payment_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_quote_model.dart';
import 'package:lee_shop/features/worker_hiring/data/payment_gateway.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_booking_status.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';

import 'phase3_test_support.dart';

ProviderContainer _container(Phase3Env env) {
  final ProviderContainer container = ProviderContainer(
    overrides: [workerHiringRepositoryProvider.overrideWithValue(env.repo)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('workQuoteProvider', () {
    test('loads a server-computed quote', () async {
      final Phase3Env env = Phase3Env();
      final ProviderContainer container = _container(env);
      final WorkQuoteKey key = (
        workerId: kP3WorkerId,
        serviceId: kP3ServiceId,
        slotId: kP3SlotId,
      );
      container.listen<AsyncValue<WorkQuoteModel>>(
        workQuoteProvider(key),
        (_, _) {},
      );

      final WorkQuoteModel quote = await container.read(
        workQuoteProvider(key).future,
      );

      expect(quote.totalPaise, 50000);
      expect(quote.advancePaise, 10000);
      expect(quote.policyVersion, kP3PolicyVersion);
      expect(env.repo.previewQuoteCalls, 1);
    });
  });

  group('WorkReserveController', () {
    test('reserves once and blocks duplicate taps while in flight', () async {
      final Phase3Env env = Phase3Env();
      env.repo.delay = const Duration(milliseconds: 30);
      final ProviderContainer container = _container(env);
      final WorkReserveController controller = container.read(
        workReserveControllerProvider.notifier,
      );

      final Future<WorkBookingModel?> first = controller.reserve(
        env.reserveInput(requestKey: 'req_ctrl_reserve_01'),
      );
      final WorkBookingModel? duplicate = await controller.reserve(
        env.reserveInput(requestKey: 'req_ctrl_reserve_02'),
      );

      expect(duplicate, isNull);
      expect(env.repo.createPhase3BookingCalls, 1);

      final WorkBookingModel? booking = await first;
      expect(booking, isNotNull);
      expect(booking!.status, WorkerBookingStatus.pendingAdvance);
      expect(
        container.read(workReserveControllerProvider).value?.id,
        booking.id,
      );
      expect(env.repo.createPhase3BookingCalls, 1);
    });

    test('maps conflicts and clears the error', () async {
      final Phase3Env env = Phase3Env();
      env.repo.phase3Error = const ConflictException(
        'The price changed. Review the updated quote before reserving.',
      );
      final ProviderContainer container = _container(env);
      final WorkReserveController controller = container.read(
        workReserveControllerProvider.notifier,
      );

      final WorkBookingModel? booking = await controller.reserve(
        env.reserveInput(),
      );

      expect(booking, isNull);
      final Object? error = container.read(workReserveControllerProvider).error;
      expect(error, isA<ConflictException>());
      expect(
        (error! as ConflictException).userMessage,
        'The price changed. Review the updated quote before reserving.',
      );

      controller.clearError();
      expect(container.read(workReserveControllerProvider).hasError, isFalse);
    });
  });

  group('WorkBookingEngineController', () {
    test('applies an action with concurrency and idempotency fields', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      final ProviderContainer container = _container(env);
      final WorkBookingEngineController controller = container.read(
        workBookingEngineControllerProvider.notifier,
      );

      final WorkBookingModel? updated = await controller.applyAction(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_ctrl_accept_0001',
        expectedVersion: 2,
      );

      expect(updated, isNotNull);
      expect(updated!.status, WorkerBookingStatus.confirmed);
      expect(env.repo.lastEngineAction, BookingEngineAction.accept);
      expect(env.repo.lastActionExpectedVersion, 2);
      expect(env.repo.lastActionRequestKey, 'req_ctrl_accept_0001');
      expect(
        container.read(workBookingEngineControllerProvider).value?.status,
        WorkerBookingStatus.confirmed,
      );
    });

    test('blocks duplicate action taps while in flight', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      env.repo.delay = const Duration(milliseconds: 30);
      final ProviderContainer container = _container(env);
      final WorkBookingEngineController controller = container.read(
        workBookingEngineControllerProvider.notifier,
      );

      final Future<WorkBookingModel?> first = controller.applyAction(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_ctrl_dup_accept_1',
        expectedVersion: 2,
      );
      final WorkBookingModel? second = await controller.applyAction(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_ctrl_dup_accept_2',
        expectedVersion: 2,
      );

      expect(second, isNull);
      expect(await first, isNotNull);
      expect(env.repo.performPhase3ActionCalls, 1);
    });

    test('passes reject reason and dispute category through', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      final ProviderContainer container = _container(env);
      final WorkBookingEngineController controller = container.read(
        workBookingEngineControllerProvider.notifier,
      );

      final WorkBookingModel? rejected = await controller.applyAction(
        bookingId: booking.id,
        action: BookingEngineAction.reject,
        reason: 'Already booked at this time.',
        requestKey: 'req_ctrl_reject_0001',
      );

      expect(rejected!.status, WorkerBookingStatus.cancelled);
      expect(env.repo.lastActionReason, 'Already booked at this time.');
      expect(rejected.refunds.length, 1);
      expect(env.repo.refundsFor(booking.id).single.reason, 'WORKER_REJECTED');
    });

    test('surfaces conflict errors', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      env.repo.phase3Error = const ConflictException(
        'This booking changed. Refresh and try again.',
      );
      final ProviderContainer container = _container(env);
      final WorkBookingEngineController controller = container.read(
        workBookingEngineControllerProvider.notifier,
      );

      final WorkBookingModel? updated = await controller.applyAction(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_ctrl_conflict_01',
      );

      expect(updated, isNull);
      expect(
        container.read(workBookingEngineControllerProvider).error,
        isA<ConflictException>(),
      );
      controller.clearError();
      expect(
        container.read(workBookingEngineControllerProvider).hasError,
        isFalse,
      );
    });
  });

  group('payment controllers', () {
    test('creates, reuses and resets a fake payment order', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();
      final ProviderContainer container = _container(env);
      final WorkPaymentOrderController controller = container.read(
        workPaymentOrderControllerProvider.notifier,
      );

      final PaymentOrderModel? first = await controller.createOrder(
        bookingId: booking.id,
        purpose: PaymentPurpose.advance,
        requestKey: 'req_ctrl_order_0001',
      );
      expect(first, isNotNull);
      expect(first!.testMode, isTrue);
      expect(first.provider, 'fake');
      expect(first.amountPaise, 10000);
      expect(
        container.read(workPaymentOrderControllerProvider).value?.attemptId,
        first.attemptId,
      );

      controller.reset();
      expect(container.read(workPaymentOrderControllerProvider).value, isNull);
    });

    test('payment order error is mapped to a user-safe exception', () async {
      final Phase3Env env = Phase3Env();
      env.repo.phase3Error = const PermissionDeniedException(
        message: 'Only the customer can pay for this booking.',
      );
      final ProviderContainer container = _container(env);
      final WorkPaymentOrderController controller = container.read(
        workPaymentOrderControllerProvider.notifier,
      );

      final PaymentOrderModel? order = await controller.createOrder(
        bookingId: 'b1',
        purpose: PaymentPurpose.advance,
        requestKey: 'req_ctrl_order_err1',
      );

      expect(order, isNull);
      expect(
        container.read(workPaymentOrderControllerProvider).error,
        isA<PermissionDeniedException>(),
      );
    });

    test('confirms a fake payment and blocks duplicate submits', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();
      final PaymentOrderModel order = await env.createOrder(booking.id);
      final ProviderContainer container = _container(env);
      final WorkPaymentEngineController controller = container.read(
        workPaymentEngineControllerProvider.notifier,
      );

      final PaymentConfirmationResult? result = await controller.confirm(
        bookingId: booking.id,
        attemptId: order.attemptId,
        outcome: FakePaymentOutcome.success,
        requestKey: 'req_ctrl_confirm_001',
      );

      expect(result, isNotNull);
      expect(result!.attemptStatus, 'CAPTURED');
      expect(result.booking.status, WorkerBookingStatus.awaitingWorker);
      expect(env.repo.confirmFakePaymentCalls, 1);

      controller.reset();
      expect(container.read(workPaymentEngineControllerProvider).value, isNull);
    });

    test('keeps an error when the server rejects the confirmation', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();
      final PaymentOrderModel order = await env.createOrder(booking.id);
      env.repo.phase3Error = const ConflictException(
        'This booking changed. Refresh and try again.',
      );
      final ProviderContainer container = _container(env);
      final WorkPaymentEngineController controller = container.read(
        workPaymentEngineControllerProvider.notifier,
      );

      final PaymentConfirmationResult? result = await controller.confirm(
        bookingId: booking.id,
        attemptId: order.attemptId,
        outcome: FakePaymentOutcome.success,
        requestKey: 'req_ctrl_confirm_err',
      );

      expect(result, isNull);
      expect(
        container.read(workPaymentEngineControllerProvider).error,
        isA<ConflictException>(),
      );
    });
  });

  group('WorkBookingExpiryController', () {
    test('expires due holds and reports the count', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();
      final ProviderContainer container = _container(env);
      final WorkBookingExpiryController controller = container.read(
        workBookingExpiryControllerProvider.notifier,
      );

      expect(await controller.expireDue(), 0);
      env.advance(const Duration(minutes: 16));
      expect(await controller.expireDue(), 1);
      expect(container.read(workBookingExpiryControllerProvider).value, 1);
      expect(env.repo.bookings.single.status, WorkerBookingStatus.expired);
      expect(env.repo.hasActiveReservationFor(booking.id), isFalse);
    });

    test('returns zero and records the error when the sweep fails', () async {
      final Phase3Env env = Phase3Env();
      env.repo.phase3Error = const NetworkException();
      final ProviderContainer container = _container(env);
      final WorkBookingExpiryController controller = container.read(
        workBookingExpiryControllerProvider.notifier,
      );

      expect(await controller.expireDue(), 0);
      expect(
        container.read(workBookingExpiryControllerProvider).error,
        isA<NetworkException>(),
      );
    });
  });

  group('WorkDisputeAdminController', () {
    test('admin resolves a dispute and non-admin is rejected', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_ctrl_admin_accept',
      );
      env.repo.currentUserId = kP3CustomerId;
      final List<Object> outcomes = <Object>[];
      final WorkBookingModel disputed = await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.openDispute,
        reason: 'The work was not done as agreed.',
        disputeCategory: DisputeCategory.quality,
        requestKey: 'req_ctrl_admin_open_01',
      );
      final ProviderContainer container = _container(env);
      final WorkDisputeAdminController controller = container.read(
        workDisputeAdminControllerProvider.notifier,
      );

      final WorkBookingModel? denied = await controller.resolve(
        disputeId: disputed.dispute!.id,
        outcome: DisputeResolutionOutcome.cancel,
        resolution: 'Cancelled by support after review.',
      );
      expect(denied, isNull);
      outcomes.add(container.read(workDisputeAdminControllerProvider).error!);
      expect(outcomes.single, isA<PermissionDeniedException>());

      env.repo.isAdmin = true;
      final WorkBookingModel? resolved = await controller.resolve(
        disputeId: disputed.dispute!.id,
        outcome: DisputeResolutionOutcome.cancel,
        resolution: 'Cancelled by support after review.',
      );
      expect(resolved, isNotNull);
      expect(resolved!.status, WorkerBookingStatus.cancelled);
      expect(resolved.dispute!.status, 'RESOLVED');
      expect(env.repo.resolveDisputeCalls, 2);
      expect(
        container.read(workDisputeAdminControllerProvider).value?.status,
        WorkerBookingStatus.cancelled,
      );

      controller.clearError();
      expect(env.repo.lastResolveOutcome, DisputeResolutionOutcome.cancel);
    });
  });

  group('FakeCheckoutGateway', () {
    test('is explicitly test-only and echoes the simulated outcome', () async {
      final FakeCheckoutGateway gateway = FakeCheckoutGateway();
      final PaymentOrderModel order = PaymentOrderModel(
        attemptId: 'att-1',
        bookingId: 'b1',
        purpose: PaymentPurpose.advance,
        gatewayOrderId: 'fake_order_att1',
        gatewayKeyId: 'fake_test_key',
        amountPaise: 10000,
        currency: 'INR',
        status: 'CREATED',
        provider: 'fake',
        testMode: true,
        bookingStatus: 'PENDING_ADVANCE',
      );

      final PaymentGatewayCallback callback = await gateway.checkout(
        order,
        simulatedOutcome: FakePaymentOutcome.pending,
      );

      expect(gateway.providerName, 'fake');
      expect(gateway.isTestMode, isTrue);
      expect(gateway.checkoutCalls, 1);
      expect(gateway.lastOrder?.attemptId, 'att-1');
      expect(gateway.lastSimulatedOutcome, FakePaymentOutcome.pending);
      expect(callback.outcome, FakePaymentOutcome.pending);
      expect(callback.reference, 'fake_checkout_att-1');
    });

    test('provider defaults to the fake gateway', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      final WorkPaymentGateway gateway = container.read(
        workPaymentGatewayProvider,
      );
      expect(gateway, isA<FakeCheckoutGateway>());
      expect(gateway.isTestMode, isTrue);
    });
  });
}

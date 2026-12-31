import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_payment_engine_models.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_quote_model.dart';
import 'package:lee_shop/features/worker_hiring/domain/booking_engine_action.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_booking_status.dart';

import 'fake_worker_hiring_repository.dart';
import 'phase3_test_support.dart';

Matcher _throwsA<T extends AppException>([String? message]) {
  return throwsA(
    predicate<Object>(
      (Object error) =>
          error is T && (message == null || error.userMessage == message),
      'throws $T${message == null ? '' : ' with message "$message"'}',
    ),
  );
}

void main() {
  group('quote preview', () {
    test(
      'computes policy totals in integer paise with a 90-minute slot',
      () async {
        final Phase3Env env = Phase3Env(pricePaise: 50000, durationMinutes: 90);

        final WorkQuoteModel quote = await env.repo.previewWorkQuote(
          workerId: kP3WorkerId,
          serviceId: kP3ServiceId,
          slotId: kP3SlotId,
        );

        expect(quote.workerId, kP3WorkerId);
        expect(quote.workerName, 'Ravi Kumar');
        expect(quote.serviceTitle, 'Wiring check');
        expect(quote.durationMinutes, 90);
        expect(quote.startsAt, env.slotStart);
        expect(quote.endsAt, env.slotEnd);
        expect(quote.locality, 'Chennai');
        expect(quote.totalPaise, 50000);
        expect(quote.advancePaise, 10000);
        expect(quote.balancePaise, 40000);
        expect(quote.commissionBasisPoints, 1000);
        expect(quote.commissionPaise, 5000);
        expect(quote.currency, 'INR');
        expect(quote.policyVersion, kP3PolicyVersion);
        expect(quote.holdMinutes, 15);
        expect(quote.acceptanceMinutes, 30);
        expect(quote.minLeadMinutes, 60);
        expect(quote.cancellationTerms, isNotEmpty);
        expect(env.repo.previewQuoteCalls, 1);
        expect(env.repo.lastPreviewWorkerId, kP3WorkerId);
        expect(env.repo.lastPreviewServiceId, kP3ServiceId);
        expect(env.repo.lastPreviewSlotId, kP3SlotId);
      },
    );

    test('rounds advance and commission half-up', () async {
      final Phase3Env env = Phase3Env(pricePaise: 33333);
      final WorkQuoteModel quote = await env.repo.previewWorkQuote(
        workerId: kP3WorkerId,
        serviceId: kP3ServiceId,
        slotId: kP3SlotId,
      );
      // 20% of 33333 = 6666.6 -> 6667; 10% = 3333.3 -> 3333.
      expect(quote.advancePaise, 6667);
      expect(quote.balancePaise, 26666);
      expect(quote.commissionPaise, 3333);
    });

    test('rejects a slot inside the minimum lead time', () async {
      final Phase3Env env = Phase3Env(lead: const Duration(minutes: 30));
      await expectLater(
        env.repo.previewWorkQuote(
          workerId: kP3WorkerId,
          serviceId: kP3ServiceId,
          slotId: kP3SlotId,
        ),
        _throwsA<ValidationFailureException>(
          'Choose a slot at least 60 minutes from now.',
        ),
      );
    });

    test('rejects a mismatched service duration', () async {
      final Phase3Env env = Phase3Env(durationMinutes: 90);
      // Replace the 90-minute slot with a 2-hour slot for the same worker.
      env.repo.publicSlots[0] = fakeWorkerSlot(
        id: kP3SlotId,
        workerId: kP3WorkerId,
        startsAt: env.slotStart,
        endsAt: env.slotStart.add(const Duration(hours: 2)),
      );
      await expectLater(
        env.repo.previewWorkQuote(
          workerId: kP3WorkerId,
          serviceId: kP3ServiceId,
          slotId: kP3SlotId,
        ),
        _throwsA<ValidationFailureException>(
          'This service does not match the selected slot duration.',
        ),
      );
    });

    test('rejects an already reserved slot with a conflict', () async {
      final Phase3Env env = Phase3Env(slotReserved: true);
      await expectLater(
        env.repo.previewWorkQuote(
          workerId: kP3WorkerId,
          serviceId: kP3ServiceId,
          slotId: kP3SlotId,
        ),
        _throwsA<ConflictException>('This time is no longer available.'),
      );
    });

    test('rejects self-hiring and unavailable workers', () async {
      final Phase3Env self = Phase3Env(currentUserId: kP3WorkerUserId);
      await expectLater(
        self.repo.previewWorkQuote(
          workerId: kP3WorkerId,
          serviceId: kP3ServiceId,
          slotId: kP3SlotId,
        ),
        _throwsA<ValidationFailureException>('You cannot hire yourself.'),
      );

      final Phase3Env unavailable = Phase3Env(workerAvailable: false);
      await expectLater(
        unavailable.repo.previewWorkQuote(
          workerId: kP3WorkerId,
          serviceId: kP3ServiceId,
          slotId: kP3SlotId,
        ),
        _throwsA<ValidationFailureException>(
          'This worker is not currently available for booking.',
        ),
      );
    });
  });

  group('atomic reservation', () {
    test('creates an immutable quote snapshot and holds the slot', () async {
      final Phase3Env env = Phase3Env();

      final WorkBookingModel created = await env.reserve();

      expect(created.isPhase3, isTrue);
      expect(created.status, WorkerBookingStatus.pendingAdvance);
      expect(created.version, 1);
      expect(created.serviceId, kP3ServiceId);
      expect(created.slotId, kP3SlotId);
      expect(created.totalPaise, 50000);
      expect(created.advancePaise, 10000);
      expect(created.balancePaise, 40000);
      expect(created.commissionPaise, 5000);
      expect(created.policyVersion, kP3PolicyVersion);
      expect(
        created.holdExpiresAt,
        env.clockNow.add(const Duration(minutes: 15)),
      );
      expect(created.acceptanceExpiresAt, isNull);
      expect(created.startsAt, env.slotStart);
      expect(created.endsAt, env.slotEnd);
      expect(created.locality, kP3Locality);
      expect(created.serviceAddress, kP3Address);
      expect(created.contactNumber, kP3Contact);
      expect(created.taskNotes, kP3Notes);
      expect(created.obligations.length, 2);
      expect(created.obligationFor('ADVANCE')!.requiredPaise, 10000);
      expect(created.obligationFor('ADVANCE')!.status, 'PENDING');
      expect(created.obligationFor('BALANCE')!.requiredPaise, 40000);
      expect(created.obligationFor('BALANCE')!.status, 'PENDING');
      expect(created.nextActions, <BookingNextAction>[
        BookingNextAction.payAdvance,
        BookingNextAction.cancel,
      ]);
      expect(env.repo.isSlotReserved, isTrue);
      expect(env.repo.hasActiveReservationFor(created.id), isTrue);
      expect(
        env.repo.timelineFor(created.id).single.reasonCode,
        'BOOKING_CREATED',
      );
      expect(
        env.repo.timelineFor(created.id).single.toStatus,
        'PENDING_ADVANCE',
      );
      expect(
        env.repo.notifications.map((FakeNotification n) => n.templateKey),
        <String>['booking_created'],
      );
    });

    test('rejects a second reservation for the same slot', () async {
      final Phase3Env env = Phase3Env();
      await env.reserve(requestKey: 'req_test_key_0001');

      await expectLater(
        env.reserve(requestKey: 'req_test_key_0002'),
        _throwsA<ConflictException>('This time is no longer available.'),
      );
      expect(env.repo.bookings.length, 1);
    });

    test('two concurrent attempts yield exactly one booking', () async {
      final Phase3Env env = Phase3Env();
      env.repo.delay = const Duration(milliseconds: 5);

      final List<Object> outcomes = await Future.wait<Object>(<Future<Object>>[
        env
            .reserve(requestKey: 'req_concurrent_0001')
            .then<Object>((WorkBookingModel b) => b)
            .catchError((Object e) => e),
        env
            .reserve(requestKey: 'req_concurrent_0002')
            .then<Object>((WorkBookingModel b) => b)
            .catchError((Object e) => e),
      ]);

      expect(outcomes.whereType<WorkBookingModel>().length, 1);
      expect(outcomes.whereType<ConflictException>().length, 1);
      expect(env.repo.bookings.length, 1);
    });

    test(
      'replays the stored response for the same request key and payload',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel first = await env.reserve(
          requestKey: 'req_idem_reserve_01',
        );
        final int entriesAfterFirst = env.repo.idempotencyEntryCount;

        final WorkBookingModel replay = await env.reserve(
          requestKey: 'req_idem_reserve_01',
        );

        expect(replay.id, first.id);
        expect(env.repo.bookings.length, 1);
        expect(env.repo.idempotencyEntryCount, entriesAfterFirst);
        expect(env.repo.notifications.length, 1);
      },
    );

    test('same request key with a different payload is a conflict', () async {
      final Phase3Env env = Phase3Env();
      await env.reserve(requestKey: 'req_idem_reserve_02');

      await expectLater(
        env.reserve(
          requestKey: 'req_idem_reserve_02',
          locality: 'Adyar, Chennai',
        ),
        _throwsA<ConflictException>(
          'This request key was already used with different booking details.',
        ),
      );
      expect(env.repo.bookings.length, 1);
    });

    test('rejects a stale quote total or policy version', () async {
      final Phase3Env stalePrice = Phase3Env();
      await expectLater(
        stalePrice.reserve(expectedTotalPaise: 45000),
        _throwsA<ConflictException>(
          'The price changed. Review the updated quote before reserving.',
        ),
      );
      expect(stalePrice.repo.bookings, isEmpty);
      expect(stalePrice.repo.isSlotReserved, isFalse);

      final Phase3Env stalePolicy = Phase3Env();
      await expectLater(
        stalePolicy.reserve(acceptedPolicyVersion: 'mvp-test-v0'),
        _throwsA<ConflictException>(
          'The booking policy changed. Review the updated quote before reserving.',
        ),
      );
      expect(stalePolicy.repo.bookings, isEmpty);
      expect(stalePolicy.repo.hasActiveReservationFor('b1'), isFalse);
    });

    test(
      'validates locality, address, contact, notes and request key',
      () async {
        final Phase3Env env = Phase3Env();

        await expectLater(
          env.reserve(locality: 'A'),
          _throwsA<ValidationFailureException>(
            'Enter a valid locality (2 to 120 characters).',
          ),
        );
        await expectLater(
          env.reserve(serviceAddress: 'abc'),
          _throwsA<ValidationFailureException>(
            'Enter the service address (5 to 500 characters).',
          ),
        );
        await expectLater(
          env.reserve(contactNumber: '1234567890'),
          _throwsA<ValidationFailureException>(
            'Enter a valid 10-digit Indian mobile number.',
          ),
        );
        await expectLater(
          env.reserve(taskNotes: 'x' * 1001),
          _throwsA<ValidationFailureException>(
            'Task notes cannot exceed 1000 characters.',
          ),
        );
        await expectLater(
          env.reserve(requestKey: 'short'),
          _throwsA<ValidationFailureException>(
            'A valid request key is required.',
          ),
        );
        expect(env.repo.bookings, isEmpty);
        expect(env.repo.isSlotReserved, isFalse);
      },
    );

    test('allows booking again once a hold has expired', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel first = await env.reserve(
        requestKey: 'req_expire_0001',
      );
      env.advance(const Duration(minutes: 16));

      final WorkBookingModel second = await env.reserve(
        requestKey: 'req_expire_0002',
      );

      expect(second.id, isNot(first.id));
      expect(
        (await env.repo.getBooking(first.id))!.status,
        WorkerBookingStatus.expired,
      );
      expect(env.repo.isSlotReserved, isTrue);
      expect(env.repo.hasActiveReservationFor(first.id), isFalse);
      expect(env.repo.hasActiveReservationFor(second.id), isTrue);
    });
  });

  group('test-gateway payment order and confirmation', () {
    test('creates a fake order and reuses the active attempt', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();

      final PaymentOrderModel first = await env.createOrder(
        booking.id,
        requestKey: 'req_order_key_0001',
      );

      expect(first.bookingId, booking.id);
      expect(first.purpose, PaymentPurpose.advance);
      expect(first.amountPaise, 10000);
      expect(first.currency, 'INR');
      expect(first.provider, 'fake');
      expect(first.testMode, isTrue);
      expect(first.gatewayKeyId, 'fake_test_key');
      expect(first.status, 'CREATED');
      expect(first.gatewayOrderId, startsWith('fake_order_'));
      expect(env.repo.attemptsFor(booking.id).length, 1);

      final PaymentOrderModel second = await env.createOrder(
        booking.id,
        requestKey: 'req_order_key_0002',
      );
      expect(second.attemptId, first.attemptId);
      expect(second.gatewayOrderId, first.gatewayOrderId);
      expect(env.repo.attemptsFor(booking.id).length, 1);
    });

    test(
      'successful advance capture moves the booking to awaiting worker',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await env.reserve();
        final PaymentOrderModel order = await env.createOrder(booking.id);

        final PaymentConfirmationResult result = await env.confirm(
          booking.id,
          order.attemptId,
        );

        expect(result.attemptStatus, 'CAPTURED');
        expect(result.purpose, PaymentPurpose.advance);
        expect(result.booking.status, WorkerBookingStatus.awaitingWorker);
        expect(result.booking.version, 2);
        expect(
          result.booking.acceptanceExpiresAt,
          env.clockNow.add(const Duration(minutes: 30)),
        );
        expect(result.booking.obligationFor('ADVANCE')!.status, 'CAPTURED');
        expect(result.booking.obligationFor('ADVANCE')!.capturedPaise, 10000);
        expect(result.booking.obligationFor('BALANCE')!.status, 'PENDING');
        expect(env.repo.isSlotReserved, isTrue);
        expect(env.repo.hasActiveReservationFor(booking.id), isTrue);

        final timeline = env.repo.timelineFor(booking.id);
        expect(timeline.last.reasonCode, 'ADVANCE_CAPTURED_FAKE');
        expect(timeline.last.actorType, 'gateway');
        expect(timeline.last.fromStatus, 'PENDING_ADVANCE');
        expect(timeline.last.toStatus, 'AWAITING_WORKER');
        expect(
          env.repo.notifications.map((FakeNotification n) => n.templateKey),
          containsAll(<String>['advance_received', 'new_booking_request']),
        );
      },
    );

    test(
      'repeated confirmation is idempotent and never double-captures',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await env.reserve();
        final PaymentOrderModel order = await env.createOrder(booking.id);
        final PaymentConfirmationResult first = await env.confirm(
          booking.id,
          order.attemptId,
          requestKey: 'req_confirm_repeat_01',
        );
        final int notificationsAfterFirst = env.repo.notifications.length;
        final int timelineAfterFirst = env.repo.timelineFor(booking.id).length;

        final PaymentConfirmationResult replay = await env.confirm(
          booking.id,
          order.attemptId,
          requestKey: 'req_confirm_repeat_01',
        );
        final PaymentConfirmationResult differentKey = await env.confirm(
          booking.id,
          order.attemptId,
          requestKey: 'req_confirm_repeat_02',
        );

        expect(replay.attemptStatus, 'CAPTURED');
        expect(replay.booking.version, first.booking.version);
        expect(differentKey.attemptStatus, 'CAPTURED');
        expect(differentKey.booking.version, first.booking.version);
        expect(env.repo.bookings.single.version, 2);
        expect(env.repo.notifications.length, notificationsAfterFirst);
        expect(env.repo.timelineFor(booking.id).length, timelineAfterFirst);
        expect(env.repo.idempotencyEntryCount, greaterThan(0));
      },
    );

    test(
      'pending outcome keeps the booking unpaid and reuses the attempt',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await env.reserve();
        final PaymentOrderModel order = await env.createOrder(booking.id);

        final PaymentConfirmationResult pending = await env.confirm(
          booking.id,
          order.attemptId,
          outcome: FakePaymentOutcome.pending,
        );

        expect(pending.attemptStatus, 'PENDING_VERIFICATION');
        expect(pending.booking.status, WorkerBookingStatus.pendingAdvance);
        expect(pending.booking.obligationFor('ADVANCE')!.status, 'PENDING');
        expect(env.repo.isSlotReserved, isTrue);

        final PaymentOrderModel reused = await env.createOrder(
          booking.id,
          requestKey: 'req_order_after_pending',
        );
        expect(reused.attemptId, order.attemptId);
        expect(reused.status, 'PENDING_VERIFICATION');
        expect(env.repo.attemptsFor(booking.id).length, 1);
      },
    );

    test('failure outcome marks the attempt failed and allows a new attempt', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();
      final PaymentOrderModel order = await env.createOrder(booking.id);

      final PaymentConfirmationResult failed = await env.confirm(
        booking.id,
        order.attemptId,
        outcome: FakePaymentOutcome.failure,
      );

      expect(failed.attemptStatus, 'FAILED');
      expect(failed.booking.status, WorkerBookingStatus.pendingAdvance);
      expect(env.repo.attemptsFor(booking.id).single.status, 'FAILED');

      await expectLater(
        env.confirm(
          booking.id,
          order.attemptId,
          requestKey: 'req_confirm_failed_again',
        ),
        _throwsA<ConflictException>(
          'This payment attempt is no longer active. Start a new test payment.',
        ),
      );

      final PaymentOrderModel fresh = await env.createOrder(
        booking.id,
        requestKey: 'req_order_after_failure',
      );
      expect(fresh.attemptId, isNot(order.attemptId));
      expect(fresh.status, 'CREATED');
      expect(env.repo.attemptsFor(booking.id).length, 2);
    });

    test(
      'capture after hold expiry is recorded as late and refunded',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await env.reserve();
        final PaymentOrderModel order = await env.createOrder(booking.id);
        env.advance(const Duration(minutes: 16));

        final PaymentConfirmationResult late = await env.confirm(
          booking.id,
          order.attemptId,
          requestKey: 'req_confirm_late_0001',
        );

        expect(late.attemptStatus, 'LATE_UNRECONCILED');
        expect(late.booking.status, WorkerBookingStatus.expired);
        expect(late.booking.statusReason, contains('expired'));
        expect(late.booking.obligationFor('ADVANCE')!.status, 'REFUND_PENDING');
        expect(late.booking.obligationFor('ADVANCE')!.capturedPaise, 10000);
        expect(late.booking.refunds.length, 1);
        expect(late.booking.refunds.single.amountPaise, 10000);
        expect(late.booking.refunds.single.reason, 'LATE_CAPTURE');
        expect(late.booking.refunds.single.status, 'REQUESTED');
        expect(env.repo.isSlotReserved, isFalse);
        expect(env.repo.hasActiveReservationFor(booking.id), isFalse);
        final timeline = env.repo.timelineFor(booking.id);
        expect(
          timeline.any(
            (entry) => entry.reasonCode == 'LATE_CAPTURE_UNRECONCILED',
          ),
          isTrue,
        );
        expect(
          env.repo.notifications.any(
            (n) => n.templateKey == 'late_capture_refund_requested',
          ),
          isTrue,
        );

        final PaymentConfirmationResult replay = await env.confirm(
          booking.id,
          order.attemptId,
          requestKey: 'req_confirm_late_0002',
        );
        expect(replay.attemptStatus, 'LATE_UNRECONCILED');
        expect(env.repo.refundsFor(booking.id).length, 1);
      },
    );

    test('only the customer can create orders or verify payments', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();
      final PaymentOrderModel order = await env.createOrder(booking.id);
      env.repo.currentUserId = kP3WorkerUserId;

      await expectLater(
        env.createOrder(booking.id, requestKey: 'req_worker_order_01'),
        _throwsA<PermissionDeniedException>(
          'Only the customer can pay for this booking.',
        ),
      );
      await expectLater(
        env.confirm(
          booking.id,
          order.attemptId,
          requestKey: 'req_worker_confirm_01',
        ),
        _throwsA<PermissionDeniedException>(
          'Only the customer can verify payment for this booking.',
        ),
      );
    });

    test('rejects advance orders when no hold is active', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();

      await expectLater(
        env.createOrder(booking.id, requestKey: 'req_advance_again_01'),
        _throwsA<ConflictException>(
          'The advance has already been received for this booking.',
        ),
      );
    });

    test('rejects balance orders before work confirmation', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();

      await expectLater(
        env.createOrder(
          booking.id,
          purpose: PaymentPurpose.balance,
          requestKey: 'req_balance_early_01',
        ),
        _throwsA<ConflictException>(
          'The remaining balance can only be paid after work confirmation.',
        ),
      );
    });
  });

  group('lifecycle transitions', () {
    test(
      'runs accept, start, mark done, confirm work and balance capture',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel created = await env.reserve();
        final PaymentOrderModel advanceOrder = await env.createOrder(
          created.id,
        );
        await env.confirm(created.id, advanceOrder.attemptId);

        // Worker sees a masked address before acceptance.
        env.repo.currentUserId = kP3WorkerUserId;
        final WorkBookingModel workerPreview = (await env.repo.getBooking(
          created.id,
        ))!;
        expect(workerPreview.status, WorkerBookingStatus.awaitingWorker);
        expect(workerPreview.privateDetailsVisible, isFalse);
        expect(workerPreview.serviceAddress, isNull);
        expect(workerPreview.contactNumber, isEmpty);
        expect(workerPreview.locality, kP3Locality);
        expect(workerPreview.nextActions, <BookingNextAction>[
          BookingNextAction.accept,
          BookingNextAction.reject,
        ]);

        final WorkBookingModel accepted = await env.act(
          bookingId: created.id,
          action: BookingEngineAction.accept,
          requestKey: 'req_lt_accept_0001',
          expectedVersion: 2,
        );
        expect(accepted.status, WorkerBookingStatus.confirmed);
        expect(accepted.version, 3);
        expect(accepted.privateDetailsVisible, isTrue);
        expect(accepted.serviceAddress, kP3Address);
        expect(accepted.contactNumber, kP3Contact);
        expect(accepted.nextActions, <BookingNextAction>[
          BookingNextAction.start,
          BookingNextAction.openDispute,
        ]);
        expect(
          env.repo.timelineFor(created.id).last.reasonCode,
          'WORKER_ACCEPTED',
        );

        final WorkBookingModel started = await env.act(
          bookingId: created.id,
          action: BookingEngineAction.start,
          requestKey: 'req_lt_start_0001',
          expectedVersion: 3,
        );
        expect(started.status, WorkerBookingStatus.inProgress);
        expect(started.nextActions, <BookingNextAction>[
          BookingNextAction.markWorkDone,
          BookingNextAction.openDispute,
        ]);

        final WorkBookingModel markedDone = await env.act(
          bookingId: created.id,
          action: BookingEngineAction.markWorkDone,
          requestKey: 'req_lt_done_0001',
          expectedVersion: 4,
        );
        expect(markedDone.status, WorkerBookingStatus.workDone);
        expect(markedDone.nextActions, <BookingNextAction>[
          BookingNextAction.openDispute,
        ]);

        env.repo.currentUserId = kP3CustomerId;
        final WorkBookingModel customerView = (await env.repo.getBooking(
          created.id,
        ))!;
        expect(customerView.nextActions, <BookingNextAction>[
          BookingNextAction.confirmWork,
          BookingNextAction.openDispute,
        ]);

        final WorkBookingModel balanceDue = await env.act(
          bookingId: created.id,
          action: BookingEngineAction.confirmWork,
          requestKey: 'req_lt_confirm_0001',
          expectedVersion: 5,
        );
        expect(balanceDue.status, WorkerBookingStatus.balanceDue);
        expect(balanceDue.version, 6);
        expect(balanceDue.completedAt, isNull);
        expect(balanceDue.nextActions, <BookingNextAction>[
          BookingNextAction.payBalance,
          BookingNextAction.openDispute,
        ]);
        expect(
          env.repo.notifications.map((FakeNotification n) => n.templateKey),
          containsAll(<String>['balance_due', 'work_confirmed']),
        );

        final PaymentOrderModel balanceOrder = await env.createOrder(
          created.id,
          purpose: PaymentPurpose.balance,
          requestKey: 'req_lt_balance_order',
        );
        expect(balanceOrder.amountPaise, 40000);
        final PaymentConfirmationResult paid = await env.confirm(
          created.id,
          balanceOrder.attemptId,
          requestKey: 'req_lt_balance_confirm',
        );
        expect(paid.attemptStatus, 'CAPTURED');
        expect(paid.booking.status, WorkerBookingStatus.completed);
        expect(paid.booking.completedAt, env.clockNow);
        expect(paid.booking.version, 7);
        expect(paid.booking.obligationFor('BALANCE')!.status, 'CAPTURED');
        expect(paid.booking.nextActions, isEmpty);
        expect(env.repo.isSlotReserved, isFalse);
        expect(env.repo.hasActiveReservationFor(created.id), isFalse);
        expect(
          env.repo.timelineFor(created.id).last.reasonCode,
          'BALANCE_CAPTURED_FAKE',
        );
        expect(env.repo.timelineFor(created.id).last.actorType, 'gateway');
      },
    );

    test(
      'reservation stays active through the confirmed booking until completion',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await env.reserveAndPayAdvance();
        env.repo.currentUserId = kP3WorkerUserId;
        await env.act(
          bookingId: booking.id,
          action: BookingEngineAction.accept,
          requestKey: 'req_reserve_accept_01',
        );
        expect(env.repo.hasActiveReservationFor(booking.id), isTrue);
        expect(env.repo.isSlotReserved, isTrue);

        // Even after the nominal hold window, a confirmed booking's reservation
        // is no longer released by the 15-minute hold sweep.
        env.advance(const Duration(minutes: 20));
        expect(await env.repo.expireDueBookings(), 0);
        expect(env.repo.hasActiveReservationFor(booking.id), isTrue);
        expect(env.repo.isSlotReserved, isTrue);
      },
    );

    test('start is rejected once the slot has ended', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_start_ended_accept',
      );
      env.clockNow = env.slotEnd.add(const Duration(minutes: 1));

      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.start,
          requestKey: 'req_start_ended_0001',
        ),
        _throwsA<ValidationFailureException>(
          'The booked time slot has already ended.',
        ),
      );
      expect(env.repo.bookings.single.status, WorkerBookingStatus.confirmed);
    });

    test('role and status guards reject invalid actions', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();

      // Customer cannot accept.
      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.accept,
          requestKey: 'req_guard_customer_accept',
        ),
        _throwsA<PermissionDeniedException>(
          'Only the assigned worker can accept this booking.',
        ),
      );
      // Worker cannot accept before the advance is captured.
      env.repo.currentUserId = kP3WorkerUserId;
      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.accept,
          requestKey: 'req_guard_worker_early',
        ),
        _throwsA<ValidationFailureException>(
          'Only a paid request awaiting worker acceptance can be accepted.',
        ),
      );

      // Customer captures the advance, then tries to start the work.
      env.repo.currentUserId = kP3CustomerId;
      final PaymentOrderModel order = await env.createOrder(
        booking.id,
        requestKey: 'req_guard_order_0001',
      );
      await env.confirm(
        booking.id,
        order.attemptId,
        requestKey: 'req_guard_confirm_01',
      );
      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.start,
          requestKey: 'req_guard_customer_start',
        ),
        _throwsA<PermissionDeniedException>(
          'Only the assigned worker can start this booking.',
        ),
      );

      // Non-participant gets a role error.
      env.repo.currentUserId = 'stranger';
      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.cancel,
          requestKey: 'req_guard_stranger_01',
        ),
        _throwsA<PermissionDeniedException>(
          'You are not allowed to act on this booking.',
        ),
      );
      env.repo.currentUserId = kP3CustomerId;
      expect(
        (await env.repo.getBooking(booking.id))!.status,
        WorkerBookingStatus.awaitingWorker,
      );
    });

    test('open dispute is blocked for pending-advance bookings', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();

      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.openDispute,
          reason: 'The worker did not show up.',
          disputeCategory: DisputeCategory.noShow,
          requestKey: 'req_dispute_early_01',
        ),
        _throwsA<ValidationFailureException>(
          'A dispute cannot be opened for this booking status.',
        ),
      );
    });

    test('expected version mismatch and idempotent action replay', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;

      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.accept,
          requestKey: 'req_stale_version_01',
          expectedVersion: 1,
        ),
        _throwsA<ConflictException>(
          'This booking changed. Refresh and try again.',
        ),
      );

      final WorkBookingModel accepted = await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_action_replay_01',
        expectedVersion: 2,
      );
      final int timelineCount = env.repo.timelineFor(booking.id).length;
      final WorkBookingModel replay = await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_action_replay_01',
        expectedVersion: 2,
      );

      expect(replay.version, accepted.version);
      expect(env.repo.timelineFor(booking.id).length, timelineCount);
      expect(env.repo.bookings.single.version, 3);

      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.accept,
          reason: 'Different payload',
          requestKey: 'req_action_replay_01',
          expectedVersion: 2,
        ),
        _throwsA<ConflictException>(
          'This request key was already used with different action details.',
        ),
      );
    });

    test('legacy bookings reject Phase 3 actions and payments', () async {
      final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
        bookings: <WorkBookingModel>[fakeBooking()],
      );
      await expectLater(
        repo.performPhase3BookingAction(
          bookingId: 'b1',
          action: BookingEngineAction.cancel,
          requestKey: 'req_legacy_action_01',
        ),
        _throwsA<ValidationFailureException>(
          'This action is only available for advance-paid Work Hire bookings.',
        ),
      );
      await expectLater(
        repo.createPaymentOrder(
          bookingId: 'b1',
          purpose: PaymentPurpose.advance,
          requestKey: 'req_legacy_payment_01',
        ),
        _throwsA<ValidationFailureException>(
          'Online advance payment is not available for this booking.',
        ),
      );
    });
  });

  group('cancellation, rejection and refunds', () {
    test('worker rejection requires a reason and requests an advance refund', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;

      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.reject,
          reason: ' no ',
          requestKey: 'req_reject_short_01',
        ),
        _throwsA<ValidationFailureException>(
          'Enter a reason for rejecting this request (at least 3 characters).',
        ),
      );

      final WorkBookingModel rejected = await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.reject,
        reason: 'Already booked at this time.',
        requestKey: 'req_reject_ok_0001',
      );

      expect(rejected.status, WorkerBookingStatus.cancelled);
      expect(rejected.statusReason, 'Already booked at this time.');
      expect(rejected.nextActions, isEmpty);
      expect(rejected.obligationFor('ADVANCE')!.status, 'REFUND_PENDING');
      expect(rejected.refunds.length, 1);
      expect(rejected.refunds.single.amountPaise, 10000);
      expect(rejected.refunds.single.reason, 'WORKER_REJECTED');
      expect(rejected.refunds.single.status, 'REQUESTED');
      expect(env.repo.isSlotReserved, isFalse);
      expect(env.repo.hasActiveReservationFor(booking.id), isFalse);
      expect(
        env.repo.timelineFor(booking.id).last.reasonCode,
        'WORKER_REJECTED',
      );
    });

    test(
      'customer cancel before payment needs no reason and no refund',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await env.reserve();

        final WorkBookingModel cancelled = await env.act(
          bookingId: booking.id,
          action: BookingEngineAction.cancel,
          requestKey: 'req_cancel_unpaid_01',
        );

        expect(cancelled.status, WorkerBookingStatus.cancelled);
        expect(cancelled.statusReason, 'Cancelled by customer.');
        expect(cancelled.refunds, isEmpty);
        expect(cancelled.obligationFor('ADVANCE')!.status, 'PENDING');
        expect(env.repo.isSlotReserved, isFalse);
        expect(env.repo.refundsFor(booking.id), isEmpty);
      },
    );

    test(
      'customer cancel after advance capture requests a full refund',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await env.reserveAndPayAdvance();
        env.repo.currentUserId = kP3WorkerUserId;
        final WorkBookingModel confirmed = await env.act(
          bookingId: booking.id,
          action: BookingEngineAction.accept,
          requestKey: 'req_cancel_confirm_01',
        );
        expect(confirmed.status, WorkerBookingStatus.confirmed);

        env.repo.currentUserId = kP3CustomerId;
        final WorkBookingModel cancelled = await env.act(
          bookingId: booking.id,
          action: BookingEngineAction.cancel,
          reason: 'Plans changed',
          requestKey: 'req_cancel_paid_0001',
        );

        expect(cancelled.status, WorkerBookingStatus.cancelled);
        expect(cancelled.statusReason, 'Plans changed');
        expect(cancelled.refunds.single.amountPaise, 10000);
        expect(cancelled.refunds.single.reason, 'CUSTOMER_CANCELLED');
        expect(cancelled.obligationFor('ADVANCE')!.status, 'REFUND_PENDING');
        expect(env.repo.isSlotReserved, isFalse);
      },
    );

    test('worker can cancel a confirmed booking with a reason and refund', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_worker_cancel_accept',
      );

      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.cancel,
          reason: 'x',
          requestKey: 'req_worker_cancel_short',
        ),
        _throwsA<ValidationFailureException>(
          'Enter a reason for cancelling this booking (at least 3 characters).',
        ),
      );

      final WorkBookingModel cancelled = await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.cancel,
        reason: 'Unable to reach the location',
        requestKey: 'req_worker_cancel_0001',
      );
      expect(cancelled.status, WorkerBookingStatus.cancelled);
      expect(cancelled.refunds.single.reason, 'WORKER_CANCELLED');
      expect(cancelled.refunds.single.amountPaise, 10000);
    });

    test('cancellation is blocked once work has started', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_inprog_accept_001',
      );
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.start,
        requestKey: 'req_inprog_start_0001',
      );

      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.cancel,
          reason: 'Too late now',
          requestKey: 'req_inprog_cancel_001',
        ),
        _throwsA<ValidationFailureException>(
          'This booking can no longer be cancelled. Open a dispute for support.',
        ),
      );

      env.repo.currentUserId = kP3CustomerId;
      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.cancel,
          requestKey: 'req_inprog_cancel_cust',
        ),
        _throwsA<ValidationFailureException>(
          'This booking can no longer be cancelled. Open a dispute for support.',
        ),
      );
      expect(
        (await env.repo.getBooking(booking.id))!.status,
        WorkerBookingStatus.inProgress,
      );
    });
  });

  group('expiry', () {
    test('hold expiry expires the booking and releases the slot', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();
      env.advance(const Duration(minutes: 15));

      expect(await env.repo.expireDueBookings(), 1);

      final WorkBookingModel expired = (await env.repo.getBooking(booking.id))!;
      expect(expired.status, WorkerBookingStatus.expired);
      expect(expired.statusReason, contains('expired'));
      expect(expired.nextActions, isEmpty);
      expect(expired.obligationFor('ADVANCE')!.status, 'PENDING');
      expect(expired.refunds, isEmpty);
      expect(env.repo.isSlotReserved, isFalse);
      expect(env.repo.hasActiveReservationFor(booking.id), isFalse);
      expect(
        env.repo.timelineFor(booking.id).last.reasonCode,
        'ADVANCE_HOLD_EXPIRED',
      );
      expect(await env.repo.expireDueBookings(), 0);
    });

    test(
      'acceptance timeout cancels the booking and refunds the advance',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await env.reserveAndPayAdvance();
        env.advance(const Duration(minutes: 30));

        expect(await env.repo.expireDueBookings(), 1);

        final WorkBookingModel expired = (await env.repo.getBooking(
          booking.id,
        ))!;
        expect(expired.status, WorkerBookingStatus.cancelled);
        expect(
          expired.statusReason,
          'The worker did not accept before the acceptance deadline.',
        );
        expect(expired.obligationFor('ADVANCE')!.status, 'REFUND_PENDING');
        expect(expired.refunds.single.amountPaise, 10000);
        expect(expired.refunds.single.reason, 'WORKER_ACCEPTANCE_TIMEOUT');
        expect(env.repo.isSlotReserved, isFalse);
        expect(
          env.repo.timelineFor(booking.id).last.reasonCode,
          'WORKER_ACCEPTANCE_TIMEOUT',
        );
      },
    );

    test('getBooking sweeps an overdue hold before returning', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();
      env.advance(const Duration(minutes: 15));

      final WorkBookingModel fetched = (await env.repo.getBooking(booking.id))!;
      expect(fetched.status, WorkerBookingStatus.expired);
      expect(env.repo.isSlotReserved, isFalse);
    });
  });

  group('disputes', () {
    test('opens a dispute with category, reason and timeline entry', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_dispute_accept_01',
      );

      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.openDispute,
          reason: 'bad',
          disputeCategory: DisputeCategory.quality,
          requestKey: 'req_dispute_short_01',
        ),
        _throwsA<ValidationFailureException>(
          'Describe the issue (at least 5 characters).',
        ),
      );

      env.repo.currentUserId = kP3CustomerId;
      final WorkBookingModel disputed = await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.openDispute,
        reason: 'The switchboard is still sparking after the visit.',
        disputeCategory: DisputeCategory.quality,
        requestKey: 'req_dispute_ok_0001',
      );

      expect(disputed.status, WorkerBookingStatus.disputed);
      expect(disputed.dispute, isNotNull);
      expect(disputed.dispute!.status, 'OPEN');
      expect(disputed.dispute!.category, 'QUALITY');
      expect(disputed.dispute!.previousStatus, 'CONFIRMED');
      expect(
        disputed.dispute!.details,
        'The switchboard is still sparking after the visit.',
      );
      expect(disputed.nextActions, isEmpty);
      expect(
        env.repo.timelineFor(booking.id).last.reasonCode,
        'DISPUTE_OPENED',
      );
      expect(
        env.repo.notifications.map((FakeNotification n) => n.templateKey),
        contains('dispute_opened'),
      );

      await expectLater(
        env.act(
          bookingId: booking.id,
          action: BookingEngineAction.openDispute,
          reason: 'Opening a second dispute.',
          requestKey: 'req_dispute_dup_0001',
        ),
        _throwsA<ConflictException>(
          'A dispute is already open for this booking.',
        ),
      );
    });

    test(
      'admin CANCEL resolution cancels the booking and requests refund',
      () async {
        final Phase3Env env = Phase3Env();
        final WorkBookingModel booking = await env.reserveAndPayAdvance();
        env.repo.currentUserId = kP3WorkerUserId;
        await env.act(
          bookingId: booking.id,
          action: BookingEngineAction.accept,
          requestKey: 'req_disp_cancel_accept',
        );
        env.repo.currentUserId = kP3CustomerId;
        final WorkBookingModel disputed = await env.act(
          bookingId: booking.id,
          action: BookingEngineAction.openDispute,
          reason: 'Worker asked to reschedule after confirming.',
          disputeCategory: DisputeCategory.cancellation,
          requestKey: 'req_disp_cancel_open',
        );
        final String disputeId = disputed.dispute!.id;

        // Non-admin is rejected.
        await expectLater(
          env.repo.resolveDispute(
            disputeId: disputeId,
            outcome: DisputeResolutionOutcome.cancel,
            resolution: 'Cancelled by support after review.',
          ),
          _throwsA<PermissionDeniedException>(
            'Only an administrator can resolve disputes.',
          ),
        );

        env.repo.currentUserId = 'admin_user';
        env.repo.isAdmin = true;

        final WorkBookingModel cancelled = await env.repo.resolveDispute(
          disputeId: disputeId,
          outcome: DisputeResolutionOutcome.cancel,
          resolution: 'Cancelled by support after review.',
        );

        expect(cancelled.status, WorkerBookingStatus.cancelled);
        expect(cancelled.statusReason, 'Cancelled by support after review.');
        expect(cancelled.dispute!.status, 'RESOLVED');
        expect(
          cancelled.dispute!.resolution,
          'Cancelled by support after review.',
        );
        expect(cancelled.obligationFor('ADVANCE')!.status, 'REFUND_PENDING');
        expect(cancelled.refunds.single.amountPaise, 10000);
        expect(cancelled.refunds.single.reason, 'DISPUTE_RESOLVED_CANCELLED');
        expect(env.repo.isSlotReserved, isFalse);
        final timeline = env.repo.timelineFor(booking.id);
        expect(
          timeline.any((e) => e.reasonCode == 'DISPUTE_RESOLVED_CANCELLED'),
          isTrue,
        );
        expect(timeline.last.reasonCode, 'DISPUTE_RESOLVED');
        expect(env.repo.lastResolveOutcome, DisputeResolutionOutcome.cancel);
        expect(
          env.repo.notifications.map((FakeNotification n) => n.templateKey),
          containsAll(<String>['dispute_resolved', 'dispute_resolved_worker']),
        );
      },
    );

    test(
      'admin resolution requires the admin flag and valid resolution note',
      () async {
        final Phase3Env env = Phase3Env(isAdmin: true);
        env.repo.currentUserId = kP3CustomerId;
        final WorkBookingModel booking = await env.reserveAndPayAdvance();
        env.repo.currentUserId = kP3WorkerUserId;
        await env.act(
          bookingId: booking.id,
          action: BookingEngineAction.accept,
          requestKey: 'req_admin_accept_0001',
        );
        env.repo.currentUserId = kP3CustomerId;
        final WorkBookingModel disputed = await env.act(
          bookingId: booking.id,
          action: BookingEngineAction.openDispute,
          reason: 'Worker did not complete the agreed work.',
          disputeCategory: DisputeCategory.quality,
          requestKey: 'req_admin_open_00001',
        );
        final String disputeId = disputed.dispute!.id;

        await expectLater(
          env.repo.resolveDispute(
            disputeId: disputeId,
            outcome: DisputeResolutionOutcome.cancel,
            resolution: 'no',
          ),
          _throwsA<ValidationFailureException>(
            'Enter a resolution note (at least 5 characters).',
          ),
        );
        await expectLater(
          env.repo.resolveDispute(
            disputeId: 'missing',
            outcome: DisputeResolutionOutcome.cancel,
            resolution: 'Cancelled by support after review.',
          ),
          _throwsA<NotFoundException>('Dispute not found.'),
        );

        final WorkBookingModel cancelled = await env.repo.resolveDispute(
          disputeId: disputeId,
          outcome: DisputeResolutionOutcome.cancel,
          resolution: 'Cancelled by support after review.',
        );

        expect(cancelled.status, WorkerBookingStatus.cancelled);
        expect(cancelled.statusReason, 'Cancelled by support after review.');
        expect(cancelled.dispute!.status, 'RESOLVED');
        expect(
          cancelled.dispute!.resolution,
          'Cancelled by support after review.',
        );
        expect(cancelled.dispute!.resolvedAt, env.clockNow);
        expect(cancelled.obligationFor('ADVANCE')!.status, 'REFUND_PENDING');
        expect(cancelled.refunds.single.amountPaise, 10000);
        expect(cancelled.refunds.single.reason, 'DISPUTE_RESOLVED_CANCELLED');
        expect(env.repo.isSlotReserved, isFalse);
        final timeline = env.repo.timelineFor(booking.id);
        expect(
          timeline.any((e) => e.reasonCode == 'DISPUTE_RESOLVED_CANCELLED'),
          isTrue,
        );
        expect(timeline.last.reasonCode, 'DISPUTE_RESOLVED');
        expect(timeline.last.toStatus, 'DISPUTED');
        expect(env.repo.lastResolveOutcome, DisputeResolutionOutcome.cancel);
        expect(
          env.repo.notifications.map((FakeNotification n) => n.templateKey),
          containsAll(<String>['dispute_resolved', 'dispute_resolved_worker']),
        );

        await expectLater(
          env.repo.resolveDispute(
            disputeId: disputeId,
            outcome: DisputeResolutionOutcome.cancel,
            resolution: 'Trying to resolve twice.',
          ),
          _throwsA<ConflictException>(
            'This dispute has already been resolved.',
          ),
        );
      },
    );

    test(
      'admin COMPLETE resolution requires balance captured or absent',
      () async {
        // A 1-paise service has a zero balance (advance is capped at total), so
        // there is no BALANCE obligation to block completion.
        final Phase3Env env = Phase3Env(isAdmin: true, pricePaise: 1);
        final WorkBookingModel booking = await env.reserveAndPayAdvance(
          expectedTotalPaise: 1,
        );
        expect(booking.balanceAmountPaise, 0);
        expect(booking.obligationFor('BALANCE'), isNull);

        env.repo.currentUserId = kP3WorkerUserId;
        await env.act(
          bookingId: booking.id,
          action: BookingEngineAction.accept,
          requestKey: 'req_complete_accept_1',
        );
        await env.act(
          bookingId: booking.id,
          action: BookingEngineAction.start,
          requestKey: 'req_complete_start_01',
        );
        await env.act(
          bookingId: booking.id,
          action: BookingEngineAction.markWorkDone,
          requestKey: 'req_complete_done_001',
        );
        final WorkBookingModel disputed = await env.act(
          bookingId: booking.id,
          action: BookingEngineAction.openDispute,
          reason: 'Customer disputed the quality of the work.',
          disputeCategory: DisputeCategory.quality,
          requestKey: 'req_complete_open_001',
        );

        final WorkBookingModel completed = await env.repo.resolveDispute(
          disputeId: disputed.dispute!.id,
          outcome: DisputeResolutionOutcome.complete,
          resolution: 'Support reviewed the evidence and closed the booking.',
        );

        expect(completed.status, WorkerBookingStatus.completed);
        expect(completed.completedAt, env.clockNow);
        expect(completed.dispute!.status, 'RESOLVED');
        expect(env.repo.isSlotReserved, isFalse);
        final timeline = env.repo.timelineFor(booking.id);
        expect(
          timeline.any((e) => e.reasonCode == 'DISPUTE_RESOLVED_COMPLETED'),
          isTrue,
        );
        expect(timeline.last.reasonCode, 'DISPUTE_RESOLVED');
      },
    );

    test('admin COMPLETE is rejected while a balance obligation is pending', () async {
      final Phase3Env env = Phase3Env(isAdmin: true);
      final WorkBookingModel booking = await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.accept,
        requestKey: 'req_bal_pending_accept',
      );
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.start,
        requestKey: 'req_bal_pending_start',
      );
      await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.markWorkDone,
        requestKey: 'req_bal_pending_done',
      );
      final WorkBookingModel disputed = await env.act(
        bookingId: booking.id,
        action: BookingEngineAction.openDispute,
        reason: 'Customer says the work is incomplete.',
        disputeCategory: DisputeCategory.quality,
        requestKey: 'req_bal_pending_open',
      );

      await expectLater(
        env.repo.resolveDispute(
          disputeId: disputed.dispute!.id,
          outcome: DisputeResolutionOutcome.complete,
          resolution: 'Completing without the balance paid.',
        ),
        _throwsA<ConflictException>(
          'The remaining balance must be captured or waived before completing.',
        ),
      );
      expect(
        (await env.repo.getBooking(booking.id))!.status,
        WorkerBookingStatus.disputed,
      );
    });
  });

  group('lists and projections', () {
    test('listMyBookings projects Phase 3 rows without legacy payment auto-creation', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserveAndPayAdvance();

      final items = await env.repo.listMyBookings();
      expect(items.single.booking.id, booking.id);
      expect(items.single.booking.isPhase3, isTrue);
      expect(items.single.payment, isNull);
      expect(env.repo.payments, isEmpty);

      final WorkBookingModel projected = items.single.booking;
      expect(projected.privateDetailsVisible, isTrue);
      expect(projected.serviceAddress, kP3Address);
      expect(projected.contactNumber, kP3Contact);
      expect(projected.nextActions, <BookingNextAction>[
        BookingNextAction.cancel,
      ]);
    });

    test('worker list projects masked details before acceptance', () async {
      final Phase3Env env = Phase3Env();
      await env.reserveAndPayAdvance();
      env.repo.currentUserId = kP3WorkerUserId;

      final items = await env.repo.listMyWorkRequests();
      expect(items.single.booking.isPhase3, isTrue);
      expect(items.single.booking.privateDetailsVisible, isFalse);
      expect(items.single.booking.serviceAddress, isNull);
      expect(items.single.booking.contactNumber, isEmpty);
      expect(items.single.booking.nextActions, <BookingNextAction>[
        BookingNextAction.accept,
        BookingNextAction.reject,
      ]);
    });

    test('non-participants cannot load a Phase 3 booking', () async {
      final Phase3Env env = Phase3Env();
      final WorkBookingModel booking = await env.reserve();
      env.repo.currentUserId = 'stranger';
      expect(await env.repo.getBooking(booking.id), isNull);
    });
  });
}

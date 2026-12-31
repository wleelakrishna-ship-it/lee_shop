import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/errors/app_exception.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/format/money.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/loading_view.dart';
import '../../../../core/widgets/price_text.dart';
import '../../data/models/work_booking_engine_models.dart';
import '../../data/models/work_booking_model.dart';
import '../../data/models/work_payment_engine_models.dart';
import '../../data/payment_gateway.dart';
import '../../data/repositories/worker_hiring_repository.dart';
import '../../domain/booking_engine_action.dart';
import '../../domain/booking_time.dart';
import '../../domain/work_booking_engine_input.dart';
import '../../domain/worker_booking_status.dart';
import '../providers/worker_hiring_providers.dart';

/// Phase 3 advance/balance checkout using the TEST-ONLY fake gateway.
///
/// The screen creates or reuses a local fake payment attempt through
/// `work_hire_create_payment_order`, asks the injected [WorkPaymentGateway]
/// for a simulated result and then submits that result to
/// `work_hire_confirm_fake_payment`. The gateway callback is never treated as
/// proof of capture: only the server response (or server refresh) decides
/// whether the booking is paid, pending verification, failed, late-captured or
/// no longer eligible.
class AdvanceCheckoutScreen extends ConsumerStatefulWidget {
  const AdvanceCheckoutScreen({
    super.key,
    required this.bookingId,
    required this.purpose,
  });

  final String bookingId;
  final PaymentPurpose purpose;

  @override
  ConsumerState<AdvanceCheckoutScreen> createState() =>
      _AdvanceCheckoutScreenState();
}

class _AdvanceCheckoutScreenState extends ConsumerState<AdvanceCheckoutScreen>
    with WidgetsBindingObserver {
  bool _initializing = true;
  AppException? _loadError;
  String? _unavailableMessage;
  WorkBookingModel? _booking;
  PaymentOrderModel? _order;
  String? _orderKey;
  String? _orderError;
  String? _paymentError;
  String? _statusNote;
  PaymentConfirmationResult? _result;
  WorkBookingModel? _reconciledBooking;
  bool _creatingOrder = false;
  bool _confirming = false;
  FakePaymentOutcome _simulatedOutcome = FakePaymentOutcome.success;
  final Map<String, String> _confirmKeys = <String, String>{};
  bool _providerCheckoutActive = false;
  WorkPaymentGateway? _activeGateway;

  bool get _busy => _creatingOrder || _confirming;
  bool _gatewayIsFake() => ref.read(workPaymentGatewayProvider).isFake;
  bool get _isCaptured =>
      _result?.isCaptured == true || _reconciledBooking != null;
  bool get _isLate => _result?.isLateUnreconciled == true;
  bool get _isPending =>
      _result?.isPending == true ||
      (_result == null && (_order?.isPending ?? false));
  bool get _isReconciliation =>
      _result?.isReconciliationRequired == true ||
      (_result == null && _order?.isReconciliationRequired == true);
  bool get _showPayControls =>
      !_isCaptured && !_isLate && !_isPending && !_isReconciliation;

  String get _title =>
      widget.purpose == PaymentPurpose.advance ? 'Pay advance' : 'Pay balance';

  WorkBookingModel? get _displayBooking =>
      _reconciledBooking ?? _result?.booking ?? _booking;

  int get _amountPaise {
    final PaymentOrderModel? order = _order;
    if (order != null) return order.amountPaise;
    final WorkBookingModel? booking = _displayBooking;
    if (booking != null) {
      final BookingObligationModel? obligation = booking.obligationFor(
        widget.purpose.wireValue,
      );
      if (obligation != null) return obligation.requiredPaise;
      return widget.purpose == PaymentPurpose.advance
          ? booking.advanceAmountPaise
          : booking.balanceAmountPaise;
    }
    return 0;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future<void>.microtask(_start);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A provider checkout resumed after backgrounding may have lost its
    // callback. Resolve the pending launch as "result unknown" so the screen
    // asks the server to reconcile before offering any retry.
    if (state == AppLifecycleState.resumed && _providerCheckoutActive) {
      _activeGateway?.cancelPendingCheckout();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_providerCheckoutActive) {
      _activeGateway?.cancelPendingCheckout();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AdvanceCheckoutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookingId != widget.bookingId ||
        oldWidget.purpose != widget.purpose) {
      Future<void>.microtask(_start);
    }
  }

  Future<WorkBookingModel?> _fetchBookingOrThrow() {
    ref.invalidate(workBookingProvider(widget.bookingId));
    return ref.read(workBookingProvider(widget.bookingId).future);
  }

  String? _eligibilityMessage(WorkBookingModel booking) {
    if (!booking.isPhase3) {
      return 'Online payment is not available for this booking.';
    }
    if (widget.purpose == PaymentPurpose.advance) {
      switch (booking.status) {
        case WorkerBookingStatus.pendingAdvance:
          return null;
        case WorkerBookingStatus.awaitingWorker:
        case WorkerBookingStatus.confirmed:
        case WorkerBookingStatus.inProgress:
        case WorkerBookingStatus.workDone:
        case WorkerBookingStatus.balanceDue:
        case WorkerBookingStatus.completed:
        case WorkerBookingStatus.disputed:
          return 'The advance has already been received for this booking.';
        default:
          return 'The advance hold is no longer active. Reserve the slot again.';
      }
    }
    switch (booking.status) {
      case WorkerBookingStatus.balanceDue:
        return null;
      case WorkerBookingStatus.completed:
        return 'The remaining balance has already been paid for this booking.';
      default:
        return 'The remaining balance can only be paid after work confirmation.';
    }
  }

  bool _paidForPurpose(WorkBookingModel booking) {
    if (widget.purpose == PaymentPurpose.advance) {
      return const <WorkerBookingStatus>{
        WorkerBookingStatus.awaitingWorker,
        WorkerBookingStatus.confirmed,
        WorkerBookingStatus.inProgress,
        WorkerBookingStatus.workDone,
        WorkerBookingStatus.balanceDue,
        WorkerBookingStatus.completed,
        WorkerBookingStatus.disputed,
      }.contains(booking.status);
    }
    return booking.status == WorkerBookingStatus.completed;
  }

  Future<void> _start() async {
    if (!mounted) return;
    setState(() {
      _initializing = true;
      _loadError = null;
      _unavailableMessage = null;
      _order = null;
      _orderKey = null;
      _orderError = null;
      _paymentError = null;
      _statusNote = null;
      _result = null;
      _reconciledBooking = null;
      _confirmKeys.clear();
    });
    WorkBookingModel? booking;
    try {
      booking = await _fetchBookingOrThrow();
    } catch (error, stackTrace) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _loadError = mapError(error, stackTrace: stackTrace);
      });
      return;
    }
    if (!mounted) return;
    if (booking == null) {
      setState(() {
        _initializing = false;
        _unavailableMessage =
            'This booking does not exist or you do not have access to it.';
      });
      return;
    }
    _booking = booking;
    final String? unavailable = _eligibilityMessage(booking);
    if (unavailable != null) {
      setState(() {
        _initializing = false;
        _unavailableMessage = unavailable;
      });
      return;
    }
    // Phase 4 recovery: after an app restart/recreation, reconcile any
    // unresolved provider attempt before offering a new payment.
    if (!_gatewayIsFake()) {
      final BookingAttemptModel? unresolved = _latestUnresolvedProviderAttempt(
        booking,
      );
      if (unresolved != null) {
        final PaymentOrderModel existing = PaymentOrderModel(
          attemptId: unresolved.id,
          bookingId: booking.id,
          purpose: widget.purpose,
          gatewayOrderId: unresolved.providerOrderId ?? '',
          gatewayKeyId: '',
          amountPaise: unresolved.amountPaise,
          currency: unresolved.currency,
          status: unresolved.status,
          provider: unresolved.provider,
          testMode: true,
          bookingStatus: booking.status.dbValue,
        );
        setState(() {
          _initializing = false;
          _order = existing;
        });
        await _reconcileProvider(existing);
        return;
      }
    }
    setState(() {
      _initializing = false;
    });
    await _createOrder(freshKey: false);
  }

  BookingAttemptModel? _latestUnresolvedProviderAttempt(
    WorkBookingModel booking,
  ) {
    for (int i = booking.attempts.length - 1; i >= 0; i--) {
      final BookingAttemptModel attempt = booking.attempts[i];
      if (attempt.provider == 'razorpay' &&
          attempt.purpose == widget.purpose.wireValue &&
          const <String>{
            'PENDING',
            'PENDING_VERIFICATION',
            'AUTHORIZED',
            'RECONCILIATION_REQUIRED',
          }.contains(attempt.status)) {
        return attempt;
      }
    }
    return null;
  }

  Future<bool> _createOrder({required bool freshKey}) async {
    if (_creatingOrder) return false;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      setState(() {
        _orderError = 'Supabase is not configured for this build.';
      });
      return false;
    }
    final String key = freshKey || _orderKey == null
        ? generateRequestKey()
        : _orderKey!;
    _orderKey = key;
    setState(() {
      _creatingOrder = true;
      _orderError = null;
    });
    final WorkPaymentOrderController orderController = ref.read(
      workPaymentOrderControllerProvider.notifier,
    );
    final bool fakeGateway = _gatewayIsFake();
    final PaymentOrderModel? order = fakeGateway
        ? await orderController.createOrder(
            bookingId: widget.bookingId,
            purpose: widget.purpose,
            requestKey: key,
          )
        : await orderController.createGatewayOrder(
            bookingId: widget.bookingId,
            purpose: widget.purpose,
            requestKey: key,
          );
    if (!mounted) return false;
    if (order != null) {
      setState(() {
        _creatingOrder = false;
        _order = order;
        _orderKey = null;
        _result = null;
        _reconciledBooking = null;
        _statusNote = null;
        _paymentError = null;
      });
      return true;
    }
    final Object? error = ref.read(workPaymentOrderControllerProvider).error;
    final AppException mapped = mapError(error ?? const UnexpectedException());
    if (mapped is ConflictException) {
      _orderKey = null;
      WorkBookingModel? fresh;
      try {
        fresh = await _fetchBookingOrThrow();
      } catch (_) {
        fresh = null;
      }
      if (!mounted) return false;
      if (fresh != null && _paidForPurpose(fresh)) {
        _booking = fresh;
        setState(() {
          _creatingOrder = false;
          _order = null;
          _orderKey = null;
          _result = null;
          _reconciledBooking = fresh;
          _orderError = null;
          _statusNote = null;
          _paymentError = null;
        });
        return false;
      }
      final String? unavailable = fresh == null
          ? 'This booking does not exist or you do not have access to it.'
          : _eligibilityMessage(fresh);
      if (unavailable != null) {
        if (fresh != null) _booking = fresh;
        setState(() {
          _creatingOrder = false;
          _order = null;
          _orderKey = null;
          _unavailableMessage = unavailable;
          _orderError = null;
        });
        return false;
      }
      setState(() {
        _creatingOrder = false;
        _orderError = mapped.userMessage;
      });
      return false;
    }
    // Keep _orderKey so retrying the same order request stays idempotent.
    setState(() {
      _creatingOrder = false;
      _orderError = mapped.userMessage;
    });
    return false;
  }

  Future<void> _pay() async {
    if (_busy) return;
    PaymentOrderModel? order = _order;
    if (order == null) {
      final bool ok = await _createOrder(freshKey: false);
      if (!mounted || !ok) return;
      order = _order;
      if (order == null) return;
    }
    if (_gatewayIsFake()) {
      await _payFake(order);
    } else {
      await _payProvider(order);
    }
  }

  Future<void> _payFake(PaymentOrderModel order) async {
    final WorkPaymentGateway gateway = ref.read(workPaymentGatewayProvider);
    setState(() {
      _confirming = true;
      _paymentError = null;
      _statusNote = null;
    });
    PaymentGatewayCallback callback;
    try {
      callback = await gateway.checkout(
        order,
        simulatedOutcome: _simulatedOutcome,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _confirming = false;
        _paymentError = 'The test gateway could not start. Please try again.';
      });
      return;
    }
    if (!mounted) return;
    final String keyId = '${order.attemptId}|${callback.outcome.wireValue}';
    final String confirmKey = _confirmKeys.putIfAbsent(
      keyId,
      generateRequestKey,
    );
    final PaymentConfirmationResult? result = await ref
        .read(workPaymentEngineControllerProvider.notifier)
        .confirm(
          bookingId: widget.bookingId,
          attemptId: order.attemptId,
          outcome: callback.outcome,
          requestKey: confirmKey,
        );
    if (!mounted) return;
    if (result == null) {
      final Object? error = ref.read(workPaymentEngineControllerProvider).error;
      final AppException mapped = mapError(
        error ?? const UnexpectedException(),
      );
      if (mapped is ConflictException) {
        _confirmKeys.remove(keyId);
        await _refreshAfterConflict(mapped.userMessage);
        return;
      }
      // Keep the per-attempt confirm key so retrying the same attempt/outcome
      // stays idempotent.
      setState(() {
        _confirming = false;
        _paymentError = mapped.userMessage;
      });
      return;
    }
    _confirmKeys.remove(keyId);
    setState(() {
      _confirming = false;
      _result = result;
      _booking = result.booking;
      if (result.attemptStatus == 'FAILED') {
        _order = null;
      } else if (result.attemptStatus == 'PENDING_VERIFICATION') {
        _order = order.copyWith(
          status: result.attemptStatus,
          bookingStatus: result.booking.status.dbValue,
        );
      }
    });
  }

  Future<void> _payProvider(PaymentOrderModel order) async {
    if (!order.canLaunchRazorpayCheckout) {
      setState(() {
        _paymentError =
            'This payment is not ready for Razorpay test checkout. Check '
            'status before trying again.';
      });
      return;
    }
    final WorkPaymentGateway gateway = ref.read(workPaymentGatewayProvider);
    setState(() {
      _confirming = true;
      _paymentError = null;
      _statusNote = null;
    });
    _activeGateway = gateway;
    _providerCheckoutActive = true;
    PaymentGatewayCallback? callback;
    try {
      callback = await gateway.checkout(
        order,
        simulatedOutcome: _simulatedOutcome,
      );
    } catch (_) {
      callback = null;
    } finally {
      _providerCheckoutActive = false;
      _activeGateway = null;
    }
    if (!mounted) return;
    final PaymentGatewayCallback? result = callback;
    if (result != null &&
        result.outcome == FakePaymentOutcome.success &&
        result.hasVerificationProof &&
        !result.requiresReconciliation) {
      final String keyId =
          'verify|${order.attemptId}|${result.razorpayPaymentId}';
      final String verifyKey = _confirmKeys.putIfAbsent(
        keyId,
        generateRequestKey,
      );
      final PaymentConfirmationResult? verified = await ref
          .read(workPaymentEngineControllerProvider.notifier)
          .verify(
            bookingId: widget.bookingId,
            attemptId: order.attemptId,
            razorpayOrderId: result.razorpayOrderId!,
            razorpayPaymentId: result.razorpayPaymentId!,
            razorpaySignature: result.razorpaySignature!,
            requestKey: verifyKey,
          );
      if (!mounted) return;
      if (verified != null) {
        _confirmKeys.remove(keyId);
        _applyProviderResult(verified, order);
        return;
      }
      _confirmKeys.remove(keyId);
      final AppException mapped = mapError(
        ref.read(workPaymentEngineControllerProvider).error ??
            const UnexpectedException(),
      );
      if (mapped is ConflictException ||
          mapped is PaymentUnavailableException) {
        // Signature mismatch / ambiguous provider response: never retry
        // blindly; ask the server to reconcile the attempt.
        await _reconcileProvider(order);
        return;
      }
      setState(() {
        _confirming = false;
        _paymentError = mapped.userMessage;
      });
      return;
    }
    // Failure, cancellation, external wallet, missing verification fields or
    // a lost callback are not proof of failure/capture. Reconcile first.
    await _reconcileProvider(order);
  }

  Future<void> _reconcileProvider(PaymentOrderModel order) async {
    if (!mounted) return;
    setState(() {
      _confirming = true;
      _paymentError = null;
    });
    final String keyId = 'reconcile|${order.attemptId}';
    final String key = _confirmKeys.putIfAbsent(keyId, generateRequestKey);
    final PaymentConfirmationResult? result = await ref
        .read(workPaymentEngineControllerProvider.notifier)
        .reconcile(
          bookingId: widget.bookingId,
          attemptId: order.attemptId,
          requestKey: key,
        );
    if (!mounted) return;
    if (result != null) {
      if (result.isReconciliationRequired) {
        // Keep the same key so retrying reconciliation stays idempotent.
      } else {
        _confirmKeys.remove(keyId);
      }
      _applyProviderResult(result, order);
      return;
    }
    final AppException mapped = mapError(
      ref.read(workPaymentEngineControllerProvider).error ??
          const UnexpectedException(),
    );
    // Keep reconciliation idempotent for retryable/unknown states; drop the
    // key for definite conflicts so the next check can start a fresh request.
    if (mapped is ConflictException) _confirmKeys.remove(keyId);
    setState(() {
      _confirming = false;
      _order = order.copyWith(
        status: order.canLaunchRazorpayCheckout
            ? 'RECONCILIATION_REQUIRED'
            : order.status,
      );
      _paymentError = mapped.userMessage;
    });
  }

  void _applyProviderResult(
    PaymentConfirmationResult result,
    PaymentOrderModel order,
  ) {
    if (!mounted) return;
    setState(() {
      _confirming = false;
      _result = result;
      _booking = result.booking;
      if (result.isFailed) {
        _order = null;
        _orderKey = null;
      } else {
        _order = order.copyWith(
          status: result.attemptStatus,
          bookingStatus: result.booking.status.dbValue,
        );
      }
      _statusNote = result.isOrderReady
          ? 'No payment has been captured for this order yet.'
          : null;
    });
    if (result.isOrderReady &&
        (order.gatewayKeyId.isEmpty || order.gatewayOrderId.isEmpty)) {
      Future<void>.microtask(() {
        if (mounted) _createOrder(freshKey: true);
      });
    }
  }

  Future<void> _refreshAfterConflict(String message) async {
    WorkBookingModel? fresh;
    try {
      fresh = await _fetchBookingOrThrow();
    } catch (_) {
      fresh = null;
    }
    if (!mounted) return;
    if (fresh != null && _paidForPurpose(fresh)) {
      _booking = fresh;
      setState(() {
        _confirming = false;
        _order = null;
        _result = null;
        _reconciledBooking = fresh;
        _paymentError = null;
        _statusNote = null;
      });
      return;
    }
    final String? unavailable = fresh == null
        ? 'This booking is no longer available.'
        : _eligibilityMessage(fresh);
    if (unavailable != null) {
      if (fresh != null) _booking = fresh;
      setState(() {
        _confirming = false;
        _order = null;
        _unavailableMessage = unavailable;
        _paymentError = null;
      });
      return;
    }
    setState(() {
      _confirming = false;
      _order = null;
      _paymentError = message;
    });
  }

  Future<void> _checkStatus() async {
    if (_busy) return;
    final PaymentOrderModel? providerOrder = _order;
    if (!_gatewayIsFake() &&
        providerOrder != null &&
        providerOrder.provider == 'razorpay') {
      await _reconcileProvider(providerOrder);
      return;
    }
    setState(() {
      _confirming = true;
      _paymentError = null;
      _statusNote = null;
    });
    WorkBookingModel? fresh;
    try {
      fresh = await _fetchBookingOrThrow();
    } catch (error, stackTrace) {
      if (!mounted) return;
      setState(() {
        _confirming = false;
        _paymentError = mapError(error, stackTrace: stackTrace).userMessage;
      });
      return;
    }
    if (!mounted) return;
    if (fresh == null) {
      setState(() {
        _confirming = false;
        _paymentError = 'This booking is no longer available.';
      });
      return;
    }
    _booking = fresh;
    if (_paidForPurpose(fresh)) {
      setState(() {
        _confirming = false;
        _order = null;
        _result = null;
        _reconciledBooking = fresh;
        _statusNote = null;
        _paymentError = null;
      });
      return;
    }
    final String? unavailable = _eligibilityMessage(fresh);
    if (unavailable != null) {
      setState(() {
        _confirming = false;
        _order = null;
        _unavailableMessage = unavailable;
      });
      return;
    }
    setState(() {
      _confirming = false;
    });
    final bool ok = await _createOrder(freshKey: true);
    if (!mounted || !ok) return;
    setState(() {
      _statusNote = _order?.status == 'PENDING_VERIFICATION'
          ? 'Still waiting for the server to confirm this test payment.'
          : 'No confirmed payment yet. You can try the test gateway again.';
    });
  }

  void _openBooking() {
    context.pushReplacement(
      AppRoutes.workHireBookingDetailPath(widget.bookingId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final WorkerHiringRepository? repo = ref.watch(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      return Scaffold(
        appBar: AppBar(title: Text(_title)),
        body: const EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Work Hire unavailable',
          message: 'Supabase is not configured for this build.',
        ),
      );
    }
    if (repo.currentUserId == null) {
      return Scaffold(
        appBar: AppBar(title: Text(_title)),
        body: EmptyState(
          icon: Icons.login_outlined,
          title: 'Sign in to continue',
          message: 'Sign in to continue with this payment.',
          action: AppButton(
            label: 'Sign in',
            icon: Icons.login,
            expand: false,
            onPressed: () => context.go(AppRoutes.login),
          ),
        ),
      );
    }
    final bool fakeGateway = ref.watch(workPaymentGatewayProvider).isFake;
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: _buildBody(context, fakeGateway),
    );
  }

  Widget _buildBody(BuildContext context, bool fakeGateway) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    if (_initializing) {
      return const LoadingView(message: 'Preparing test checkout...');
    }
    if (_loadError != null) {
      return ErrorView(
        key: const Key('checkout_load_error'),
        title: 'Could not load checkout',
        message: _loadError!.userMessage,
        onRetry: _start,
      );
    }
    if (_unavailableMessage != null && !_isCaptured) {
      return EmptyState(
        key: const Key('checkout_unavailable'),
        icon: Icons.event_busy_outlined,
        title: 'Payment not available',
        message: _unavailableMessage!,
        action: AppButton(
          key: const Key('checkout_unavailable_view_booking'),
          label: 'View booking',
          icon: Icons.arrow_back,
          variant: AppButtonVariant.outlined,
          expand: false,
          onPressed: _openBooking,
        ),
      );
    }

    final WorkBookingModel? booking = _displayBooking;
    final bool showHoldTimer =
        widget.purpose == PaymentPurpose.advance &&
        !_isCaptured &&
        !_isLate &&
        booking != null &&
        booking.status == WorkerBookingStatus.pendingAdvance &&
        booking.holdExpiresAt != null;

    return ListView(
      key: const Key('checkout_body'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      children: <Widget>[
        Container(
          key: fakeGateway
              ? const Key('checkout_test_mode_banner')
              : const Key('checkout_razorpay_banner'),
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: colors.tertiaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                Icons.science_outlined,
                size: 20,
                color: colors.onTertiaryContainer,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  fakeGateway
                      ? 'Test mode — fake gateway. No real money moves. Do not '
                            'enter real payment details.'
                      : 'Test mode — Razorpay test checkout. No live payments. '
                            'Use Razorpay test payment details only.',
                  style: text.bodyMedium?.copyWith(
                    color: colors.onTertiaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          key: const Key('checkout_summary_card'),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(widget.purpose.actionLabel, style: text.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        fakeGateway
                            ? '${widget.purpose.label} amount (test)'
                            : '${widget.purpose.label} amount (Razorpay test)',
                        style: text.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    PriceText(
                      _amountPaise,
                      key: const Key('checkout_amount'),
                      style: text.titleMedium?.copyWith(color: colors.primary),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                if (booking != null) ...<Widget>[
                  _CheckoutRow(label: 'Worker', value: booking.workerName),
                  if (booking.serviceTitle.trim().isNotEmpty)
                    _CheckoutRow(label: 'Service', value: booking.serviceTitle),
                  if (booking.startsAt != null && booking.endsAt != null)
                    _CheckoutRow(
                      label: 'Time slot',
                      value: formatIstRange(booking.startsAt!, booking.endsAt!),
                    ),
                  _CheckoutRow(label: 'Booking reference', value: booking.id),
                ],
              ],
            ),
          ),
        ),
        if (showHoldTimer) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: _HoldCountdown(deadline: booking.holdExpiresAt!),
            ),
          ),
        ],
        if (_paymentError != null) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          _MessageBox(
            key: const Key('checkout_payment_error'),
            background: colors.errorContainer,
            foreground: colors.onErrorContainer,
            icon: Icons.error_outline,
            message: _paymentError!,
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        if (_isCaptured)
          _buildCapturedCard(context, booking, fakeGateway)
        else if (_isLate)
          _buildLateCaptureCard(context)
        else ...<Widget>[
          if (_isPending) ...<Widget>[
            Card(
              key: const Key('checkout_pending_card'),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(Icons.hourglass_top, color: colors.primary),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            fakeGateway
                                ? 'Pending server verification'
                                : (_result?.isAuthorized == true ||
                                      _order?.status == 'AUTHORIZED')
                                ? 'Payment authorized — awaiting capture'
                                : 'Pending server verification',
                            style: text.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      fakeGateway
                          ? 'The test gateway callback is not proof of '
                                'payment. This booking is not marked as paid '
                                'until the server confirms the attempt. Check '
                                'the status again to reconcile.'
                          : 'Razorpay checkout finished, but the server has not '
                                'confirmed capture yet. This booking is not '
                                'marked as paid until the server verifies the '
                                'payment. Check status to reconcile.',
                      style: text.bodyMedium,
                    ),
                    if (_statusNote != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        _statusNote!,
                        key: const Key('checkout_status_note'),
                        style: text.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (_isReconciliation && !_isPending) ...<Widget>[
            Card(
              key: const Key('checkout_reconciliation_card'),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(Icons.sync_problem_outlined, color: colors.error),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            'Payment needs reconciliation',
                            style: text.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'We could not confirm the payment result yet. Check '
                      'status to ask the server to reconcile with the payment '
                      'provider before trying again. Do not start another '
                      'payment until this is resolved.',
                      style: text.bodyMedium,
                    ),
                    if (_statusNote != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        _statusNote!,
                        key: const Key('checkout_status_note'),
                        style: text.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (_result?.isFailed == true) ...<Widget>[
            _MessageBox(
              key: const Key('checkout_failed_card'),
              background: colors.errorContainer,
              foreground: colors.onErrorContainer,
              icon: Icons.cancel_outlined,
              message: fakeGateway
                  ? 'Test payment failed. The server did not capture any '
                        'money. You can try another test payment.'
                  : 'Payment failed. The server did not capture any money. '
                        'You can try again.',
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (_showPayControls) ...<Widget>[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      fakeGateway
                          ? 'Test gateway result'
                          : 'Razorpay test checkout',
                      style: text.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      fakeGateway
                          ? 'Choose how the fake gateway should respond. The '
                                'server still verifies the attempt before '
                                'changing the booking.'
                          : 'You will be taken to Razorpay test checkout. The '
                                'server verifies the payment before the booking '
                                'is updated.',
                      style: text.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (fakeGateway)
                      SegmentedButton<FakePaymentOutcome>(
                        key: const Key('checkout_outcome_selector'),
                        segments: const <ButtonSegment<FakePaymentOutcome>>[
                          ButtonSegment<FakePaymentOutcome>(
                            value: FakePaymentOutcome.success,
                            label: Text(
                              'Success',
                              key: Key('checkout_outcome_success'),
                            ),
                          ),
                          ButtonSegment<FakePaymentOutcome>(
                            value: FakePaymentOutcome.pending,
                            label: Text(
                              'Pending',
                              key: Key('checkout_outcome_pending'),
                            ),
                          ),
                          ButtonSegment<FakePaymentOutcome>(
                            value: FakePaymentOutcome.failure,
                            label: Text(
                              'Failure',
                              key: Key('checkout_outcome_failure'),
                            ),
                          ),
                        ],
                        selected: <FakePaymentOutcome>{_simulatedOutcome},
                        onSelectionChanged: _busy
                            ? null
                            : (Set<FakePaymentOutcome> selection) {
                                if (selection.isEmpty) return;
                                setState(() {
                                  _simulatedOutcome = selection.first;
                                });
                              },
                      ),
                    if (_orderError != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        _orderError!,
                        key: const Key('checkout_order_error'),
                        style: text.bodyMedium?.copyWith(color: colors.error),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          key: const Key('checkout_retry_order'),
                          onPressed: _busy
                              ? null
                              : () => _createOrder(freshKey: false),
                          child: const Text('Try again'),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    AppButton(
                      key: const Key('checkout_pay_button'),
                      label: fakeGateway
                          ? 'Pay ${Money.formatPaise(_amountPaise)} (test)'
                          : 'Pay ${Money.formatPaise(_amountPaise)} with '
                                'Razorpay (test)',
                      icon: Icons.lock_outline,
                      isLoading: _busy,
                      onPressed: _busy ? null : _pay,
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_isPending || _isReconciliation) ...<Widget>[
            AppButton(
              key: const Key('checkout_check_status'),
              label: 'Check status',
              icon: Icons.refresh,
              isLoading: _confirming,
              onPressed: _busy ? null : _checkStatus,
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              key: const Key('checkout_pending_view_booking'),
              label: 'View booking',
              icon: Icons.receipt_long_outlined,
              variant: AppButtonVariant.outlined,
              onPressed: _busy ? null : _openBooking,
            ),
          ],
        ],
        const SizedBox(height: AppSpacing.lg),
        Text(
          'Server checks eligibility before capture. Refunds are processed in '
          'test mode through the payment provider; final status comes from '
          'the server.',
          style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _buildCapturedCard(
    BuildContext context,
    WorkBookingModel? booking,
    bool fakeGateway,
  ) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final String statusLabel = booking?.status.label ?? 'Updated';
    return Card(
      key: const Key('checkout_success_card'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.verified_outlined, color: colors.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text('Payment verified', style: text.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              fakeGateway
                  ? (widget.purpose == PaymentPurpose.advance
                        ? 'The server confirmed the test advance. Booking '
                              'status: $statusLabel.'
                        : 'The server confirmed the test balance payment. '
                              'Booking status: $statusLabel.')
                  : (widget.purpose == PaymentPurpose.advance
                        ? 'The server confirmed the advance payment. Booking '
                              'status: $statusLabel.'
                        : 'The server confirmed the balance payment. Booking '
                              'status: $statusLabel.'),
              key: const Key('checkout_success_message'),
              style: text.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton(
              key: const Key('checkout_view_booking'),
              label: 'View booking',
              icon: Icons.receipt_long_outlined,
              onPressed: _openBooking,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLateCaptureCard(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Card(
      key: const Key('checkout_late_capture_card'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.report_gmailerrorred, color: colors.error),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text('Payment captured late', style: text.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Payment captured after the booking was no longer eligible. A '
              'full refund has been requested; the booking was not '
              'reactivated.',
              key: const Key('checkout_late_capture_message'),
              style: text.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton(
              key: const Key('checkout_late_view_booking'),
              label: 'View booking',
              icon: Icons.receipt_long_outlined,
              variant: AppButtonVariant.outlined,
              onPressed: _openBooking,
            ),
          ],
        ),
      ),
    );
  }
}

class _HoldCountdown extends StatefulWidget {
  const _HoldCountdown({required this.deadline});

  final DateTime deadline;

  @override
  State<_HoldCountdown> createState() => _HoldCountdownState();
}

class _HoldCountdownState extends State<_HoldCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Duration remaining = widget.deadline.toUtc().difference(
      DateTime.now().toUtc(),
    );
    final bool elapsed = remaining <= Duration.zero;
    return Row(
      key: const Key('checkout_hold_timer'),
      children: <Widget>[
        Icon(
          elapsed ? Icons.timer_off_outlined : Icons.timer_outlined,
          size: 20,
          color: elapsed ? colors.error : colors.onSurfaceVariant,
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            elapsed
                ? 'Hold time elapsed. The server may reject this payment.'
                : 'Time left to pay (approx.): ${formatCountdown(remaining)}',
            style: text.bodyMedium?.copyWith(
              color: elapsed ? colors.error : colors.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}

class _MessageBox extends StatelessWidget {
  const _MessageBox({
    super.key,
    required this.background,
    required this.foreground,
    required this.icon,
    required this.message,
  });

  final Color background;
  final Color foreground;
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 20, color: foreground),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: text.bodyMedium?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckoutRow extends StatelessWidget {
  const _CheckoutRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 116,
            child: Text(
              label,
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(value, style: text.bodyMedium)),
        ],
      ),
    );
  }
}

import 'dart:async';

import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../domain/booking_engine_action.dart';
import 'models/work_payment_engine_models.dart';

/// Callback produced by a checkout adapter after the user interacts with the
/// provider UI. It is **not** proof of capture; the server must verify it.
class PaymentGatewayCallback {
  const PaymentGatewayCallback({
    required this.outcome,
    this.reference,
    this.razorpayOrderId,
    this.razorpayPaymentId,
    this.razorpaySignature,
    this.failureCode,
    this.failureMessage,
    this.externalWallet,
    this.requiresReconciliation = false,
  });

  /// Simulated outcome for the fake gateway, or a coarse hint for provider
  /// callbacks. The server decides the real outcome.
  final FakePaymentOutcome outcome;
  final String? reference;

  /// Provider verification fields returned by Razorpay Checkout. They are sent
  /// to the backend for signature verification; they are never trusted alone.
  final String? razorpayOrderId;
  final String? razorpayPaymentId;
  final String? razorpaySignature;
  final int? failureCode;
  final String? failureMessage;
  final String? externalWallet;

  /// True when the app must ask the server to reconcile the attempt instead of
  /// treating this callback as a verification/failure result (provider
  /// failure, external wallet, missing fields, cancelled/lost callback).
  final bool requiresReconciliation;

  bool get hasVerificationProof =>
      (razorpayOrderId?.trim().isNotEmpty ?? false) &&
      (razorpayPaymentId?.trim().isNotEmpty ?? false) &&
      (razorpaySignature?.trim().isNotEmpty ?? false);
}

/// Payment provider abstraction used by the checkout screen.
///
/// [FakeCheckoutGateway] is deterministic and test-only (no money moves, fake
/// RPCs). [RazorpayCheckoutGateway] opens Razorpay Checkout in test mode using
/// only server-returned public checkout data. In both cases the backend remains
/// the source of truth for capture/refund decisions.
abstract class WorkPaymentGateway {
  String get providerName;

  /// Whether this adapter is limited to test mode (no live payments).
  bool get isTestMode;

  /// Whether this adapter is the deterministic fake used by fake RPCs.
  bool get isFake;

  /// Launches provider checkout for [order]. [simulatedOutcome] is only used by
  /// the fake adapter; provider adapters must ignore it.
  Future<PaymentGatewayCallback> checkout(
    PaymentOrderModel order, {
    required FakePaymentOutcome simulatedOutcome,
  });

  /// Resolves any pending checkout as "result unknown" so the screen can
  /// reconcile with the backend (e.g. app resumed with a lost callback).
  void cancelPendingCheckout();

  /// Unregisters provider listeners and releases resources.
  void dispose();
}

/// Deterministic fake gateway for tests and the Phase 3 test checkout UI.
class FakeCheckoutGateway implements WorkPaymentGateway {
  FakeCheckoutGateway({
    this.defaultOutcome = FakePaymentOutcome.success,
    this.delay = Duration.zero,
  });

  FakePaymentOutcome defaultOutcome;
  Duration delay;
  int checkoutCalls = 0;
  PaymentOrderModel? lastOrder;
  FakePaymentOutcome? lastSimulatedOutcome;

  @override
  String get providerName => 'fake';

  @override
  bool get isTestMode => true;

  @override
  bool get isFake => true;

  @override
  Future<PaymentGatewayCallback> checkout(
    PaymentOrderModel order, {
    required FakePaymentOutcome simulatedOutcome,
  }) async {
    checkoutCalls++;
    lastOrder = order;
    lastSimulatedOutcome = simulatedOutcome;
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    return PaymentGatewayCallback(
      outcome: simulatedOutcome,
      reference: 'fake_checkout_${order.attemptId}',
    );
  }

  @override
  void cancelPendingCheckout() {}

  @override
  void dispose() {}
}

/// Thin seam over the `razorpay_flutter` plugin so adapter logic can be unit
/// tested without the native method channel.
abstract class RazorpayCheckoutSdk {
  void open(Map<String, dynamic> options);
  void onSuccess(void Function(Object? payload) handler);
  void onError(void Function(Object? payload) handler);
  void onExternalWallet(void Function(Object? payload) handler);
  void clear();
}

/// Real plugin-backed [RazorpayCheckoutSdk].
///
/// Raw maps are requested from the plugin so nullable/missing callback fields
/// can be validated defensively by the adapter. No provider secret is ever
/// passed to the plugin: only the server-provided public key id.
class PluginRazorpayCheckoutSdk implements RazorpayCheckoutSdk {
  PluginRazorpayCheckoutSdk([Razorpay? razorpay])
    : _razorpay = razorpay ?? Razorpay();

  final Razorpay _razorpay;

  @override
  void open(Map<String, dynamic> options) {
    _razorpay.open(options);
  }

  @override
  void onSuccess(void Function(Object? payload) handler) {
    _razorpay.on(
      Razorpay.EVENT_PAYMENT_SUCCESS,
      (dynamic payload) => handler(payload),
      rawMap: true,
    );
  }

  @override
  void onError(void Function(Object? payload) handler) {
    _razorpay.on(
      Razorpay.EVENT_PAYMENT_ERROR,
      (dynamic payload) => handler(payload),
      rawMap: true,
    );
  }

  @override
  void onExternalWallet(void Function(Object? payload) handler) {
    _razorpay.on(
      Razorpay.EVENT_EXTERNAL_WALLET,
      (dynamic payload) => handler(payload),
      rawMap: true,
    );
  }

  @override
  void clear() {
    _razorpay.clear();
  }
}

/// Razorpay Checkout adapter (TEST MODE ONLY).
///
/// The adapter:
/// - registers success/error/external-wallet listeners once per lifecycle and
///   clears them on [dispose];
/// - refuses non-Razorpay orders, live-mode orders and key ids that are not
///   Razorpay test keys (`rzp_test_...`);
/// - opens checkout with the server-returned order id, public key id, amount
///   in paise and currency only;
/// - never treats SDK events as proof of capture. Success events carrying all
///   verification fields are forwarded to the backend for signature/provider
///   verification; every other event (failure, cancellation, external wallet,
///   missing fields, lost callback) is marked for server reconciliation.
class RazorpayCheckoutGateway implements WorkPaymentGateway {
  RazorpayCheckoutGateway({RazorpayCheckoutSdk? sdk})
    : _sdk = sdk ?? PluginRazorpayCheckoutSdk() {
    _registerListeners();
  }

  // Razorpay plugin failure codes (kept local so tests need no platform code).
  static const int failureNetwork = Razorpay.NETWORK_ERROR;
  static const int failureInvalidOptions = Razorpay.INVALID_OPTIONS;
  static const int failureCancelled = Razorpay.PAYMENT_CANCELLED;
  static const int failureTls = Razorpay.TLS_ERROR;
  static const int failureIncompatiblePlugin = Razorpay.INCOMPATIBLE_PLUGIN;
  static const int failureUnknown = Razorpay.UNKNOWN_ERROR;

  final RazorpayCheckoutSdk _sdk;
  bool _disposed = false;
  bool _registered = false;
  Completer<PaymentGatewayCallback>? _pending;
  String? _pendingOrderId;

  int checkoutCalls = 0;
  int successEvents = 0;
  int errorEvents = 0;
  int externalWalletEvents = 0;
  int ignoredEvents = 0;
  PaymentOrderModel? lastOrder;
  Map<String, dynamic>? lastOptions;

  @override
  String get providerName => 'razorpay';

  @override
  bool get isTestMode => true;

  @override
  bool get isFake => false;

  bool get isDisposed => _disposed;

  void _registerListeners() {
    if (_registered) return;
    _registered = true;
    _sdk.onSuccess(_handleSuccess);
    _sdk.onError(_handleError);
    _sdk.onExternalWallet(_handleExternalWallet);
  }

  @override
  Future<PaymentGatewayCallback> checkout(
    PaymentOrderModel order, {
    required FakePaymentOutcome simulatedOutcome,
  }) {
    if (_disposed) {
      return Future<PaymentGatewayCallback>.error(
        StateError('Payment gateway has been disposed.'),
      );
    }
    if (_pending != null) {
      return Future<PaymentGatewayCallback>.error(
        StateError('A checkout is already in progress.'),
      );
    }
    _validateOrder(order);
    final Map<String, dynamic> options = <String, dynamic>{
      'key': order.gatewayKeyId.trim(),
      'amount': order.amountPaise,
      'currency': order.currency.toUpperCase(),
      'order_id': order.gatewayOrderId.trim(),
      'name': 'Lee Shop',
      'description':
          'Work Hire ${order.purpose.label.toLowerCase()} (test mode)',
      'retry': <String, dynamic>{'enabled': false},
    };

    checkoutCalls++;
    lastOrder = order;
    lastOptions = Map<String, dynamic>.unmodifiable(options);
    _pendingOrderId = order.gatewayOrderId.trim();
    final Completer<PaymentGatewayCallback> completer =
        Completer<PaymentGatewayCallback>();
    _pending = completer;

    try {
      _sdk.open(options);
    } catch (_) {
      // The SDK could not be opened; the server must still be asked whether
      // anything happened before we allow another attempt.
      _complete(
        const PaymentGatewayCallback(
          outcome: FakePaymentOutcome.failure,
          failureCode: RazorpayCheckoutGateway.failureUnknown,
          failureMessage: 'Checkout could not start.',
          requiresReconciliation: true,
        ),
      );
    }
    return completer.future;
  }

  void _validateOrder(PaymentOrderModel order) {
    if (order.provider != 'razorpay') {
      throw StateError('Razorpay checkout requires a Razorpay order.');
    }
    if (!order.testMode) {
      throw StateError('Live payments are disabled.');
    }
    if (!order.gatewayKeyId.trim().startsWith('rzp_test_')) {
      throw StateError('Only Razorpay test-mode keys are allowed.');
    }
    if (order.gatewayOrderId.trim().isEmpty) {
      throw StateError('The payment order is not ready.');
    }
    if (order.amountPaise <= 0) {
      throw StateError('The payment amount is invalid.');
    }
    if (order.currency.toUpperCase() != 'INR') {
      throw StateError('Only INR payments are supported.');
    }
    if (!order.canLaunchRazorpayCheckout) {
      throw StateError('This payment attempt cannot be checked out.');
    }
  }

  (String?, String?, String?) _parseSuccess(Object? payload) {
    if (payload is Map) {
      String? read(String key) {
        final Object? value = payload[key];
        return value is String && value.trim().isNotEmpty ? value.trim() : null;
      }

      return (
        read('razorpay_order_id'),
        read('razorpay_payment_id'),
        read('razorpay_signature'),
      );
    }
    if (payload is PaymentSuccessResponse) {
      String? clean(String? value) {
        final String? trimmed = value?.trim();
        return trimmed == null || trimmed.isEmpty ? null : trimmed;
      }

      return (
        clean(payload.orderId),
        clean(payload.paymentId),
        clean(payload.signature),
      );
    }
    return (null, null, null);
  }

  (int?, String?) _parseError(Object? payload) {
    if (payload is Map) {
      final Object? rawCode = payload['code'];
      final Object? rawMessage = payload['message'];
      return (
        rawCode is num ? rawCode.toInt() : null,
        rawMessage is String && rawMessage.trim().isNotEmpty
            ? rawMessage.trim()
            : null,
      );
    }
    if (payload is PaymentFailureResponse) {
      return (payload.code, payload.message);
    }
    return (null, null);
  }

  String? _parseExternalWallet(Object? payload) {
    if (payload is Map) {
      final Object? wallet = payload['external_wallet'];
      if (wallet is String && wallet.trim().isNotEmpty) return wallet.trim();
      return null;
    }
    if (payload is ExternalWalletResponse) {
      final String? wallet = payload.walletName?.trim();
      return wallet == null || wallet.isEmpty ? null : wallet;
    }
    return null;
  }

  void _handleSuccess(Object? payload) {
    if (_disposed) return;
    successEvents++;
    final Completer<PaymentGatewayCallback>? pending = _pending;
    if (pending == null || pending.isCompleted) {
      ignoredEvents++;
      return;
    }
    final (String?, String?, String?) fields = _parseSuccess(payload);
    final String? orderId = fields.$1;
    final String? paymentId = fields.$2;
    final String? signature = fields.$3;

    // A replayed/late success for a different order must never be attributed
    // to the checkout currently in flight. Ignore it and keep waiting.
    if (orderId != null &&
        _pendingOrderId != null &&
        orderId != _pendingOrderId) {
      ignoredEvents++;
      return;
    }

    final bool complete =
        orderId != null && paymentId != null && signature != null;
    _complete(
      PaymentGatewayCallback(
        outcome: FakePaymentOutcome.success,
        reference: paymentId,
        razorpayOrderId: orderId,
        razorpayPaymentId: paymentId,
        razorpaySignature: signature,
        requiresReconciliation: !complete,
      ),
    );
  }

  void _handleError(Object? payload) {
    if (_disposed) return;
    errorEvents++;
    if (_pending == null) {
      ignoredEvents++;
      return;
    }
    final (int?, String?) info = _parseError(payload);
    _complete(
      PaymentGatewayCallback(
        outcome: FakePaymentOutcome.failure,
        failureCode: info.$1,
        failureMessage: info.$2,
        requiresReconciliation: true,
      ),
    );
  }

  void _handleExternalWallet(Object? payload) {
    if (_disposed) return;
    externalWalletEvents++;
    if (_pending == null) {
      ignoredEvents++;
      return;
    }
    final String? wallet = _parseExternalWallet(payload);
    _complete(
      PaymentGatewayCallback(
        outcome: FakePaymentOutcome.failure,
        externalWallet: wallet,
        failureMessage: wallet == null
            ? 'External wallet selected.'
            : 'External wallet selected: $wallet',
        requiresReconciliation: true,
      ),
    );
  }

  void _complete(PaymentGatewayCallback callback) {
    final Completer<PaymentGatewayCallback>? pending = _pending;
    if (pending == null || pending.isCompleted) return;
    _pending = null;
    _pendingOrderId = null;
    pending.complete(callback);
  }

  @override
  void cancelPendingCheckout() {
    if (_pending == null) return;
    _complete(
      const PaymentGatewayCallback(
        outcome: FakePaymentOutcome.pending,
        failureMessage: 'Checkout result was not received.',
        requiresReconciliation: true,
      ),
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    cancelPendingCheckout();
    _disposed = true;
    if (_registered) {
      _registered = false;
      _sdk.clear();
    }
  }
}

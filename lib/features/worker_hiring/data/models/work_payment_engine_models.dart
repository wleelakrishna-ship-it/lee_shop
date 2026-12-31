import '../../domain/booking_engine_action.dart';
import 'work_booking_model.dart';

/// Public checkout data returned by the payment backend.
///
/// For the Phase 3 fake gateway, `provider` is `fake` and `gatewayKeyId` is a
/// placeholder. For Phase 4 Razorpay test-mode checkout the backend returns the
/// provider order id and only the public key id; provider secrets never reach
/// the app. The server still owns the attempt and the capture decision.
class PaymentOrderModel {
  const PaymentOrderModel({
    required this.attemptId,
    required this.bookingId,
    required this.purpose,
    required this.gatewayOrderId,
    required this.gatewayKeyId,
    required this.amountPaise,
    required this.currency,
    required this.status,
    required this.provider,
    required this.testMode,
    required this.bookingStatus,
  });

  final String attemptId;
  final String bookingId;
  final PaymentPurpose purpose;
  final String gatewayOrderId;
  final String gatewayKeyId;
  final int amountPaise;
  final String currency;
  final String status;
  final String provider;
  final bool testMode;
  final String bookingStatus;

  bool get isFake => provider == 'fake';
  bool get isRazorpay => provider == 'razorpay';
  bool get isReconciliationRequired => status == 'RECONCILIATION_REQUIRED';
  bool get isCaptured => status == 'CAPTURED' || status == 'LATE_UNRECONCILED';
  bool get isPending =>
      status == 'PENDING' ||
      status == 'PENDING_VERIFICATION' ||
      status == 'AUTHORIZED';
  bool get isOrderReady => status == 'ORDER_READY';

  /// Whether the Razorpay adapter may open checkout for this server order.
  ///
  /// Checkout is refused outside test mode, for non-Razorpay providers, when
  /// the backend did not persist a provider order id or public test key, or
  /// when the attempt is already settled/needs reconciliation.
  bool get canLaunchRazorpayCheckout =>
      isRazorpay &&
      testMode &&
      gatewayOrderId.trim().isNotEmpty &&
      gatewayKeyId.trim().startsWith('rzp_test_') &&
      amountPaise > 0 &&
      currency.toUpperCase() == 'INR' &&
      status != 'CAPTURED' &&
      status != 'LATE_UNRECONCILED' &&
      status != 'FAILED' &&
      status != 'RECONCILIATION_REQUIRED';

  PaymentOrderModel copyWith({
    String? gatewayOrderId,
    String? gatewayKeyId,
    String? status,
    String? bookingStatus,
  }) {
    return PaymentOrderModel(
      attemptId: attemptId,
      bookingId: bookingId,
      purpose: purpose,
      gatewayOrderId: gatewayOrderId ?? this.gatewayOrderId,
      gatewayKeyId: gatewayKeyId ?? this.gatewayKeyId,
      amountPaise: amountPaise,
      currency: currency,
      status: status ?? this.status,
      provider: provider,
      testMode: testMode,
      bookingStatus: bookingStatus ?? this.bookingStatus,
    );
  }

  factory PaymentOrderModel.fromJson(Map<String, dynamic> json) {
    final String rawPurpose = json['purpose'] as String? ?? 'ADVANCE';
    return PaymentOrderModel(
      attemptId: json['attempt_id'] as String? ?? '',
      bookingId: json['booking_id'] as String? ?? '',
      purpose: PaymentPurpose.fromWire(rawPurpose) ?? PaymentPurpose.advance,
      gatewayOrderId: json['gateway_order_id'] as String? ?? '',
      gatewayKeyId: json['gateway_key_id'] as String? ?? '',
      amountPaise: (json['amount_paise'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? 'INR',
      status: json['status'] as String? ?? 'CREATED',
      provider: json['provider'] as String? ?? 'fake',
      testMode: json['test_mode'] as bool? ?? true,
      bookingStatus: json['booking_status'] as String? ?? '',
    );
  }
}

/// Authoritative server result of payment verification/reconciliation.
///
/// Only the server response decides whether an attempt is captured, pending,
/// failed, late-captured or requires reconciliation. Provider SDK callbacks
/// are never treated as proof of capture.
class PaymentConfirmationResult {
  const PaymentConfirmationResult({
    required this.booking,
    required this.attemptId,
    required this.attemptStatus,
    required this.purpose,
    this.reconciliationRequired = false,
  });

  final WorkBookingModel booking;
  final String attemptId;
  final String attemptStatus;
  final PaymentPurpose purpose;
  final bool reconciliationRequired;

  bool get isCaptured => attemptStatus == 'CAPTURED';
  bool get isPending =>
      attemptStatus == 'PENDING' ||
      attemptStatus == 'PENDING_VERIFICATION' ||
      attemptStatus == 'AUTHORIZED';
  bool get isAuthorized => attemptStatus == 'AUTHORIZED';
  bool get isFailed => attemptStatus == 'FAILED';
  bool get isLateUnreconciled => attemptStatus == 'LATE_UNRECONCILED';
  bool get isReconciliationRequired =>
      attemptStatus == 'RECONCILIATION_REQUIRED' || reconciliationRequired;
  bool get isOrderReady =>
      attemptStatus == 'ORDER_READY' || attemptStatus == 'CREATED';

  factory PaymentConfirmationResult.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> result = json['payment_result'] is Map
        ? Map<String, dynamic>.from(json['payment_result'] as Map)
        : const <String, dynamic>{};
    return PaymentConfirmationResult(
      booking: WorkBookingModel.fromJson(json),
      attemptId: result['attempt_id'] as String? ?? '',
      attemptStatus: result['attempt_status'] as String? ?? '',
      purpose:
          PaymentPurpose.fromWire(result['purpose'] as String?) ??
          PaymentPurpose.advance,
      reconciliationRequired:
          result['reconciliation_required'] as bool? ?? false,
    );
  }
}

/// Result of an admin refund request through the backend Edge Function.
class RefundRequestResult {
  const RefundRequestResult({
    required this.refundId,
    required this.bookingId,
    required this.amountPaise,
    required this.status,
    required this.provider,
    this.reconciliationRequired = false,
    this.requestedBy,
    this.approvalRequired = false,
  });

  final String refundId;
  final String bookingId;
  final int amountPaise;
  final String status;
  final String provider;
  final bool reconciliationRequired;

  /// Phase 5: requester stamped server-side; a different admin must approve
  /// provider (Razorpay) refunds.
  final String? requestedBy;
  final bool approvalRequired;

  factory RefundRequestResult.fromJson(Map<String, dynamic> json) {
    return RefundRequestResult(
      refundId: json['refund_id'] as String? ?? '',
      bookingId: json['booking_id'] as String? ?? '',
      amountPaise: (json['amount_paise'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? 'REQUESTED',
      provider: json['provider'] as String? ?? 'razorpay',
      reconciliationRequired: json['reconciliation_required'] as bool? ?? false,
      requestedBy: json['requested_by'] as String?,
      approvalRequired: json['approval_required'] as bool? ?? false,
    );
  }
}

/// Summary of a provider reconciliation/refund sweep (admin/service only).
class GatewayBatchSummary {
  const GatewayBatchSummary({required this.total, required this.results});

  final int total;
  final List<Map<String, dynamic>> results;

  int get okCount =>
      results.where((Map<String, dynamic> item) => item['ok'] == true).length;

  int get failureCount => results.length - okCount;

  factory GatewayBatchSummary.fromJson(
    Map<String, dynamic> json, {
    required String countKey,
  }) {
    final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
    final Object? rawResults = json['results'];
    if (rawResults is List) {
      for (final Object? item in rawResults) {
        if (item is Map) {
          items.add(Map<String, dynamic>.from(item));
        }
      }
    }
    final Object? rawCount = json[countKey];
    final int total = rawCount is num
        ? rawCount.toInt()
        : items.isNotEmpty
        ? items.length
        : ((json['processed'] as num?)?.toInt() ?? items.length);
    return GatewayBatchSummary(total: total, results: items);
  }
}

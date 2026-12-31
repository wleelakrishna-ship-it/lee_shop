import '../../domain/worker_booking_status.dart';

/// One append-only transition row from `work_booking_status_history`.
class BookingTimelineEntry {
  const BookingTimelineEntry({
    required this.id,
    this.fromStatus,
    required this.toStatus,
    required this.actorType,
    this.actorId,
    this.reasonCode,
    this.reason,
    required this.createdAt,
  });

  final int id;
  final String? fromStatus;
  final String toStatus;
  final String actorType;
  final String? actorId;
  final String? reasonCode;
  final String? reason;
  final DateTime createdAt;

  String get toStatusLabel => WorkerBookingStatus.fromDb(toStatus).label;

  String get actorLabel => switch (actorType) {
    'customer' => 'Customer',
    'worker' => 'Worker',
    'system' => 'System',
    'admin' => 'Support',
    'gateway' => 'Payment gateway',
    _ => actorType,
  };

  factory BookingTimelineEntry.fromJson(Map<String, dynamic> json) {
    return BookingTimelineEntry(
      id: (json['id'] as num?)?.toInt() ?? 0,
      fromStatus: json['from_status'] as String?,
      toStatus: json['to_status'] as String? ?? '',
      actorType: json['actor_type'] as String? ?? 'system',
      actorId: json['actor_id'] as String?,
      reasonCode: json['reason_code'] as String?,
      reason: json['reason'] as String?,
      createdAt: _parseTs(json['created_at']),
    );
  }
}

/// A payment obligation (ADVANCE or BALANCE) tracked separately from status.
class BookingObligationModel {
  const BookingObligationModel({
    required this.id,
    required this.bookingId,
    required this.purpose,
    required this.requiredPaise,
    required this.capturedPaise,
    required this.netRefundedPaise,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String bookingId;
  final String purpose;
  final int requiredPaise;
  final int capturedPaise;
  final int netRefundedPaise;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isAdvance => purpose == 'ADVANCE';
  bool get isBalance => purpose == 'BALANCE';
  bool get isPending => status == 'PENDING';
  bool get isCaptured => status == 'CAPTURED';
  bool get isRefundPending => status == 'REFUND_PENDING';
  bool get isRefunded => status == 'REFUNDED';
  bool get isWaived => status == 'WAIVED';

  String get purposeLabel => switch (purpose) {
    'ADVANCE' => 'Advance',
    'BALANCE' => 'Balance',
    _ => purpose,
  };

  String get statusLabel => switch (status) {
    'PENDING' => 'Pending',
    'CAPTURED' => 'Paid',
    'REFUND_PENDING' => 'Refund pending',
    'REFUNDED' => 'Refunded',
    'WAIVED' => 'Waived',
    _ => status,
  };

  BookingObligationModel copyWith({
    int? capturedPaise,
    int? netRefundedPaise,
    String? status,
    DateTime? updatedAt,
  }) {
    return BookingObligationModel(
      id: id,
      bookingId: bookingId,
      purpose: purpose,
      requiredPaise: requiredPaise,
      capturedPaise: capturedPaise ?? this.capturedPaise,
      netRefundedPaise: netRefundedPaise ?? this.netRefundedPaise,
      status: status ?? this.status,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory BookingObligationModel.fromJson(Map<String, dynamic> json) {
    return BookingObligationModel(
      id: json['id'] as String? ?? '',
      bookingId: json['booking_id'] as String? ?? '',
      purpose: json['purpose'] as String? ?? '',
      requiredPaise: (json['required_paise'] as num?)?.toInt() ?? 0,
      capturedPaise: (json['captured_paise'] as num?)?.toInt() ?? 0,
      netRefundedPaise: (json['net_refunded_paise'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? 'PENDING',
      createdAt: _parseTs(json['created_at']),
      updatedAt: _parseTs(json['updated_at']),
    );
  }
}

/// Refund obligation tracked separately from payment capture.
class BookingRefundModel {
  const BookingRefundModel({
    required this.id,
    required this.amountPaise,
    required this.reason,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.paymentAttemptId,
    this.provider = '',
    this.providerPaymentId,
    this.providerRefundId,
    this.providerStatus,
    this.operationKey,
    this.failureReason,
    this.attemptCount = 0,
    this.requestedBy,
    this.approvedBy,
    this.approvedAt,
    this.approvalNote,
    this.processedAt,
  });

  final String id;
  final int amountPaise;
  final String reason;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? paymentAttemptId;
  final String provider;
  final String? providerPaymentId;
  final String? providerRefundId;
  final String? providerStatus;
  final String? operationKey;
  final String? failureReason;
  final int attemptCount;

  /// Phase 5: admin who requested this refund; null for automatic refunds.
  final String? requestedBy;

  /// Phase 5: a different admin who approved a provider refund.
  final String? approvedBy;
  final DateTime? approvedAt;
  final String? approvalNote;
  final DateTime? processedAt;

  bool get isRequested => status == 'REQUESTED';
  bool get isProcessing => status == 'PROCESSING';
  bool get isProcessed => status == 'PROCESSED' || status == 'REFUNDED';
  bool get isFailed => status == 'FAILED';
  bool get isReconciliationRequired => status == 'RECONCILIATION_REQUIRED';
  bool get isFinal => isProcessed;

  String get statusLabel => switch (status) {
    'REQUESTED' => 'Refund requested',
    'PROCESSING' => 'Refund processing',
    'PROCESSED' => 'Refund processed',
    'REFUNDED' => 'Refunded',
    'FAILED' => 'Refund failed',
    'RECONCILIATION_REQUIRED' => 'Refund needs reconciliation',
    'NEEDS_ASSISTANCE' => 'Refund needs assistance',
    _ => status,
  };

  /// Short, user-safe progress explanation. Only a provider-confirmed
  /// PROCESSED refund is treated as complete.
  String get statusDetail => switch (status) {
    'REQUESTED' => 'Refund requested; waiting for provider processing.',
    'PROCESSING' => 'The payment provider is processing this refund.',
    'PROCESSED' => 'The payment provider confirmed this refund.',
    'REFUNDED' => 'The payment provider confirmed this refund.',
    'FAILED' =>
      'The payment provider rejected this refund. Support reviews it.',
    'RECONCILIATION_REQUIRED' =>
      'We are checking this refund with the payment provider. It is not '
          'final yet.',
    'NEEDS_ASSISTANCE' =>
      'This refund needs support review before it can be completed.',
    _ => 'Refund status is updated by the server.',
  };

  BookingRefundModel copyWith({
    String? status,
    DateTime? updatedAt,
    String? providerStatus,
    String? providerPaymentId,
    String? providerRefundId,
    String? operationKey,
    String? failureReason,
    int? attemptCount,
    String? requestedBy,
    String? approvedBy,
    DateTime? approvedAt,
    String? approvalNote,
    DateTime? processedAt,
  }) {
    return BookingRefundModel(
      id: id,
      amountPaise: amountPaise,
      reason: reason,
      status: status ?? this.status,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      paymentAttemptId: paymentAttemptId,
      provider: provider,
      providerPaymentId: providerPaymentId ?? this.providerPaymentId,
      providerRefundId: providerRefundId ?? this.providerRefundId,
      providerStatus: providerStatus ?? this.providerStatus,
      operationKey: operationKey ?? this.operationKey,
      failureReason: failureReason ?? this.failureReason,
      attemptCount: attemptCount ?? this.attemptCount,
      requestedBy: requestedBy ?? this.requestedBy,
      approvedBy: approvedBy ?? this.approvedBy,
      approvedAt: approvedAt ?? this.approvedAt,
      approvalNote: approvalNote ?? this.approvalNote,
      processedAt: processedAt ?? this.processedAt,
    );
  }

  String get reasonLabel => switch (reason) {
    'LATE_CAPTURE' =>
      'Payment arrived after the booking was no longer eligible.',
    'CUSTOMER_CANCELLED' => 'Booking cancelled by the customer.',
    'WORKER_CANCELLED' => 'Booking cancelled by the worker.',
    'WORKER_REJECTED' => 'The worker rejected the request.',
    'WORKER_ACCEPTANCE_TIMEOUT' =>
      'The worker did not accept before the deadline.',
    'ADVANCE_HOLD_EXPIRED' => 'The advance hold expired.',
    'DISPUTE_RESOLVED_CANCELLED' => 'The dispute was resolved as cancelled.',
    _ => reason,
  };

  factory BookingRefundModel.fromJson(Map<String, dynamic> json) {
    return BookingRefundModel(
      id: json['id'] as String? ?? '',
      amountPaise: (json['amount_paise'] as num?)?.toInt() ?? 0,
      reason: json['reason'] as String? ?? '',
      status: json['status'] as String? ?? 'REQUESTED',
      createdAt: _parseTs(json['created_at']),
      updatedAt: _parseTs(json['updated_at']),
      paymentAttemptId: json['payment_attempt_id'] as String?,
      provider: json['provider'] as String? ?? '',
      providerPaymentId: json['provider_payment_id'] as String?,
      providerRefundId: json['provider_refund_id'] as String?,
      providerStatus: json['provider_status'] as String?,
      operationKey: json['operation_key'] as String?,
      failureReason: json['failure_reason'] as String?,
      attemptCount: (json['attempt_count'] as num?)?.toInt() ?? 0,
      requestedBy: json['requested_by'] as String?,
      approvedBy: json['approved_by'] as String?,
      approvedAt: _parseOptionalTs(json['approved_at']),
      approvalNote: json['approval_note'] as String?,
      processedAt: _parseOptionalTs(json['processed_at']),
    );
  }
}

/// A local payment attempt row (`provider = 'fake'` or `'razorpay'`).
class BookingAttemptModel {
  const BookingAttemptModel({
    required this.id,
    required this.purpose,
    required this.amountPaise,
    required this.currency,
    required this.status,
    required this.provider,
    this.providerOrderId,
    required this.createdAt,
    required this.updatedAt,
    this.bookingId,
    this.providerPaymentId,
    this.providerStatus,
    this.failureCode,
    this.failureReason,
    this.reconciliationReason,
    this.authorizedAt,
    this.capturedAt,
    this.lastVerifiedAt,
  });

  final String id;
  final String purpose;
  final int amountPaise;
  final String currency;
  final String status;
  final String provider;
  final String? providerOrderId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? bookingId;
  final String? providerPaymentId;
  final String? providerStatus;
  final String? failureCode;
  final String? failureReason;
  final String? reconciliationReason;
  final DateTime? authorizedAt;
  final DateTime? capturedAt;
  final DateTime? lastVerifiedAt;

  bool get isCaptured => status == 'CAPTURED';
  bool get isPending =>
      status == 'PENDING' ||
      status == 'PENDING_VERIFICATION' ||
      status == 'AUTHORIZED';
  bool get isOrderReady => status == 'ORDER_READY' || status == 'CREATED';
  bool get isFailed => status == 'FAILED' || status == 'CANCELLED';
  bool get isReconciliationRequired => status == 'RECONCILIATION_REQUIRED';
  bool get isLateUnreconciled => status == 'LATE_UNRECONCILED';

  String get purposeLabel => switch (purpose.trim().toUpperCase()) {
    'ADVANCE' => 'Advance',
    'BALANCE' => 'Balance',
    _ => purpose,
  };

  String get providerLabel => switch (provider) {
    'fake' => 'Test gateway (fake)',
    'razorpay' => 'Razorpay (test mode)',
    _ => provider,
  };

  String get statusLabel => switch (status) {
    'CREATED' => 'Order created',
    'ORDER_READY' => 'Order ready',
    'PENDING' || 'PENDING_VERIFICATION' => 'Pending server verification',
    'AUTHORIZED' => 'Authorized — waiting for capture',
    'CAPTURED' => provider == 'fake' ? 'Captured (test)' : 'Captured',
    'FAILED' => 'Failed',
    'CANCELLED' => 'Cancelled',
    'RECONCILIATION_REQUIRED' => 'Reconciliation required',
    'LATE_UNRECONCILED' => 'Captured late — refund requested',
    _ => status,
  };

  String get statusDetail => switch (status) {
    'ORDER_READY' => 'Checkout order created; no payment has been captured.',
    'PENDING' ||
    'PENDING_VERIFICATION' => 'The server has not confirmed capture yet.',
    'AUTHORIZED' => 'Payment is authorized but not captured yet.',
    'CAPTURED' => 'The server verified and captured this payment.',
    'FAILED' => 'No money was captured for this attempt.',
    'RECONCILIATION_REQUIRED' =>
      'Payment status is being checked with the provider. Do not retry '
          'blindly.',
    'LATE_UNRECONCILED' =>
      'Captured after the booking was no longer eligible; a refund was '
          'requested.',
    _ => 'Status is updated by the server.',
  };

  BookingAttemptModel copyWith({
    String? status,
    String? providerOrderId,
    DateTime? updatedAt,
    String? providerPaymentId,
    String? providerStatus,
    String? failureCode,
    String? failureReason,
    String? reconciliationReason,
    DateTime? authorizedAt,
    DateTime? capturedAt,
    DateTime? lastVerifiedAt,
  }) {
    return BookingAttemptModel(
      id: id,
      purpose: purpose,
      amountPaise: amountPaise,
      currency: currency,
      status: status ?? this.status,
      provider: provider,
      providerOrderId: providerOrderId ?? this.providerOrderId,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      bookingId: bookingId,
      providerPaymentId: providerPaymentId ?? this.providerPaymentId,
      providerStatus: providerStatus ?? this.providerStatus,
      failureCode: failureCode ?? this.failureCode,
      failureReason: failureReason ?? this.failureReason,
      reconciliationReason: reconciliationReason ?? this.reconciliationReason,
      authorizedAt: authorizedAt ?? this.authorizedAt,
      capturedAt: capturedAt ?? this.capturedAt,
      lastVerifiedAt: lastVerifiedAt ?? this.lastVerifiedAt,
    );
  }

  factory BookingAttemptModel.fromJson(Map<String, dynamic> json) {
    return BookingAttemptModel(
      id: json['id'] as String? ?? '',
      purpose: json['purpose'] as String? ?? '',
      amountPaise: (json['amount_paise'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? 'INR',
      status: json['status'] as String? ?? 'CREATED',
      provider: json['provider'] as String? ?? 'fake',
      providerOrderId: json['provider_order_id'] as String?,
      createdAt: _parseTs(json['created_at']),
      updatedAt: _parseTs(json['updated_at']),
      bookingId: json['booking_id'] as String?,
      providerPaymentId: json['provider_payment_id'] as String?,
      providerStatus: json['provider_status'] as String?,
      failureCode: json['failure_code'] as String?,
      failureReason: json['failure_reason'] as String?,
      reconciliationReason: json['reconciliation_reason'] as String?,
      authorizedAt: _parseOptionalTs(json['authorized_at']),
      capturedAt: _parseOptionalTs(json['captured_at']),
      lastVerifiedAt: _parseOptionalTs(json['last_verified_at']),
    );
  }
}

/// Dispute case summary returned inside the role-safe booking projection.
class BookingDisputeModel {
  const BookingDisputeModel({
    required this.id,
    required this.category,
    required this.details,
    required this.status,
    required this.previousStatus,
    this.resolution,
    required this.createdAt,
    required this.updatedAt,
    this.resolvedAt,
    this.assignedTo,
    this.resolvedBy,
  });

  final String id;
  final String category;
  final String details;
  final String status;
  final String previousStatus;
  final String? resolution;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? resolvedAt;
  final String? assignedTo;
  final String? resolvedBy;

  String get statusLabel => switch (status) {
    'OPEN' => 'Open',
    'UNDER_REVIEW' => 'Under review',
    'RESOLVED' => 'Resolved',
    _ => status,
  };

  factory BookingDisputeModel.fromJson(Map<String, dynamic> json) {
    return BookingDisputeModel(
      id: json['id'] as String? ?? '',
      category: json['category'] as String? ?? 'OTHER',
      details: json['details'] as String? ?? '',
      status: json['status'] as String? ?? 'OPEN',
      previousStatus: json['previous_status'] as String? ?? '',
      resolution: json['resolution'] as String?,
      createdAt: _parseTs(json['created_at']),
      updatedAt: _parseTs(json['updated_at']),
      resolvedAt: json['resolved_at'] == null
          ? null
          : _parseTs(json['resolved_at']),
      assignedTo: json['assigned_to'] as String?,
      resolvedBy: json['resolved_by'] as String?,
    );
  }
}

DateTime? _parseOptionalTs(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value)?.toUtc();
}

DateTime _parseTs(Object? value) {
  if (value is! String || value.isEmpty) {
    return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  }
  return DateTime.tryParse(value)?.toUtc() ??
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
}

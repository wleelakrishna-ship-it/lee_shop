import 'work_booking_engine_models.dart';
import 'work_booking_model.dart';

/// Phase 5 least-privilege admin permissions managed server-side in
/// `public.work_admin_permissions` (service-role RPC only).
abstract final class AdminPermissions {
  static const String verificationReview = 'verification.review';
  static const String bookingSupport = 'booking.support';
  static const String refundRequest = 'refund.request';
  static const String refundApprove = 'refund.approve';
  static const String paymentReconcile = 'payment.reconcile';
  static const String categoryManage = 'category.manage';
  static const String auditRead = 'audit.read';

  static const List<String> all = <String>[
    verificationReview,
    bookingSupport,
    refundRequest,
    refundApprove,
    paymentReconcile,
    categoryManage,
    auditRead,
  ];

  static String label(String permission) => switch (permission) {
    verificationReview => 'Worker verification',
    bookingSupport => 'Booking support',
    refundRequest => 'Refund request',
    refundApprove => 'Refund approval',
    paymentReconcile => 'Payment reconciliation',
    categoryManage => 'Category management',
    auditRead => 'Audit log',
    _ => permission,
  };
}

/// Server-resolved admin identity and granted permissions.
class AdminContext {
  const AdminContext({required this.isAdmin, required this.permissions});

  static const AdminContext signedOut = AdminContext(
    isAdmin: false,
    permissions: <String>{},
  );

  final bool isAdmin;
  final Set<String> permissions;

  bool can(String permission) => isAdmin && permissions.contains(permission);

  bool get hasAnyAdminPermission => isAdmin && permissions.isNotEmpty;

  List<String> get sortedPermissions {
    final List<String> sorted = permissions.toList()..sort();
    return List<String>.unmodifiable(sorted);
  }

  factory AdminContext.fromJson(Map<String, dynamic> json) {
    final bool admin = json['is_admin'] as bool? ?? false;
    final Object? raw = json['permissions'];
    final Set<String> perms = <String>{};
    if (admin && raw is List) {
      for (final Object? entry in raw) {
        if (entry is String && entry.trim().isNotEmpty) {
          perms.add(entry.trim());
        }
      }
    }
    return AdminContext(
      isAdmin: admin,
      permissions: Set<String>.unmodifiable(perms),
    );
  }
}

/// One row from `work_hire_admin_list_bookings`.
class AdminBookingListItem {
  const AdminBookingListItem({
    required this.id,
    required this.status,
    required this.engineVersion,
    required this.customerName,
    required this.workerName,
    required this.workerPrimarySkill,
    required this.workDate,
    required this.numberOfDays,
    required this.totalPaise,
    required this.currency,
    required this.serviceTitle,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    required this.disputed,
    required this.reconciliationRequired,
    required this.refundPending,
  });

  final String id;
  final String status;
  final String engineVersion;
  final String customerName;
  final String workerName;
  final String workerPrimarySkill;
  final DateTime? workDate;
  final int numberOfDays;
  final int totalPaise;
  final String currency;
  final String serviceTitle;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool disputed;
  final bool reconciliationRequired;
  final bool refundPending;

  factory AdminBookingListItem.fromJson(Map<String, dynamic> json) {
    return AdminBookingListItem(
      id: json['id'] as String? ?? '',
      status: json['status'] as String? ?? '',
      engineVersion: json['engine_version'] as String? ?? 'legacy',
      customerName: json['customer_name'] as String? ?? '',
      workerName: json['worker_name'] as String? ?? '',
      workerPrimarySkill: json['worker_primary_skill'] as String? ?? '',
      workDate: _parseOptionalDate(json['work_date']),
      numberOfDays: (json['number_of_days'] as num?)?.toInt() ?? 0,
      totalPaise: (json['total_paise'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? 'INR',
      serviceTitle: json['service_title'] as String? ?? '',
      version: (json['version'] as num?)?.toInt() ?? 1,
      createdAt: _parseTs(json['created_at']),
      updatedAt: _parseTs(json['updated_at']),
      disputed: json['disputed'] as bool? ?? false,
      reconciliationRequired: json['reconciliation_required'] as bool? ?? false,
      refundPending: json['refund_pending'] as bool? ?? false,
    );
  }
}

class AdminBookingListResult {
  const AdminBookingListResult({required this.items, required this.hasMore});

  final List<AdminBookingListItem> items;
  final bool hasMore;

  factory AdminBookingListResult.fromJson(Map<String, dynamic> json) {
    return AdminBookingListResult(
      items: _parseList(
        json['items'],
        (Map<String, dynamic> row) => AdminBookingListItem.fromJson(row),
      ),
      hasMore: json['has_more'] as bool? ?? false,
    );
  }
}

/// Flags computed server-side for an admin booking detail.
class AdminBookingFlags {
  const AdminBookingFlags({
    required this.disputed,
    required this.reconciliationRequired,
    required this.refundPending,
    required this.isOwnBooking,
  });

  static const AdminBookingFlags none = AdminBookingFlags(
    disputed: false,
    reconciliationRequired: false,
    refundPending: false,
    isOwnBooking: false,
  );

  final bool disputed;
  final bool reconciliationRequired;
  final bool refundPending;
  final bool isOwnBooking;

  factory AdminBookingFlags.fromJson(Map<String, dynamic> json) {
    return AdminBookingFlags(
      disputed: json['disputed'] as bool? ?? false,
      reconciliationRequired: json['reconciliation_required'] as bool? ?? false,
      refundPending: json['refund_pending'] as bool? ?? false,
      isOwnBooking: json['is_own_booking'] as bool? ?? false,
    );
  }
}

/// Exact address/contact/notes shown only to `booking.support` personnel.
class AdminPrivateDetails {
  const AdminPrivateDetails({
    required this.locality,
    required this.serviceAddress,
    required this.contactNumber,
    required this.taskNotes,
  });

  final String locality;
  final String serviceAddress;
  final String contactNumber;
  final String taskNotes;

  factory AdminPrivateDetails.fromJson(Map<String, dynamic> json) {
    return AdminPrivateDetails(
      locality: json['locality'] as String? ?? '',
      serviceAddress: json['service_address'] as String? ?? '',
      contactNumber: json['contact_number'] as String? ?? '',
      taskNotes: json['task_notes'] as String? ?? '',
    );
  }
}

/// One outbox row summary inside an admin booking detail.
class AdminBookingNotification {
  const AdminBookingNotification({
    required this.id,
    required this.userId,
    required this.templateKey,
    required this.status,
    required this.attempts,
    required this.createdAt,
    this.processedAt,
  });

  final String id;
  final String userId;
  final String templateKey;
  final String status;
  final int attempts;
  final DateTime? createdAt;
  final DateTime? processedAt;

  factory AdminBookingNotification.fromJson(Map<String, dynamic> json) {
    return AdminBookingNotification(
      id: json['id'] as String? ?? '',
      userId: json['user_id'] as String? ?? '',
      templateKey: json['template_key'] as String? ?? '',
      status: json['status'] as String? ?? '',
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      createdAt: _parseOptionalTs(json['created_at']),
      processedAt: _parseOptionalTs(json['processed_at']),
    );
  }
}

/// Full permission-gated booking support detail.
class AdminBookingDetail {
  const AdminBookingDetail({
    required this.booking,
    required this.exactDetailsVisible,
    this.privateDetails,
    required this.flags,
    required this.timeline,
    required this.obligations,
    required this.attempts,
    required this.refunds,
    required this.disputes,
    required this.notifications,
    required this.permissions,
  });

  final WorkBookingModel booking;
  final bool exactDetailsVisible;
  final AdminPrivateDetails? privateDetails;
  final AdminBookingFlags flags;
  final List<BookingTimelineEntry> timeline;
  final List<BookingObligationModel> obligations;
  final List<BookingAttemptModel> attempts;
  final List<BookingRefundModel> refunds;
  final List<AdminDisputeItem> disputes;
  final List<AdminBookingNotification> notifications;
  final AdminContext permissions;

  factory AdminBookingDetail.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> bookingJson = _asMap(json['booking']);
    final Object? rawPrivate = bookingJson['private_details'];
    final Object? rawFlags = bookingJson['flags'];
    final Object? rawPermissions = json['permissions'];
    return AdminBookingDetail(
      booking: WorkBookingModel.fromJson(bookingJson),
      exactDetailsVisible:
          bookingJson['exact_details_visible'] as bool? ?? false,
      privateDetails: rawPrivate is Map
          ? AdminPrivateDetails.fromJson(Map<String, dynamic>.from(rawPrivate))
          : null,
      flags: rawFlags is Map
          ? AdminBookingFlags.fromJson(Map<String, dynamic>.from(rawFlags))
          : AdminBookingFlags.none,
      timeline: _parseList(
        json['timeline'],
        (Map<String, dynamic> row) => BookingTimelineEntry.fromJson(row),
      ),
      obligations: _parseList(
        json['obligations'],
        (Map<String, dynamic> row) => BookingObligationModel.fromJson(row),
      ),
      attempts: _parseList(
        json['attempts'],
        (Map<String, dynamic> row) => BookingAttemptModel.fromJson(row),
      ),
      refunds: _parseList(
        json['refunds'],
        (Map<String, dynamic> row) => BookingRefundModel.fromJson(row),
      ),
      disputes: _parseList(
        json['disputes'],
        (Map<String, dynamic> row) => AdminDisputeItem.fromJson(row),
      ),
      notifications: _parseList(
        json['notifications'],
        (Map<String, dynamic> row) => AdminBookingNotification.fromJson(row),
      ),
      permissions: rawPermissions is Map
          ? AdminContext.fromJson(Map<String, dynamic>.from(rawPermissions))
          : AdminContext.signedOut,
    );
  }
}

/// One payment attempt row from `work_hire_admin_list_payments`.
class AdminPaymentItem {
  const AdminPaymentItem({
    required this.id,
    required this.bookingId,
    required this.purpose,
    required this.amountPaise,
    required this.currency,
    required this.provider,
    this.providerOrderId,
    this.providerPaymentId,
    this.providerStatus,
    required this.status,
    this.failureCode,
    this.failureReason,
    this.reconciliationReason,
    this.authorizedAt,
    this.capturedAt,
    this.lastVerifiedAt,
    required this.createdAt,
    required this.updatedAt,
    required this.bookingStatus,
    required this.customerName,
    required this.workerName,
    required this.hasOpenCase,
  });

  final String id;
  final String bookingId;
  final String purpose;
  final int amountPaise;
  final String currency;
  final String provider;
  final String? providerOrderId;
  final String? providerPaymentId;
  final String? providerStatus;
  final String status;
  final String? failureCode;
  final String? failureReason;
  final String? reconciliationReason;
  final DateTime? authorizedAt;
  final DateTime? capturedAt;
  final DateTime? lastVerifiedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String bookingStatus;
  final String customerName;
  final String workerName;
  final bool hasOpenCase;

  String get statusLabel => BookingAttemptModel(
    id: id,
    purpose: purpose,
    amountPaise: amountPaise,
    currency: currency,
    status: status,
    provider: provider,
    providerOrderId: providerOrderId,
    createdAt: createdAt,
    updatedAt: updatedAt,
  ).statusLabel;

  factory AdminPaymentItem.fromJson(Map<String, dynamic> json) {
    return AdminPaymentItem(
      id: json['id'] as String? ?? '',
      bookingId: json['booking_id'] as String? ?? '',
      purpose: json['purpose'] as String? ?? '',
      amountPaise: (json['amount_paise'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? 'INR',
      provider: json['provider'] as String? ?? '',
      providerOrderId: json['provider_order_id'] as String?,
      providerPaymentId: json['provider_payment_id'] as String?,
      providerStatus: json['provider_status'] as String?,
      status: json['status'] as String? ?? '',
      failureCode: json['failure_code'] as String?,
      failureReason: json['failure_reason'] as String?,
      reconciliationReason: json['reconciliation_reason'] as String?,
      authorizedAt: _parseOptionalTs(json['authorized_at']),
      capturedAt: _parseOptionalTs(json['captured_at']),
      lastVerifiedAt: _parseOptionalTs(json['last_verified_at']),
      createdAt: _parseTs(json['created_at']),
      updatedAt: _parseTs(json['updated_at']),
      bookingStatus: json['booking_status'] as String? ?? '',
      customerName: json['customer_name'] as String? ?? '',
      workerName: json['worker_name'] as String? ?? '',
      hasOpenCase: json['has_open_case'] as bool? ?? false,
    );
  }
}

class AdminPaymentListResult {
  const AdminPaymentListResult({
    required this.items,
    required this.hasMore,
    required this.paymentMode,
    required this.payoutsEnabled,
  });

  final List<AdminPaymentItem> items;
  final bool hasMore;
  final String paymentMode;
  final bool payoutsEnabled;

  factory AdminPaymentListResult.fromJson(Map<String, dynamic> json) {
    return AdminPaymentListResult(
      items: _parseList(
        json['items'],
        (Map<String, dynamic> row) => AdminPaymentItem.fromJson(row),
      ),
      hasMore: json['has_more'] as bool? ?? false,
      paymentMode: json['payment_mode'] as String? ?? 'test',
      payoutsEnabled: json['payouts_enabled'] as bool? ?? false,
    );
  }
}

/// One reconciliation case row from `work_hire_admin_list_reconciliation_cases`.
class AdminReconciliationCase {
  const AdminReconciliationCase({
    required this.id,
    required this.bookingId,
    this.paymentAttemptId,
    this.refundObligationId,
    this.gatewayEventId,
    required this.provider,
    required this.kind,
    this.providerPaymentId,
    this.providerRefundId,
    required this.amountPaise,
    this.details,
    required this.status,
    this.resolutionNote,
    this.resolvedBy,
    this.resolvedAt,
    required this.createdAt,
    required this.updatedAt,
    required this.bookingStatus,
    required this.customerName,
    required this.workerName,
  });

  final String id;
  final String bookingId;
  final String? paymentAttemptId;
  final String? refundObligationId;
  final String? gatewayEventId;
  final String provider;
  final String kind;
  final String? providerPaymentId;
  final String? providerRefundId;
  final int amountPaise;
  final String? details;
  final String status;
  final String? resolutionNote;
  final String? resolvedBy;
  final DateTime? resolvedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String bookingStatus;
  final String customerName;
  final String workerName;

  bool get isOpen => status == 'OPEN';

  factory AdminReconciliationCase.fromJson(Map<String, dynamic> json) {
    return AdminReconciliationCase(
      id: json['id'] as String? ?? '',
      bookingId: json['booking_id'] as String? ?? '',
      paymentAttemptId: json['payment_attempt_id'] as String?,
      refundObligationId: json['refund_obligation_id'] as String?,
      gatewayEventId: json['gateway_event_id'] as String?,
      provider: json['provider'] as String? ?? '',
      kind: json['kind'] as String? ?? '',
      providerPaymentId: json['provider_payment_id'] as String?,
      providerRefundId: json['provider_refund_id'] as String?,
      amountPaise: (json['amount_paise'] as num?)?.toInt() ?? 0,
      details: json['details'] as String?,
      status: json['status'] as String? ?? '',
      resolutionNote: json['resolution_note'] as String?,
      resolvedBy: json['resolved_by'] as String?,
      resolvedAt: _parseOptionalTs(json['resolved_at']),
      createdAt: _parseTs(json['created_at']),
      updatedAt: _parseTs(json['updated_at']),
      bookingStatus: json['booking_status'] as String? ?? '',
      customerName: json['customer_name'] as String? ?? '',
      workerName: json['worker_name'] as String? ?? '',
    );
  }
}

class AdminReconciliationCaseListResult {
  const AdminReconciliationCaseListResult({
    required this.items,
    required this.hasMore,
  });

  final List<AdminReconciliationCase> items;
  final bool hasMore;

  factory AdminReconciliationCaseListResult.fromJson(
    Map<String, dynamic> json,
  ) {
    return AdminReconciliationCaseListResult(
      items: _parseList(
        json['items'],
        (Map<String, dynamic> row) => AdminReconciliationCase.fromJson(row),
      ),
      hasMore: json['has_more'] as bool? ?? false,
    );
  }
}

/// One refund obligation row from `work_hire_admin_list_refunds`.
class AdminRefundItem {
  const AdminRefundItem({
    required this.id,
    required this.bookingId,
    this.paymentAttemptId,
    required this.amountPaise,
    required this.reason,
    required this.status,
    required this.provider,
    this.providerPaymentId,
    this.providerRefundId,
    this.providerStatus,
    this.operationKey,
    this.failureReason,
    required this.attemptCount,
    this.requestedBy,
    this.approvedBy,
    this.approvedAt,
    this.approvalNote,
    required this.createdAt,
    required this.updatedAt,
    this.processedAt,
    required this.bookingStatus,
    required this.customerName,
    required this.workerName,
    required this.needsApproval,
    required this.canApprove,
  });

  final String id;
  final String bookingId;
  final String? paymentAttemptId;
  final int amountPaise;
  final String reason;
  final String status;
  final String provider;
  final String? providerPaymentId;
  final String? providerRefundId;
  final String? providerStatus;
  final String? operationKey;
  final String? failureReason;
  final int attemptCount;
  final String? requestedBy;
  final String? approvedBy;
  final DateTime? approvedAt;
  final String? approvalNote;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? processedAt;
  final String bookingStatus;
  final String customerName;
  final String workerName;
  final bool needsApproval;
  final bool canApprove;

  String get statusLabel => BookingRefundModel(
    id: id,
    amountPaise: amountPaise,
    reason: reason,
    status: status,
    createdAt: createdAt,
    updatedAt: updatedAt,
  ).statusLabel;

  factory AdminRefundItem.fromJson(Map<String, dynamic> json) {
    return AdminRefundItem(
      id: json['id'] as String? ?? '',
      bookingId: json['booking_id'] as String? ?? '',
      paymentAttemptId: json['payment_attempt_id'] as String?,
      amountPaise: (json['amount_paise'] as num?)?.toInt() ?? 0,
      reason: json['reason'] as String? ?? '',
      status: json['status'] as String? ?? '',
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
      createdAt: _parseTs(json['created_at']),
      updatedAt: _parseTs(json['updated_at']),
      processedAt: _parseOptionalTs(json['processed_at']),
      bookingStatus: json['booking_status'] as String? ?? '',
      customerName: json['customer_name'] as String? ?? '',
      workerName: json['worker_name'] as String? ?? '',
      needsApproval: json['needs_approval'] as bool? ?? false,
      canApprove: json['can_approve'] as bool? ?? false,
    );
  }
}

class AdminRefundListResult {
  const AdminRefundListResult({required this.items, required this.hasMore});

  final List<AdminRefundItem> items;
  final bool hasMore;

  factory AdminRefundListResult.fromJson(Map<String, dynamic> json) {
    return AdminRefundListResult(
      items: _parseList(
        json['items'],
        (Map<String, dynamic> row) => AdminRefundItem.fromJson(row),
      ),
      hasMore: json['has_more'] as bool? ?? false,
    );
  }
}

/// Result of `work_hire_admin_approve_refund`.
class AdminRefundApprovalResult {
  const AdminRefundApprovalResult({
    required this.id,
    required this.bookingId,
    required this.status,
    this.requestedBy,
    this.approvedBy,
    this.approvedAt,
    this.approvalNote,
  });

  final String id;
  final String bookingId;
  final String status;
  final String? requestedBy;
  final String? approvedBy;
  final DateTime? approvedAt;
  final String? approvalNote;

  factory AdminRefundApprovalResult.fromJson(Map<String, dynamic> json) {
    return AdminRefundApprovalResult(
      id: json['id'] as String? ?? '',
      bookingId: json['booking_id'] as String? ?? '',
      status: json['status'] as String? ?? '',
      requestedBy: json['requested_by'] as String?,
      approvedBy: json['approved_by'] as String?,
      approvedAt: _parseOptionalTs(json['approved_at']),
      approvalNote: json['approval_note'] as String?,
    );
  }
}

/// One dispute row from `work_hire_admin_list_disputes` / assign RPC.
class AdminDisputeItem {
  const AdminDisputeItem({
    required this.id,
    required this.bookingId,
    required this.openedBy,
    required this.category,
    required this.details,
    required this.status,
    required this.previousStatus,
    this.resolution,
    this.assignedTo,
    this.resolvedBy,
    this.resolvedAt,
    required this.createdAt,
    required this.updatedAt,
    this.bookingStatus = '',
    this.customerName = '',
    this.workerName = '',
    this.workerPrimarySkill = '',
    this.totalPaise = 0,
    this.currency = 'INR',
    this.assignedName,
  });

  final String id;
  final String bookingId;
  final String openedBy;
  final String category;
  final String details;
  final String status;
  final String previousStatus;
  final String? resolution;
  final String? assignedTo;
  final String? resolvedBy;
  final DateTime? resolvedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String bookingStatus;
  final String customerName;
  final String workerName;
  final String workerPrimarySkill;
  final int totalPaise;
  final String currency;
  final String? assignedName;

  bool get isResolved => status == 'RESOLVED';

  String get statusLabel => switch (status) {
    'OPEN' => 'Open',
    'UNDER_REVIEW' => 'Under review',
    'RESOLVED' => 'Resolved',
    _ => status,
  };

  factory AdminDisputeItem.fromJson(Map<String, dynamic> json) {
    return AdminDisputeItem(
      id: json['id'] as String? ?? '',
      bookingId: json['booking_id'] as String? ?? '',
      openedBy: json['opened_by'] as String? ?? '',
      category: json['category'] as String? ?? '',
      details: json['details'] as String? ?? '',
      status: json['status'] as String? ?? '',
      previousStatus: json['previous_status'] as String? ?? '',
      resolution: json['resolution'] as String?,
      assignedTo: json['assigned_to'] as String?,
      resolvedBy: json['resolved_by'] as String?,
      resolvedAt: _parseOptionalTs(json['resolved_at']),
      createdAt: _parseTs(json['created_at']),
      updatedAt: _parseTs(json['updated_at']),
      bookingStatus: json['booking_status'] as String? ?? '',
      customerName: json['customer_name'] as String? ?? '',
      workerName: json['worker_name'] as String? ?? '',
      workerPrimarySkill: json['worker_primary_skill'] as String? ?? '',
      totalPaise: (json['total_paise'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? 'INR',
      assignedName: json['assigned_name'] as String?,
    );
  }
}

class AdminDisputeListResult {
  const AdminDisputeListResult({required this.items, required this.hasMore});

  final List<AdminDisputeItem> items;
  final bool hasMore;

  factory AdminDisputeListResult.fromJson(Map<String, dynamic> json) {
    return AdminDisputeListResult(
      items: _parseList(
        json['items'],
        (Map<String, dynamic> row) => AdminDisputeItem.fromJson(row),
      ),
      hasMore: json['has_more'] as bool? ?? false,
    );
  }
}

/// Settings block of `work_hire_admin_list_payout_readiness`.
class AdminPayoutSettings {
  const AdminPayoutSettings({
    required this.provider,
    required this.paymentMode,
    required this.livePaymentsEnabled,
    required this.payoutsEnabled,
  });

  final String provider;
  final String paymentMode;
  final bool livePaymentsEnabled;
  final bool payoutsEnabled;

  factory AdminPayoutSettings.fromJson(Map<String, dynamic> json) {
    return AdminPayoutSettings(
      provider: json['provider'] as String? ?? 'razorpay',
      paymentMode: json['payment_mode'] as String? ?? 'test',
      livePaymentsEnabled: json['live_payments_enabled'] as bool? ?? false,
      payoutsEnabled: json['payouts_enabled'] as bool? ?? false,
    );
  }
}

/// Privacy notice: no identity/bank documents are collected (D8 deferred).
class AdminPayoutPrivacyNotice {
  const AdminPayoutPrivacyNotice({
    required this.identityDocumentsCollected,
    required this.bankDocumentsCollected,
    required this.onboardingStatus,
  });

  final bool identityDocumentsCollected;
  final bool bankDocumentsCollected;
  final String onboardingStatus;

  factory AdminPayoutPrivacyNotice.fromJson(Map<String, dynamic> json) {
    return AdminPayoutPrivacyNotice(
      identityDocumentsCollected:
          json['identity_documents_collected'] as bool? ?? false,
      bankDocumentsCollected:
          json['bank_documents_collected'] as bool? ?? false,
      onboardingStatus:
          json['onboarding_status'] as String? ??
          'DEFERRED_NO_DOCUMENT_COLLECTION',
    );
  }
}

/// One completed booking row in payout readiness (estimate only).
class AdminPayoutReadinessItem {
  const AdminPayoutReadinessItem({
    required this.bookingId,
    required this.bookingStatus,
    this.workerProfileId,
    required this.workerName,
    required this.workerPrimarySkill,
    required this.customerName,
    this.completedAt,
    required this.version,
    required this.capturedPaise,
    required this.refundedPaise,
    required this.commissionPaise,
    required this.estimatedWorkerSharePaise,
    this.onboardingRef,
    required this.onboardingStatus,
    required this.transferStatus,
    required this.note,
  });

  final String bookingId;
  final String bookingStatus;
  final String? workerProfileId;
  final String workerName;
  final String workerPrimarySkill;
  final String customerName;
  final DateTime? completedAt;
  final int version;
  final int capturedPaise;
  final int refundedPaise;
  final int commissionPaise;
  final int estimatedWorkerSharePaise;
  final String? onboardingRef;
  final String onboardingStatus;
  final String transferStatus;
  final String note;

  factory AdminPayoutReadinessItem.fromJson(Map<String, dynamic> json) {
    return AdminPayoutReadinessItem(
      bookingId: json['booking_id'] as String? ?? '',
      bookingStatus: json['booking_status'] as String? ?? '',
      workerProfileId: json['worker_profile_id'] as String?,
      workerName: json['worker_name'] as String? ?? '',
      workerPrimarySkill: json['worker_primary_skill'] as String? ?? '',
      customerName: json['customer_name'] as String? ?? '',
      completedAt: _parseOptionalTs(json['completed_at']),
      version: (json['version'] as num?)?.toInt() ?? 1,
      capturedPaise: (json['captured_paise'] as num?)?.toInt() ?? 0,
      refundedPaise: (json['refunded_paise'] as num?)?.toInt() ?? 0,
      commissionPaise: (json['commission_paise'] as num?)?.toInt() ?? 0,
      estimatedWorkerSharePaise:
          (json['estimated_worker_share_paise'] as num?)?.toInt() ?? 0,
      onboardingRef: json['onboarding_ref'] as String?,
      onboardingStatus:
          json['onboarding_status'] as String? ??
          'DEFERRED_NO_DOCUMENT_COLLECTION',
      transferStatus: json['transfer_status'] as String? ?? 'NOT_ELIGIBLE',
      note: json['note'] as String? ?? 'estimate_only',
    );
  }
}

/// Read-only payout readiness projection.
class AdminPayoutReadiness {
  const AdminPayoutReadiness({
    required this.settings,
    required this.privacyNotice,
    required this.items,
    required this.hasMore,
  });

  final AdminPayoutSettings settings;
  final AdminPayoutPrivacyNotice privacyNotice;
  final List<AdminPayoutReadinessItem> items;
  final bool hasMore;

  factory AdminPayoutReadiness.fromJson(Map<String, dynamic> json) {
    final Object? rawSettings = json['settings'];
    final Object? rawNotice = json['privacy_notice'];
    return AdminPayoutReadiness(
      settings: rawSettings is Map
          ? AdminPayoutSettings.fromJson(Map<String, dynamic>.from(rawSettings))
          : const AdminPayoutSettings(
              provider: 'razorpay',
              paymentMode: 'test',
              livePaymentsEnabled: false,
              payoutsEnabled: false,
            ),
      privacyNotice: rawNotice is Map
          ? AdminPayoutPrivacyNotice.fromJson(
              Map<String, dynamic>.from(rawNotice),
            )
          : const AdminPayoutPrivacyNotice(
              identityDocumentsCollected: false,
              bankDocumentsCollected: false,
              onboardingStatus: 'DEFERRED_NO_DOCUMENT_COLLECTION',
            ),
      items: _parseList(
        json['items'],
        (Map<String, dynamic> row) => AdminPayoutReadinessItem.fromJson(row),
      ),
      hasMore: json['has_more'] as bool? ?? false,
    );
  }
}

/// One append-only, redacted admin audit entry.
class AdminAuditLogEntry {
  const AdminAuditLogEntry({
    required this.id,
    this.actorId,
    this.actorName,
    required this.action,
    required this.targetType,
    required this.targetId,
    this.reason,
    required this.correlationId,
    required this.metadata,
    required this.createdAt,
  });

  final int id;
  final String? actorId;
  final String? actorName;
  final String action;
  final String targetType;
  final String targetId;
  final String? reason;
  final String correlationId;
  final Map<String, dynamic> metadata;
  final DateTime createdAt;

  factory AdminAuditLogEntry.fromJson(Map<String, dynamic> json) {
    final Object? rawMetadata = json['metadata'];
    return AdminAuditLogEntry(
      id: (json['id'] as num?)?.toInt() ?? 0,
      actorId: json['actor_id'] as String?,
      actorName: json['actor_name'] as String?,
      action: json['action'] as String? ?? '',
      targetType: json['target_type'] as String? ?? '',
      targetId: json['target_id'] as String? ?? '',
      reason: json['reason'] as String?,
      correlationId: json['correlation_id'] as String? ?? '',
      metadata: rawMetadata is Map
          ? Map<String, dynamic>.unmodifiable(
              Map<String, dynamic>.from(rawMetadata),
            )
          : const <String, dynamic>{},
      createdAt: _parseTs(json['created_at']),
    );
  }
}

class AdminAuditLogResult {
  const AdminAuditLogResult({
    required this.items,
    required this.hasMore,
    this.nextBeforeId,
  });

  final List<AdminAuditLogEntry> items;
  final bool hasMore;
  final int? nextBeforeId;

  factory AdminAuditLogResult.fromJson(Map<String, dynamic> json) {
    return AdminAuditLogResult(
      items: _parseList(
        json['items'],
        (Map<String, dynamic> row) => AdminAuditLogEntry.fromJson(row),
      ),
      hasMore: json['has_more'] as bool? ?? false,
      nextBeforeId: (json['next_before_id'] as num?)?.toInt(),
    );
  }
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return const <String, dynamic>{};
}

List<T> _parseList<T>(Object? raw, T Function(Map<String, dynamic> row) parse) {
  if (raw is! List) return <T>[];
  final List<T> rows = <T>[];
  for (final Object? entry in raw) {
    if (entry is Map) {
      rows.add(parse(Map<String, dynamic>.from(entry)));
    }
  }
  return List<T>.unmodifiable(rows);
}

DateTime _parseTs(Object? value) =>
    _parseOptionalTs(value) ??
    DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

DateTime? _parseOptionalTs(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value)?.toUtc();
}

DateTime? _parseOptionalDate(Object? value) {
  if (value is! String || value.isEmpty) return null;
  final DateTime? parsed = DateTime.tryParse(value);
  if (parsed == null) return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

/// Data model for an in-app notification.
class NotificationModel {
  const NotificationModel({
    required this.id,
    required this.userId,
    required this.title,
    required this.body,
    required this.type,
    required this.payload,
    required this.isRead,
    required this.createdAt,
  });

  final String id;
  final String userId;
  final String title;
  final String body;
  final String type;
  final Map<String, dynamic> payload;
  final bool isRead;
  final DateTime createdAt;

  factory NotificationModel.fromJson(Map<String, dynamic> json) {
    final dynamic rawPayload = json['payload'];
    return NotificationModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      title: json['title'] as String? ?? '',
      body: json['body'] as String? ?? '',
      type: json['type'] as String? ?? 'order_placed',
      payload: rawPayload is Map
          ? Map<String, dynamic>.from(rawPayload)
          : const <String, dynamic>{},
      isRead: json['is_read'] as bool? ?? false,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  /// Serverside Work Hire notification types (Phase 5).
  static const Set<String> workHireTypes = <String>{
    'work_hire_booking',
    'work_hire_payment',
    'work_hire_dispute',
    'work_hire_support',
  };

  bool get isWorkHire => workHireTypes.contains(type);

  bool get isWorkHireSupport => type == 'work_hire_support';

  /// Whitelisted, safe Work Hire payload references. Never private details.
  String get workHireBookingId => _payloadString('work_hire_booking_id');
  String get bookingReference => _payloadString('booking_reference');
  String get templateKey => _payloadString('template_key');
  String get workHireDedupKey => _payloadString('work_hire_dedup_key');
  String get workHireStatus => _payloadString('status');
  String get reasonCode => _payloadString('reason_code');
  String get outcome => _payloadString('outcome');
  String get disputeId => _payloadString('dispute_id');
  String get refundStatus => _payloadString('refund_status');

  String _payloadString(String key) {
    final Object? value = payload[key];
    return value is String ? value : '';
  }

  String get orderId => payload['order_id'] as String? ?? '';
  String get orderNumber => payload['order_number'] as String? ?? '';
  String get customerName => payload['customer_name'] as String? ?? '';
  String get customerEmail => payload['customer_email'] as String? ?? '';
  String get fulfillment => payload['fulfillment'] as String? ?? '';
  String get paymentMethod => payload['payment_method'] as String? ?? '';
  int get totalPaise => (payload['total_paise'] as num?)?.toInt() ?? 0;

  List<NotificationItem> get items {
    final dynamic rawItems = payload['items'];
    if (rawItems is! List) return const [];
    return rawItems
        .whereType<Map>()
        .map((e) => NotificationItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }
}

/// One product line inside an order notification.
class NotificationItem {
  const NotificationItem({
    required this.productName,
    required this.quantity,
    required this.unit,
    required this.lineTotalPaise,
  });

  final String productName;
  final double quantity;
  final String unit;
  final int lineTotalPaise;

  factory NotificationItem.fromJson(Map<String, dynamic> json) {
    return NotificationItem(
      productName: json['product_name'] as String? ?? '',
      quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
      unit: json['unit'] as String? ?? '',
      lineTotalPaise: (json['line_total_paise'] as num?)?.toInt() ?? 0,
    );
  }
}

import '../../../../core/models/enums.dart';

/// Data model for an order.
class OrderModel {
  const OrderModel({
    required this.id,
    required this.userId,
    required this.orderNumber,
    required this.status,
    required this.fulfillmentType,
    this.deliveryAddressId,
    this.pickupNotes,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.subtotalPaise,
    required this.deliveryFeePaise,
    required this.totalPaise,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final String orderNumber;
  final OrderStatus status;
  final FulfillmentType fulfillmentType;
  final String? deliveryAddressId;
  final String? pickupNotes;
  final PaymentMethod paymentMethod;
  final PaymentStatus paymentStatus;
  final int subtotalPaise;
  final int deliveryFeePaise;
  final int totalPaise;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory OrderModel.fromJson(Map<String, dynamic> json) {
    return OrderModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      orderNumber: json['order_number'] as String,
      status: _orderStatusFromString(json['status'] as String),
      fulfillmentType: _fulfillmentTypeFromString(
        json['fulfillment_type'] as String,
      ),
      deliveryAddressId: json['delivery_address_id'] as String?,
      pickupNotes: json['pickup_notes'] as String?,
      paymentMethod: _paymentMethodFromString(json['payment_method'] as String),
      paymentStatus: _paymentStatusFromString(json['payment_status'] as String),
      subtotalPaise: (json['subtotal_paise'] as num).toInt(),
      deliveryFeePaise: (json['delivery_fee_paise'] as num).toInt(),
      totalPaise: (json['total_paise'] as num).toInt(),
      notes: json['notes'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'order_number': orderNumber,
    'status': _orderStatusToString(status),
    'fulfillment_type': _fulfillmentTypeToString(fulfillmentType),
    'delivery_address_id': deliveryAddressId,
    'pickup_notes': pickupNotes,
    'payment_method': _paymentMethodToString(paymentMethod),
    'payment_status': _paymentStatusToString(paymentStatus),
    'subtotal_paise': subtotalPaise,
    'delivery_fee_paise': deliveryFeePaise,
    'total_paise': totalPaise,
    'notes': notes,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  OrderModel copyWith({
    OrderStatus? status,
    PaymentStatus? paymentStatus,
    String? notes,
  }) {
    return OrderModel(
      id: id,
      userId: userId,
      orderNumber: orderNumber,
      status: status ?? this.status,
      fulfillmentType: fulfillmentType,
      deliveryAddressId: deliveryAddressId,
      pickupNotes: pickupNotes,
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      subtotalPaise: subtotalPaise,
      deliveryFeePaise: deliveryFeePaise,
      totalPaise: totalPaise,
      notes: notes ?? this.notes,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
    );
  }

  static OrderStatus _orderStatusFromString(String value) {
    switch (value) {
      case 'out_for_delivery':
        return OrderStatus.outForDelivery;
      case 'ready_for_pickup':
        return OrderStatus.readyForPickup;
      case 'picked_up':
        return OrderStatus.pickedUp;
      default:
        return OrderStatus.values.firstWhere(
          (e) => e.name == value,
          orElse: () => OrderStatus.pending,
        );
    }
  }

  static String _orderStatusToString(OrderStatus status) {
    switch (status) {
      case OrderStatus.outForDelivery:
        return 'out_for_delivery';
      case OrderStatus.readyForPickup:
        return 'ready_for_pickup';
      case OrderStatus.pickedUp:
        return 'picked_up';
      default:
        return status.name;
    }
  }

  static FulfillmentType _fulfillmentTypeFromString(String value) {
    return FulfillmentType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => FulfillmentType.delivery,
    );
  }

  static String _fulfillmentTypeToString(FulfillmentType type) {
    return type.name;
  }

  static PaymentMethod _paymentMethodFromString(String value) {
    return PaymentMethod.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PaymentMethod.cod,
    );
  }

  static String _paymentMethodToString(PaymentMethod method) {
    return method.name;
  }

  static PaymentStatus _paymentStatusFromString(String value) {
    return PaymentStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PaymentStatus.pending,
    );
  }

  static String _paymentStatusToString(PaymentStatus status) {
    return status.name;
  }
}

/// Data model for an order line item (price snapshot).
class OrderItemModel {
  const OrderItemModel({
    required this.id,
    required this.orderId,
    required this.productId,
    this.variantId,
    required this.productName,
    required this.unit,
    required this.quantity,
    required this.unitPricePaise,
    required this.lineTotalPaise,
    required this.createdAt,
  });

  final String id;
  final String orderId;
  final String productId;
  final String? variantId;
  final String productName;
  final ProductUnit unit;
  final double quantity;
  final int unitPricePaise;
  final int lineTotalPaise;
  final DateTime createdAt;

  factory OrderItemModel.fromJson(Map<String, dynamic> json) {
    return OrderItemModel(
      id: json['id'] as String,
      orderId: json['order_id'] as String,
      productId: json['product_id'] as String,
      variantId: json['variant_id'] as String?,
      productName: json['product_name'] as String,
      unit: _unitFromString(json['unit'] as String),
      quantity: (json['quantity'] as num).toDouble(),
      unitPricePaise: (json['unit_price_paise'] as num).toInt(),
      lineTotalPaise: (json['line_total_paise'] as num).toInt(),
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'order_id': orderId,
    'product_id': productId,
    'variant_id': variantId,
    'product_name': productName,
    'unit': unit.name,
    'quantity': quantity,
    'unit_price_paise': unitPricePaise,
    'line_total_paise': lineTotalPaise,
    'created_at': createdAt.toIso8601String(),
  };

  static ProductUnit _unitFromString(String value) {
    return ProductUnit.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ProductUnit.piece,
    );
  }
}

/// Data model for a payment record.
class PaymentRecordModel {
  const PaymentRecordModel({
    required this.id,
    required this.orderId,
    required this.method,
    required this.status,
    required this.amountPaise,
    this.upiTransactionId,
    this.upiReference,
    this.paidAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String orderId;
  final PaymentMethod method;
  final PaymentStatus status;
  final int amountPaise;
  final String? upiTransactionId;
  final String? upiReference;
  final DateTime? paidAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory PaymentRecordModel.fromJson(Map<String, dynamic> json) {
    return PaymentRecordModel(
      id: json['id'] as String,
      orderId: json['order_id'] as String,
      method: _paymentMethodFromString(json['method'] as String),
      status: _paymentStatusFromString(json['status'] as String),
      amountPaise: (json['amount_paise'] as num).toInt(),
      upiTransactionId: json['upi_transaction_id'] as String?,
      upiReference: json['upi_reference'] as String?,
      paidAt: json['paid_at'] != null
          ? DateTime.parse(json['paid_at'] as String)
          : null,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'order_id': orderId,
    'method': _paymentMethodToString(method),
    'status': _paymentStatusToString(status),
    'amount_paise': amountPaise,
    'upi_transaction_id': upiTransactionId,
    'upi_reference': upiReference,
    'paid_at': paidAt?.toIso8601String(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  PaymentRecordModel copyWith({
    PaymentMethod? method,
    PaymentStatus? status,
    int? amountPaise,
    String? upiTransactionId,
    String? upiReference,
    DateTime? paidAt,
  }) {
    return PaymentRecordModel(
      id: id,
      orderId: orderId,
      method: method ?? this.method,
      status: status ?? this.status,
      amountPaise: amountPaise ?? this.amountPaise,
      upiTransactionId: upiTransactionId ?? this.upiTransactionId,
      upiReference: upiReference ?? this.upiReference,
      paidAt: paidAt ?? this.paidAt,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
    );
  }

  static PaymentMethod _paymentMethodFromString(String value) {
    return PaymentMethod.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PaymentMethod.cod,
    );
  }

  static String _paymentMethodToString(PaymentMethod method) {
    return method.name;
  }

  static PaymentStatus _paymentStatusFromString(String value) {
    return PaymentStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PaymentStatus.pending,
    );
  }

  static String _paymentStatusToString(PaymentStatus status) {
    return status.name;
  }
}

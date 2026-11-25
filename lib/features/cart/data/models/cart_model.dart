import '../../../../core/models/enums.dart';

/// Data model for a shopping cart.
class CartModel {
  const CartModel({
    required this.id,
    required this.userId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String userId;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory CartModel.fromJson(Map<String, dynamic> json) {
    return CartModel(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}

/// Data model for a cart line item.
class CartItemModel {
  const CartItemModel({
    required this.id,
    required this.cartId,
    required this.productId,
    this.variantId,
    required this.quantity,
    required this.unit,
    required this.addedAt,
  });

  final String id;
  final String cartId;
  final String productId;
  final String? variantId;
  final double quantity;
  final ProductUnit unit;
  final DateTime addedAt;

  factory CartItemModel.fromJson(Map<String, dynamic> json) {
    return CartItemModel(
      id: json['id'] as String,
      cartId: json['cart_id'] as String,
      productId: json['product_id'] as String,
      variantId: json['variant_id'] as String?,
      quantity: (json['quantity'] as num).toDouble(),
      unit: _unitFromString(json['unit'] as String),
      addedAt: DateTime.parse(json['added_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'cart_id': cartId,
    'product_id': productId,
    'variant_id': variantId,
    'quantity': quantity,
    'unit': unit.name,
    'added_at': addedAt.toIso8601String(),
  };

  static ProductUnit _unitFromString(String value) {
    return ProductUnit.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ProductUnit.piece,
    );
  }
}

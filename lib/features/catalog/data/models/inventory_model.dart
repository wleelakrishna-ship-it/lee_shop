/// Data model for product inventory.
class InventoryModel {
  const InventoryModel({
    required this.id,
    required this.productId,
    this.variantId,
    required this.quantity,
    required this.lowStockThreshold,
    required this.updatedAt,
  });

  final String id;
  final String productId;
  final String? variantId;
  final double quantity;
  final double lowStockThreshold;
  final DateTime updatedAt;

  factory InventoryModel.fromJson(Map<String, dynamic> json) {
    return InventoryModel(
      id: json['id'] as String,
      productId: json['product_id'] as String,
      variantId: json['variant_id'] as String?,
      quantity: (json['quantity'] as num).toDouble(),
      lowStockThreshold: (json['low_stock_threshold'] as num).toDouble(),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'product_id': productId,
    'variant_id': variantId,
    'quantity': quantity,
    'low_stock_threshold': lowStockThreshold,
    'updated_at': updatedAt.toIso8601String(),
  };

  bool get isLowStock => quantity <= lowStockThreshold;
}

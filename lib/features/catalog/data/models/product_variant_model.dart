/// Data model for a product variant (e.g., 500g, 1kg).
class ProductVariantModel {
  const ProductVariantModel({
    required this.id,
    required this.productId,
    required this.name,
    this.sku,
    required this.unitQuantity,
    required this.pricePaise,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String productId;
  final String name;
  final String? sku;
  final double unitQuantity;
  final int pricePaise;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory ProductVariantModel.fromJson(Map<String, dynamic> json) {
    return ProductVariantModel(
      id: json['id'] as String,
      productId: json['product_id'] as String,
      name: json['name'] as String,
      sku: json['sku'] as String?,
      unitQuantity: (json['unit_quantity'] as num).toDouble(),
      pricePaise: (json['price_paise'] as num).toInt(),
      isActive: json['is_active'] as bool? ?? true,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'product_id': productId,
    'name': name,
    'sku': sku,
    'unit_quantity': unitQuantity,
    'price_paise': pricePaise,
    'is_active': isActive,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };
}

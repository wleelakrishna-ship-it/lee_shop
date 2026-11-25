/// Data model for a product image.
class ProductImageModel {
  const ProductImageModel({
    required this.id,
    required this.productId,
    required this.storagePath,
    this.altText,
    required this.sortOrder,
    required this.isPrimary,
    required this.createdAt,
  });

  final String id;
  final String productId;
  final String storagePath;
  final String? altText;
  final int sortOrder;
  final bool isPrimary;
  final DateTime createdAt;

  factory ProductImageModel.fromJson(Map<String, dynamic> json) {
    return ProductImageModel(
      id: json['id'] as String,
      productId: json['product_id'] as String,
      storagePath: json['storage_path'] as String,
      altText: json['alt_text'] as String?,
      sortOrder: json['sort_order'] as int? ?? 0,
      isPrimary: json['is_primary'] as bool? ?? false,
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'product_id': productId,
    'storage_path': storagePath,
    'alt_text': altText,
    'sort_order': sortOrder,
    'is_primary': isPrimary,
    'created_at': createdAt.toIso8601String(),
  };
}

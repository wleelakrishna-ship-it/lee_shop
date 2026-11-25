import '../../../../core/models/enums.dart';

/// Data model for a product.
class ProductModel {
  const ProductModel({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.slug,
    this.description,
    required this.pricingType,
    required this.unit,
    required this.pricePaise,
    required this.isActive,
    this.primaryImagePath,
    this.stockQuantity,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String categoryId;
  final String name;
  final String slug;
  final String? description;
  final PricingType pricingType;
  final ProductUnit unit;
  final int pricePaise;
  final bool isActive;

  /// Storage path of the primary image inside the `product-images` bucket.
  final String? primaryImagePath;

  /// Total available quantity. `null` means the product has no inventory row.
  final double? stockQuantity;

  final DateTime createdAt;
  final DateTime updatedAt;

  bool get hasImage => primaryImagePath != null && primaryImagePath!.isNotEmpty;

  bool get inStock => stockQuantity == null || stockQuantity! > 0;

  factory ProductModel.fromJson(Map<String, dynamic> json) {
    String? imagePath;
    final dynamic rawImages = json['product_images'];
    if (rawImages is List && rawImages.isNotEmpty) {
      final List<Map<String, dynamic>> images = rawImages
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (images.isNotEmpty) {
        final Map<String, dynamic> primary = images.firstWhere(
          (e) => e['is_primary'] == true,
          orElse: () => images.first,
        );
        imagePath = primary['storage_path'] as String?;
      }
    }

    double? stock;
    final dynamic rawInventory = json['inventory'];
    if (rawInventory is List && rawInventory.isNotEmpty) {
      final List<Map<String, dynamic>> rows = rawInventory
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (rows.isNotEmpty) {
        stock = (rows.first['quantity'] as num?)?.toDouble();
      }
    } else if (rawInventory is Map) {
      stock = (rawInventory['quantity'] as num?)?.toDouble();
    }

    return ProductModel(
      id: json['id'] as String,
      categoryId: json['category_id'] as String,
      name: json['name'] as String,
      slug: json['slug'] as String,
      description: json['description'] as String?,
      pricingType: _pricingTypeFromString(json['pricing_type'] as String),
      unit: _unitFromString(json['unit'] as String),
      pricePaise: (json['price_paise'] as num).toInt(),
      isActive: json['is_active'] as bool? ?? true,
      primaryImagePath: imagePath,
      stockQuantity: stock,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'category_id': categoryId,
    'name': name,
    'slug': slug,
    'description': description,
    'pricing_type': pricingType.name,
    'unit': unit.name,
    'price_paise': pricePaise,
    'is_active': isActive,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  ProductModel copyWith({
    String? categoryId,
    String? name,
    String? slug,
    String? description,
    PricingType? pricingType,
    ProductUnit? unit,
    int? pricePaise,
    bool? isActive,
    String? primaryImagePath,
    double? stockQuantity,
  }) {
    return ProductModel(
      id: id,
      categoryId: categoryId ?? this.categoryId,
      name: name ?? this.name,
      slug: slug ?? this.slug,
      description: description ?? this.description,
      pricingType: pricingType ?? this.pricingType,
      unit: unit ?? this.unit,
      pricePaise: pricePaise ?? this.pricePaise,
      isActive: isActive ?? this.isActive,
      primaryImagePath: primaryImagePath ?? this.primaryImagePath,
      stockQuantity: stockQuantity ?? this.stockQuantity,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
    );
  }

  static PricingType _pricingTypeFromString(String value) {
    return PricingType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PricingType.piece,
    );
  }

  static ProductUnit _unitFromString(String value) {
    return ProductUnit.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ProductUnit.piece,
    );
  }
}

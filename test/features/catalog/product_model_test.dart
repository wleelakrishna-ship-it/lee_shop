import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/models/enums.dart';
import 'package:lee_shop/features/catalog/data/models/product_model.dart';

void main() {
  Map<String, dynamic> baseJson() => <String, dynamic>{
    'id': 'p1',
    'category_id': 'c1',
    'name': 'Rice',
    'slug': 'rice',
    'description': 'Basmati',
    'pricing_type': 'weight',
    'unit': 'kg',
    'price_paise': 12000,
    'is_active': true,
    'created_at': '2026-01-01T00:00:00.000Z',
    'updated_at': '2026-01-01T00:00:00.000Z',
  };

  group('ProductModel.fromJson', () {
    test('parses primary image and inventory quantity', () {
      final json = baseJson()
        ..['product_images'] = <dynamic>[
          {'storage_path': 'secondary.jpg', 'is_primary': false},
          {'storage_path': 'primary.jpg', 'is_primary': true},
        ]
        ..['inventory'] = <dynamic>[
          {'quantity': 12.5},
        ];

      final product = ProductModel.fromJson(json);

      expect(product.primaryImagePath, 'primary.jpg');
      expect(product.hasImage, isTrue);
      expect(product.stockQuantity, 12.5);
      expect(product.inStock, isTrue);
      expect(product.unit, ProductUnit.kg);
      expect(product.pricingType, PricingType.weight);
    });

    test('falls back to the first image and handles missing inventory', () {
      final json = baseJson()
        ..['product_images'] = <dynamic>[
          {'storage_path': 'only.jpg', 'is_primary': false},
        ];

      final product = ProductModel.fromJson(json);

      expect(product.primaryImagePath, 'only.jpg');
      expect(product.stockQuantity, isNull);
      expect(product.inStock, isTrue);
    });

    test('reports out of stock when quantity is zero', () {
      final json = baseJson()
        ..['inventory'] = <dynamic>[
          {'quantity': 0},
        ];

      final product = ProductModel.fromJson(json);

      expect(product.stockQuantity, 0);
      expect(product.inStock, isFalse);
    });
  });
}

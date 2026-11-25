import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/models/enums.dart';
import 'package:lee_shop/features/cart/data/models/cart_line.dart';
import 'package:lee_shop/features/cart/data/models/cart_model.dart';
import 'package:lee_shop/features/catalog/data/models/product_model.dart';

ProductModel product({
  required ProductUnit unit,
  required int pricePaise,
  double? stock,
}) {
  final DateTime now = DateTime.utc(2026, 1, 1);
  return ProductModel(
    id: 'p1',
    categoryId: 'c1',
    name: 'Test product',
    slug: 'test-product',
    pricingType: unit == ProductUnit.piece
        ? PricingType.piece
        : PricingType.weight,
    unit: unit,
    pricePaise: pricePaise,
    isActive: true,
    stockQuantity: stock,
    createdAt: now,
    updatedAt: now,
  );
}

CartLine line({required ProductUnit unit, required double quantity}) {
  final DateTime now = DateTime.utc(2026, 1, 1);
  return CartLine(
    item: CartItemModel(
      id: 'i1',
      cartId: 'cart1',
      productId: 'p1',
      quantity: quantity,
      unit: unit,
      addedAt: now,
    ),
    product: product(unit: unit, pricePaise: 12550),
  );
}

void main() {
  group('CartLine.lineTotalPaise', () {
    test('multiplies piece quantity by unit price', () {
      expect(line(unit: ProductUnit.piece, quantity: 3).lineTotalPaise, 37650);
    });

    test('supports fractional weight quantities', () {
      expect(line(unit: ProductUnit.kg, quantity: 1.5).lineTotalPaise, 18825);
      expect(
        line(unit: ProductUnit.gram, quantity: 250).lineTotalPaise,
        3137500,
      );
    });
  });
}

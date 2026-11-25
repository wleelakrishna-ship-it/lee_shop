import '../../../catalog/data/models/product_model.dart';
import 'cart_model.dart';

/// A cart line joined with its product details for display and totals.
class CartLine {
  const CartLine({required this.item, required this.product});

  final CartItemModel item;
  final ProductModel product;

  /// Total for this line in paise: quantity × unit price.
  int get lineTotalPaise => (item.quantity * product.pricePaise).round();
}

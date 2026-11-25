import '../models/cart_model.dart';

/// Contract for cart data access.
abstract class CartRepository {
  Future<CartModel?> getCart(String userId);
  Future<CartModel> createCart(String userId);
  Future<List<CartItemModel>> getCartItems(String cartId);
  Future<CartItemModel> addCartItem(CartItemModel item);
  Future<CartItemModel> updateCartItem(CartItemModel item);
  Future<void> removeCartItem(String cartItemId);
  Future<void> clearCart(String cartId);
}

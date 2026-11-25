// ignore_for_file: prefer_initializing_formals

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/cart_model.dart';
import 'cart_repository.dart';

class SupabaseCartRepository implements CartRepository {
  SupabaseCartRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  @override
  Future<CartModel?> getCart(String userId) async {
    final Map<String, dynamic>? data = await _client
        .from('carts')
        .select()
        .eq('user_id', userId)
        .maybeSingle();
    if (data == null) return null;
    return CartModel.fromJson(data);
  }

  @override
  Future<CartModel> createCart(String userId) async {
    final Map<String, dynamic> data = await _client
        .from('carts')
        .insert({'user_id': userId})
        .select()
        .single();
    return CartModel.fromJson(data);
  }

  @override
  Future<List<CartItemModel>> getCartItems(String cartId) async {
    final List<dynamic> data = await _client
        .from('cart_items')
        .select()
        .eq('cart_id', cartId)
        .order('added_at');
    return data
        .map((e) => CartItemModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<CartItemModel> addCartItem(CartItemModel item) async {
    final Map<String, dynamic> data = await _client
        .from('cart_items')
        .insert(
          item.toJson()
            ..remove('id')
            ..remove('added_at'),
        )
        .select()
        .single();
    return CartItemModel.fromJson(data);
  }

  @override
  Future<CartItemModel> updateCartItem(CartItemModel item) async {
    final Map<String, dynamic> data = await _client
        .from('cart_items')
        .update(
          item.toJson()
            ..remove('id')
            ..remove('cart_id')
            ..remove('product_id')
            ..remove('added_at'),
        )
        .eq('id', item.id)
        .select()
        .single();
    return CartItemModel.fromJson(data);
  }

  @override
  Future<void> removeCartItem(String cartItemId) async {
    await _client.from('cart_items').delete().eq('id', cartItemId);
  }

  @override
  Future<void> clearCart(String cartId) async {
    await _client.from('cart_items').delete().eq('cart_id', cartId);
  }
}

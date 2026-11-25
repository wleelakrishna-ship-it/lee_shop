import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../catalog/data/models/product_model.dart';
import '../../../catalog/presentation/providers/catalog_providers.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/models/cart_line.dart';
import '../../data/models/cart_model.dart';
import '../../data/repositories/cart_repository.dart';
import 'cart_providers.dart';

/// Immutable cart snapshot for the UI.
class CartState {
  const CartState({required this.cartId, required this.lines});

  final String? cartId;
  final List<CartLine> lines;

  int get totalPaise => lines.fold(0, (sum, line) => sum + line.lineTotalPaise);

  int get itemCount => lines.length;

  bool get isEmpty => lines.isEmpty;
}

/// Manages the current user's cart.
class CartNotifier extends Notifier<AsyncValue<CartState>> {
  CartRepository? get _repo => ref.read(cartRepositoryProvider);
  String? get _userId => ref.read(authNotifierProvider).value?.id;

  @override
  AsyncValue<CartState> build() {
    // Reload whenever the signed-in user changes.
    ref.listen(authNotifierProvider, (previous, next) {
      final String? previousId = previous?.value?.id;
      final String? nextId = next.value?.id;
      if (previousId != nextId) {
        load();
      }
    });
    Future.microtask(load);
    return const AsyncValue.loading();
  }

  Future<void> load() async {
    final repo = _repo;
    final userId = _userId;
    if (repo == null || userId == null) {
      state = const AsyncValue.data(CartState(cartId: null, lines: []));
      return;
    }
    try {
      CartModel? cart = await repo.getCart(userId);
      cart ??= await repo.createCart(userId);
      final lines = await _buildLines(repo, cart.id);
      state = AsyncValue.data(CartState(cartId: cart.id, lines: lines));
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<List<CartLine>> _buildLines(CartRepository repo, String cartId) async {
    final items = await repo.getCartItems(cartId);
    final productRepo = ref.read(productRepositoryProvider);
    final List<CartLine> lines = [];
    for (final item in items) {
      final product = await productRepo?.getProduct(item.productId);
      if (product != null) {
        lines.add(CartLine(item: item, product: product));
      }
    }
    return lines;
  }

  Future<void> addItem({
    required ProductModel product,
    required double quantity,
  }) async {
    final repo = _repo;
    final userId = _userId;
    if (repo == null || userId == null) {
      state = AsyncValue.error(
        Exception('Please sign in to add items to your cart.'),
        StackTrace.current,
      );
      return;
    }
    try {
      CartModel? cart = await repo.getCart(userId);
      cart ??= await repo.createCart(userId);

      final existingItems = await repo.getCartItems(cart.id);
      final match = existingItems
          .where((i) => i.productId == product.id)
          .toList();
      final double newQuantity = match.isNotEmpty
          ? match.first.quantity + quantity
          : quantity;
      if (product.stockQuantity != null &&
          newQuantity > product.stockQuantity!) {
        state = AsyncValue.error(
          Exception(
            'Only ${_formatQty(product.stockQuantity!)} ${product.unit.name} available.',
          ),
          StackTrace.current,
        );
        return;
      }

      if (match.isNotEmpty) {
        final current = match.first;
        await repo.updateCartItem(
          CartItemModel(
            id: current.id,
            cartId: current.cartId,
            productId: current.productId,
            variantId: current.variantId,
            quantity: newQuantity,
            unit: current.unit,
            addedAt: current.addedAt,
          ),
        );
      } else {
        await repo.addCartItem(
          CartItemModel(
            id: '',
            cartId: cart.id,
            productId: product.id,
            quantity: quantity,
            unit: product.unit,
            addedAt: DateTime.now(),
          ),
        );
      }
      await load();
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> updateQuantity(CartLine line, double quantity) async {
    final repo = _repo;
    if (repo == null) return;
    try {
      if (quantity <= 0) {
        await repo.removeCartItem(line.item.id);
      } else {
        if (line.product.stockQuantity != null &&
            quantity > line.product.stockQuantity!) {
          state = AsyncValue.error(
            Exception(
              'Only ${_formatQty(line.product.stockQuantity!)} ${line.product.unit.name} available.',
            ),
            StackTrace.current,
          );
          return;
        }
        await repo.updateCartItem(
          CartItemModel(
            id: line.item.id,
            cartId: line.item.cartId,
            productId: line.item.productId,
            variantId: line.item.variantId,
            quantity: quantity,
            unit: line.item.unit,
            addedAt: line.item.addedAt,
          ),
        );
      }
      await load();
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  static String _formatQty(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  Future<void> removeItem(CartLine line) async {
    final repo = _repo;
    if (repo == null) return;
    try {
      await repo.removeCartItem(line.item.id);
      await load();
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> clear() async {
    final repo = _repo;
    final cartId = state.value?.cartId;
    if (repo == null || cartId == null) return;
    await repo.clearCart(cartId);
    await load();
  }
}

final NotifierProvider<CartNotifier, AsyncValue<CartState>>
cartNotifierProvider = NotifierProvider<CartNotifier, AsyncValue<CartState>>(
  CartNotifier.new,
);

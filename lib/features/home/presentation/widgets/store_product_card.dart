import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/format/money.dart';
import '../../../../core/models/enums.dart';
import '../../../cart/presentation/providers/cart_notifier.dart';
import '../../../catalog/data/models/product_model.dart';
import '../../../wishlist/presentation/providers/wishlist_provider.dart';
import '../product_detail_screen.dart';
import 'store_brand_title.dart';

/// Rich storefront product card matching the Lee Shop reference design.
class StoreProductCard extends ConsumerStatefulWidget {
  const StoreProductCard({
    super.key,
    required this.product,
    this.imageUrl,
    this.showBestSeller = false,
  });

  final ProductModel product;
  final String? imageUrl;
  final bool showBestSeller;

  @override
  ConsumerState<StoreProductCard> createState() => _StoreProductCardState();
}

class _StoreProductCardState extends ConsumerState<StoreProductCard> {
  late double _quantity;
  bool _adding = false;

  ProductModel get product => widget.product;

  double get _step {
    if (product.unit == ProductUnit.piece) return 1;
    if (product.unit == ProductUnit.gram) return 50;
    return 0.25;
  }

  double get _min {
    if (product.unit == ProductUnit.piece) return 1;
    if (product.unit == ProductUnit.gram) return 50;
    return 0.1;
  }

  @override
  void initState() {
    super.initState();
    _quantity = product.unit == ProductUnit.gram ? 50 : 1;
  }

  String _formatQty(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  Future<void> _addToCart() async {
    final double? stock = product.stockQuantity;
    if (stock != null && _quantity > stock) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Only ${_formatQty(stock)} ${product.unit.name} available.',
          ),
        ),
      );
      return;
    }
    setState(() => _adding = true);
    try {
      await ref
          .read(cartNotifierProvider.notifier)
          .addItem(product: product, quantity: _quantity);
      final cartState = ref.read(cartNotifierProvider);
      if (cartState.hasError) {
        throw cartState.error!;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Added ${_formatQty(_quantity)} ${product.unit.name} to cart',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not add to cart: $e')));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  void _openDetails() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProductDetailScreen(product: product),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool saved = ref.watch(wishlistProvider).contains(product.id);
    final bool outOfStock =
        product.stockQuantity != null && product.stockQuantity! <= 0;
    final String stockLabel = outOfStock
        ? 'Out of stock'
        : product.stockQuantity == null
        ? 'Stock not tracked'
        : 'In stock: ${_formatQty(product.stockQuantity!)} ${product.unit.name}';

    final Widget stepper = _QuantityStepper(
      productId: product.id,
      quantity: _quantity,
      canDecrease: !outOfStock && _quantity - _step >= _min - 0.0001,
      onDecrease: () => setState(() {
        final double next = _quantity - _step;
        _quantity = next < _min ? _min : next;
      }),
      onIncrease: outOfStock ? null : () => setState(() => _quantity += _step),
    );

    final Widget addButton = StorePrimaryButton(
      key: Key('product_add_to_cart_${product.id}'),
      label: outOfStock ? 'Out of stock' : 'Add to Cart',
      icon: Icons.add_shopping_cart_rounded,
      height: 38,
      isLoading: _adding,
      onPressed: outOfStock || _adding ? null : _addToCart,
    );

    return Container(
      key: Key('product_card_${product.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: _openDetails,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _buildImage(context),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                product.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.brandNavy,
                                  height: 1.15,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            key: Key('product_wishlist_${product.id}'),
                            tooltip: saved
                                ? 'Remove from wishlist'
                                : 'Add to wishlist',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 32,
                              height: 32,
                            ),
                            onPressed: () => ref
                                .read(wishlistProvider.notifier)
                                .toggle(product.id),
                            icon: Icon(
                              saved
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              size: 22,
                              color: saved
                                  ? AppTheme.brandOrange
                                  : const Color(0xFF94A3B8),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text.rich(
                        TextSpan(
                          children: <InlineSpan>[
                            TextSpan(
                              text: Money.formatPaise(product.pricePaise),
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.brandOrange,
                              ),
                            ),
                            TextSpan(
                              text: ' / ${product.unit.name}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: <Widget>[
                          Icon(
                            outOfStock
                                ? Icons.cancel_rounded
                                : Icons.check_circle_rounded,
                            size: 15,
                            color: outOfStock
                                ? Theme.of(context).colorScheme.error
                                : const Color(0xFF16A34A),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              stockLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: outOfStock
                                    ? Theme.of(context).colorScheme.error
                                    : const Color(0xFF16A34A),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      LayoutBuilder(
                        builder:
                            (BuildContext context, BoxConstraints constraints) {
                              if (constraints.maxWidth < 230) {
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    stepper,
                                    const SizedBox(height: 8),
                                    addButton,
                                  ],
                                );
                              }
                              return Row(
                                children: <Widget>[
                                  stepper,
                                  const SizedBox(width: 8),
                                  Expanded(child: addButton),
                                ],
                              );
                            },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildImage(BuildContext context) {
    final String? url = widget.imageUrl;
    final Widget image = (url == null || url.isEmpty)
        ? _imageFallback()
        : Image.network(
            url,
            width: 106,
            height: 134,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _imageFallback(),
          );
    return SizedBox(
      width: 106,
      height: 134,
      child: Stack(
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(width: 106, height: 134, child: image),
          ),
          if (widget.showBestSeller)
            Positioned(
              top: 6,
              left: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF16A34A),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.eco_rounded, size: 11, color: Colors.white),
                    SizedBox(width: 2),
                    Text(
                      'Best Seller',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _imageFallback() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFFFFF7ED), Color(0xFFFFEDD5)],
        ),
      ),
      child: const Icon(
        Icons.image_outlined,
        size: 38,
        color: Color(0xFFFDBA74),
      ),
    );
  }
}

class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({
    required this.productId,
    required this.quantity,
    required this.canDecrease,
    required this.onDecrease,
    required this.onIncrease,
  });

  final String productId;
  final double quantity;
  final bool canDecrease;
  final VoidCallback onDecrease;
  final VoidCallback? onIncrease;

  String _formatQty(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _button(
            key: Key('product_qty_minus_$productId'),
            icon: Icons.remove_rounded,
            onPressed: canDecrease ? onDecrease : null,
          ),
          SizedBox(
            width: 30,
            child: Text(
              _formatQty(quantity),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppTheme.brandNavy,
              ),
            ),
          ),
          _button(
            key: Key('product_qty_plus_$productId'),
            icon: Icons.add_rounded,
            onPressed: onIncrease,
          ),
        ],
      ),
    );
  }

  Widget _button({
    required Key key,
    required IconData icon,
    required VoidCallback? onPressed,
  }) {
    return SizedBox(
      width: 28,
      height: 38,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(10),
        onTap: onPressed,
        child: Icon(
          icon,
          size: 17,
          color: onPressed == null
              ? const Color(0xFFCBD5E1)
              : AppTheme.brandNavy,
        ),
      ),
    );
  }
}

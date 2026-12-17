import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../cart/presentation/cart_screen.dart';
import '../../cart/presentation/providers/cart_notifier.dart';
import '../../catalog/data/models/product_model.dart';
import '../../catalog/presentation/providers/catalog_providers.dart';
import '../../../core/format/money.dart';
import '../../../core/models/enums.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/price_text.dart';
import '../../../core/widgets/weight_quantity_selector.dart';

class ProductDetailScreen extends ConsumerStatefulWidget {
  const ProductDetailScreen({super.key, required this.product});

  final ProductModel product;

  @override
  ConsumerState<ProductDetailScreen> createState() =>
      _ProductDetailScreenState();
}

class _ProductDetailScreenState extends ConsumerState<ProductDetailScreen> {
  late double _quantity;
  double? _stock;
  bool _loadingStock = true;
  bool _adding = false;

  ProductModel get product => widget.product;

  bool get _isPiece => product.unit == ProductUnit.piece;

  @override
  void initState() {
    super.initState();
    // Default to 1 kg for weight products, 1 for pieces.
    _quantity = _isPiece ? 1.0 : 1.0;
    _loadStock();
  }

  Future<void> _loadStock() async {
    final repo = ref.read(productRepositoryProvider);
    if (repo == null) {
      setState(() => _loadingStock = false);
      return;
    }
    try {
      final inventory = await repo.getInventory(product.id);
      if (mounted) {
        setState(() {
          _stock = inventory?.quantity ?? product.stockQuantity;
          _loadingStock = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _stock = product.stockQuantity;
          _loadingStock = false;
        });
      }
    }
  }

  String get _quantityLabel {
    if (_isPiece) {
      return '${_quantity.toStringAsFixed(0)} ${product.unit.name}';
    }
    return '${_formatQty(_quantity)} ${product.unit.name}';
  }

  static String _formatQty(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  Future<void> _addToCart() async {
    if (_stock != null && _quantity > _stock!) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Only ${_formatQty(_stock!)} ${product.unit.name} available.',
          ),
        ),
      );
      return;
    }
    setState(() => _adding = true);
    try {
      final ProductModel cartProduct = product.copyWith(stockQuantity: _stock);
      await ref
          .read(cartNotifierProvider.notifier)
          .addItem(product: cartProduct, quantity: _quantity);
      final cartState = ref.read(cartNotifierProvider);
      if (cartState.hasError) {
        throw cartState.error!;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Added $_quantityLabel to cart'),
          action: SnackBarAction(
            label: 'View cart',
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const CartScreen())),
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

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(productRepositoryProvider);
    final String? imageUrl = product.primaryImagePath == null || repo == null
        ? null
        : repo.getPublicImageUrl(product.primaryImagePath!);
    final bool outOfStock = _stock != null && _stock! <= 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(product.name),
        actions: [
          IconButton(
            tooltip: 'Cart',
            icon: const Icon(Icons.shopping_cart_outlined),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const CartScreen())),
          ),
        ],
      ),
      body: ListView(
        children: [
          if (imageUrl != null)
            AspectRatio(
              aspectRatio: 16 / 10,
              child: Image.network(
                imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.broken_image_outlined, size: 48),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                PriceText(product.pricePaise),
                Text('per ${product.unit.name}'),
                const SizedBox(height: 8),
                if (product.description != null) ...[
                  Text(product.description!),
                  const SizedBox(height: 8),
                ],
                Text(
                  product.pricingType == PricingType.weight
                      ? 'Sold by weight'
                      : 'Sold per piece',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                if (_loadingStock)
                  const LinearProgressIndicator()
                else
                  Text(
                    outOfStock
                        ? 'Out of stock'
                        : _stock == null
                        ? 'Stock not tracked'
                        : 'In stock: ${_formatQty(_stock!)} ${product.unit.name}',
                    style: TextStyle(
                      color: outOfStock
                          ? Theme.of(context).colorScheme.error
                          : Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                const SizedBox(height: 24),
                Text(
                  'Quantity',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (_isPiece)
                  Row(
                    children: [
                      IconButton.filledTonal(
                        onPressed: _quantity <= 1
                            ? null
                            : () => setState(() => _quantity -= 1),
                        icon: const Icon(Icons.remove),
                      ),
                      Expanded(
                        child: Center(
                          child: Text(
                            _quantityLabel,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        onPressed: _stock != null && _quantity + 1 > _stock!
                            ? null
                            : () => setState(() => _quantity += 1),
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  )
                else
                  Center(
                    child: WeightQuantitySelector(
                      initialValue: _quantity,
                      unit: product.unit.name,
                      min: 0.1,
                      step: product.unit == ProductUnit.gram ? 50 : 0.25,
                      onChanged: (v) => setState(() => _quantity = v),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  'Line total: '
                  '${Money.formatPaise((product.pricePaise * _quantity).round())}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 24),
                AppButton(
                  label: outOfStock ? 'Out of stock' : 'Add to Cart',
                  icon: Icons.add_shopping_cart,
                  isLoading: _adding,
                  onPressed: outOfStock || _adding ? null : _addToCart,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

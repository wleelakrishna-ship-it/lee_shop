import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../cart/presentation/cart_screen.dart';
import '../../cart/presentation/providers/cart_notifier.dart';
import '../../catalog/data/models/product_model.dart';
import '../../catalog/presentation/providers/catalog_providers.dart';
import '../../reviews/data/models/review_model.dart';
import '../../reviews/presentation/providers/review_providers.dart';
import '../../../core/format/money.dart';
import '../../../core/models/enums.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/piece_quantity_selector.dart';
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
  bool _loadingReviews = true;
  List<ReviewModel> _reviews = const [];

  ProductModel get product => widget.product;

  bool get _isPiece => product.unit == ProductUnit.piece;

  @override
  void initState() {
    super.initState();
    // Default to 1 kg for weight products, 1 for pieces.
    _quantity = _isPiece ? 1.0 : 1.0;
    _loadStock();
    _loadReviews();
  }

  Future<void> _loadReviews() async {
    final repo = ref.read(reviewRepositoryProvider);
    if (repo == null) {
      if (mounted) setState(() => _loadingReviews = false);
      return;
    }
    try {
      final reviews = await repo.getProductReviews(product.id);
      if (!mounted) return;
      setState(() {
        _reviews = reviews;
        _loadingReviews = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingReviews = false);
    }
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
                  Center(
                    child: PieceQuantitySelector(
                      initialValue: _quantity,
                      unit: product.unit.name,
                      min: 1,
                      step: 1,
                      onChanged: (v) => setState(() => _quantity = v),
                    ),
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
                const SizedBox(height: 24),
                const Divider(),
                const SizedBox(height: 8),
                _ReviewsSection(loading: _loadingReviews, reviews: _reviews),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewsSection extends StatelessWidget {
  const _ReviewsSection({required this.loading, required this.reviews});

  final bool loading;
  final List<ReviewModel> reviews;

  @override
  Widget build(BuildContext context) {
    final avg = reviews.isEmpty
        ? 0.0
        : reviews.map((r) => r.rating).reduce((a, b) => a + b) / reviews.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Reviews', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(width: 8),
            if (reviews.isNotEmpty)
              Text(
                '${avg.toStringAsFixed(1)} / 5 (${reviews.length})',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(),
          )
        else if (reviews.isEmpty)
          Text(
            'No reviews yet. Delivered orders can leave a review from Order details.',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else
          ...reviews.map(
            (review) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ...List<Widget>.generate(5, (index) {
                        final value = index + 1;
                        return Icon(
                          value <= review.rating
                              ? Icons.star
                              : Icons.star_border,
                          size: 16,
                          color: Colors.amber.shade700,
                        );
                      }),
                      const SizedBox(width: 8),
                      Text(
                        _formatDate(review.createdAt),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  if (review.comment != null && review.comment!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(review.comment!),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  static String _formatDate(DateTime value) {
    final local = value.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }
}

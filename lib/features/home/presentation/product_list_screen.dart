import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_theme.dart';
import '../../cart/presentation/cart_screen.dart';
import '../../cart/presentation/providers/cart_notifier.dart';
import '../../catalog/data/models/product_model.dart';
import '../../catalog/presentation/providers/catalog_providers.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';
import 'widgets/store_product_card.dart';

class ProductListScreen extends ConsumerStatefulWidget {
  const ProductListScreen({
    super.key,
    required this.categoryId,
    required this.categoryName,
  });

  final String categoryId;
  final String categoryName;

  @override
  ConsumerState<ProductListScreen> createState() => _ProductListScreenState();
}

class _ProductListScreenState extends ConsumerState<ProductListScreen> {
  List<ProductModel> _products = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ref.read(productRepositoryProvider);
      if (repo == null) {
        setState(() => _error = 'Supabase not configured');
        return;
      }
      final products = await repo.getProducts(categoryId: widget.categoryId);
      if (mounted) setState(() => _products = products);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(productRepositoryProvider);
    final int cartCount = ref.watch(cartNotifierProvider).value?.itemCount ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.categoryName),
        actions: [
          IconButton(
            tooltip: 'Cart',
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const CartScreen())),
            icon: Badge(
              isLabelVisible: cartCount > 0,
              backgroundColor: const Color(0xFFEF4444),
              label: Text('$cartCount'),
              child: const Icon(Icons.shopping_cart_outlined),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            )
          : _products.isEmpty
          ? const EmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'No products',
              message: 'Check back soon.',
            )
          : RefreshIndicator(
              color: AppTheme.brandOrange,
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: _products.length,
                itemBuilder: (BuildContext context, int i) {
                  final ProductModel p = _products[i];
                  final String? imageUrl =
                      p.primaryImagePath == null || repo == null
                      ? null
                      : repo.getPublicImageUrl(p.primaryImagePath!);
                  return StoreProductCard(
                    key: ValueKey<String>('category_product_${p.id}'),
                    product: p,
                    imageUrl: imageUrl,
                    showBestSeller: i == 0,
                  );
                },
              ),
            ),
    );
  }
}

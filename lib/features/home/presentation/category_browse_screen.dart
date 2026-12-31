import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../app/theme/app_theme.dart';
import '../../catalog/data/models/category_model.dart';
import '../../catalog/presentation/providers/catalog_providers.dart';
import '../../auth/presentation/providers/auth_providers.dart';
import '../../cart/presentation/cart_screen.dart';
import '../../cart/presentation/providers/cart_notifier.dart';
import '../../orders/presentation/orders_screen.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';
import 'product_list_screen.dart';
import 'widgets/store_category_grid.dart';

class CategoryBrowseScreen extends ConsumerStatefulWidget {
  const CategoryBrowseScreen({super.key, this.embedded = false});

  /// When true, renders only the category content for embedding inside
  /// another screen (no Scaffold, AppBar, or top-level actions).
  final bool embedded;

  @override
  ConsumerState<CategoryBrowseScreen> createState() =>
      _CategoryBrowseScreenState();
}

class _CategoryBrowseScreenState extends ConsumerState<CategoryBrowseScreen> {
  List<CategoryModel> _categories = [];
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
      final repo = ref.read(categoryRepositoryProvider);
      if (repo == null) {
        if (mounted) setState(() => _error = 'Supabase not configured');
        return;
      }
      final cats = await repo.getCategories(activeOnly: true);
      if (mounted) setState(() => _categories = cats);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authNotifierProvider);
    final bool isLoggedIn = authState.value != null;
    final cartItemCount = ref.watch(cartNotifierProvider).value?.itemCount ?? 0;
    final Widget content = _buildContent(context);

    if (widget.embedded) return content;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Categories'),
        actions: [
          IconButton(
            tooltip: 'Cart',
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const CartScreen())),
            icon: Badge(
              isLabelVisible: cartItemCount > 0,
              backgroundColor: const Color(0xFFEF4444),
              label: Text('$cartItemCount'),
              child: const Icon(Icons.shopping_cart_outlined),
            ),
          ),
          IconButton(
            tooltip: 'Orders',
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const OrdersScreen())),
            icon: const Icon(Icons.receipt_long_outlined),
          ),
          if (isLoggedIn)
            IconButton(
              tooltip: 'Sign out',
              onPressed: () async {
                await ref.read(authNotifierProvider.notifier).signOut();
                if (context.mounted) context.go(AppRoutes.login);
              },
              icon: const Icon(Icons.logout),
            ),
        ],
      ),
      body: content,
    );
  }

  Widget _buildContent(BuildContext context) {
    if (_loading) return const LoadingView();
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    }
    if (_categories.isEmpty) {
      return const EmptyState(
        icon: Icons.category_outlined,
        title: 'No categories',
        message: 'Check back soon.',
      );
    }

    return RefreshIndicator(
      color: AppTheme.brandOrange,
      onRefresh: _load,
      child: StoreCategoryGrid(
        categories: _categories,
        shrinkWrap: false,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        crossAxisCount: 2,
        onCategoryTap: (CategoryModel c) => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                ProductListScreen(categoryId: c.id, categoryName: c.name),
          ),
        ),
      ),
    );
  }
}

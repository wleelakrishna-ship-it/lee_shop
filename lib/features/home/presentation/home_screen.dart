import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/config/env.dart';
import '../../../core/models/enums.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';
import '../../auth/data/models/profile_model.dart';
import '../../auth/presentation/providers/auth_providers.dart';
import '../../cart/presentation/cart_screen.dart';
import '../../cart/presentation/providers/cart_notifier.dart';
import '../../catalog/data/models/category_model.dart';
import '../../catalog/data/models/product_model.dart';
import '../../catalog/data/repositories/product_repository.dart';
import '../../catalog/presentation/providers/catalog_providers.dart';
import '../../notifications/presentation/notification_list_screen.dart';
import '../../orders/presentation/orders_screen.dart';
import '../../wishlist/presentation/providers/wishlist_provider.dart';
import 'product_detail_screen.dart';
import 'product_list_screen.dart';
import 'widgets/store_bottom_navigation_bar.dart';
import 'widgets/store_brand_title.dart';
import 'widgets/store_category_grid.dart';
import 'widgets/store_product_card.dart';

/// Storefront home for customers with the Lee Shop visual design.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({
    super.key,
    this.workerHiringEnabled = Env.workerHiringEnabled,
  });

  /// Feature-flag override for tests; production uses [Env.workerHiringEnabled].
  final bool workerHiringEnabled;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  StoreNavDestination _selectedDestination = StoreNavDestination.home;
  final TextEditingController _searchController = TextEditingController();
  final PageController _bannerController = PageController();

  List<CategoryModel> _categories = const <CategoryModel>[];
  List<ProductModel> _products = const <ProductModel>[];
  String _searchQuery = '';
  String? _selectedCategoryId;
  int _bannerIndex = 0;
  bool _loading = true;
  bool _openingWorkHire = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _bannerController.dispose();
    super.dispose();
  }

  Future<void> _load({bool showLoading = true}) async {
    if (showLoading && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    final categoryRepo = ref.read(categoryRepositoryProvider);
    final productRepo = ref.read(productRepositoryProvider);
    if (categoryRepo == null || productRepo == null) {
      if (mounted) {
        setState(() {
          _error = 'Supabase is not configured.';
          _loading = false;
        });
      }
      return;
    }
    try {
      final Future<List<CategoryModel>> categoriesFuture = categoryRepo
          .getCategories(activeOnly: true);
      final Future<List<ProductModel>> productsFuture = productRepo.getProducts(
        activeOnly: true,
        limit: 100,
      );
      final List<CategoryModel> categories = await categoriesFuture;
      final List<ProductModel> products = await productsFuture;
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _products = products;
        _error = null;
        _loading = false;
        if (_selectedCategoryId != null &&
            !categories.any((CategoryModel c) => c.id == _selectedCategoryId)) {
          _selectedCategoryId = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _onDestinationSelected(StoreNavDestination destination) {
    if (destination == StoreNavDestination.workHire) {
      _openWorkHire();
      return;
    }
    if (destination == _selectedDestination) return;
    setState(() => _selectedDestination = destination);
  }

  void _handleSystemBack(bool didPop, Object? result) {
    if (didPop) return;
    if (_selectedDestination != StoreNavDestination.home) {
      setState(() => _selectedDestination = StoreNavDestination.home);
    }
  }

  void _openCart() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const CartScreen()));
  }

  void _openOrders() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const OrdersScreen()));
  }

  void _openNotifications() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const NotificationListScreen()),
    );
  }

  Future<void> _openSettings() async {
    await context.push(AppRoutes.settings);
  }

  Future<void> _openWorkHire() async {
    if (_openingWorkHire) return;
    _openingWorkHire = true;
    try {
      await context.push(AppRoutes.workHire);
    } finally {
      _openingWorkHire = false;
    }
  }

  Future<void> _signOut() async {
    await ref.read(authNotifierProvider.notifier).signOut();
    if (mounted) context.go(AppRoutes.login);
  }

  Future<void> _openMenu() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _menuTile(
                  key: const Key('home_menu_orders'),
                  icon: Icons.receipt_long_rounded,
                  title: 'My Orders',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openOrders();
                  },
                ),
                _menuTile(
                  key: const Key('home_menu_notifications'),
                  icon: Icons.notifications_none_rounded,
                  title: 'Notifications',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openNotifications();
                  },
                ),
                if (widget.workerHiringEnabled)
                  _menuTile(
                    key: const Key('home_menu_work_hire'),
                    icon: Icons.handyman_rounded,
                    title: 'Work Hire',
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _openWorkHire();
                    },
                  ),
                _menuTile(
                  key: const Key('home_menu_settings'),
                  icon: Icons.settings_outlined,
                  title: 'Settings',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openSettings();
                  },
                ),
                _menuTile(
                  key: const Key('home_menu_sign_out'),
                  icon: Icons.logout_rounded,
                  title: 'Sign out',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _signOut();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _menuTile({
    required Key key,
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return ListTile(
      key: key,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: const Color(0xFFFFF7ED),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: AppTheme.brandOrange, size: 21),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          color: AppTheme.brandNavy,
        ),
      ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: Color(0xFF94A3B8),
      ),
      onTap: onTap,
    );
  }

  void _openCategory(CategoryModel category) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProductListScreen(
          categoryId: category.id,
          categoryName: category.name,
        ),
      ),
    );
  }

  void _openProduct(ProductModel product) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProductDetailScreen(product: product),
      ),
    );
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _searchQuery = '');
  }

  List<ProductModel> get _homeProducts {
    final String query = _searchQuery.trim().toLowerCase();
    return _products.where((ProductModel p) {
      final bool matchesCategory =
          _selectedCategoryId == null || p.categoryId == _selectedCategoryId;
      final bool matchesQuery =
          query.isEmpty ||
          p.name.toLowerCase().contains(query) ||
          (p.description?.toLowerCase().contains(query) ?? false);
      return matchesCategory && matchesQuery;
    }).toList();
  }

  List<ProductModel> get _searchResults {
    final String query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return const <ProductModel>[];
    return _products
        .where(
          (ProductModel p) =>
              p.name.toLowerCase().contains(query) ||
              (p.description?.toLowerCase().contains(query) ?? false),
        )
        .toList();
  }

  String? _imageUrlFor(ProductModel product, ProductRepository? repo) {
    final String? path = product.primaryImagePath;
    if (path == null || path.isEmpty || repo == null) return null;
    return repo.getPublicImageUrl(path);
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<CartState> cartState = ref.watch(cartNotifierProvider);
    final int cartCount = cartState.value?.itemCount ?? 0;
    final Set<String> wishlist = ref.watch(wishlistProvider);
    final bool onHome = _selectedDestination == StoreNavDestination.home;

    return PopScope(
      canPop: onHome,
      onPopInvokedWithResult: _handleSystemBack,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const Key('home_menu_button'),
            tooltip: 'Menu',
            icon: const Icon(Icons.menu_rounded),
            onPressed: _openMenu,
          ),
          title: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (MediaQuery.sizeOf(context).width - 170).clamp(
                80.0,
                260.0,
              ),
            ),
            child: const StoreBrandTitle(),
          ),
          titleSpacing: 0,
          actions: <Widget>[
            IconButton(
              key: const Key('home_cart_button'),
              tooltip: 'Cart',
              onPressed: _openCart,
              icon: Badge(
                key: const Key('home_cart_badge'),
                isLabelVisible: cartCount > 0,
                backgroundColor: const Color(0xFFEF4444),
                label: Text('$cartCount'),
                child: const Icon(Icons.shopping_cart_outlined, size: 26),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: RefreshIndicator(
          color: AppTheme.brandOrange,
          onRefresh: () => _load(showLoading: false),
          child: ListView(
            key: PageStorageKey<String>('store_${_selectedDestination.name}'),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            physics: const AlwaysScrollableScrollPhysics(),
            children: _buildTabChildren(context, wishlist),
          ),
        ),
        bottomNavigationBar: StoreBottomNavigationBar(
          selectedDestination: _selectedDestination,
          wishlistCount: wishlist.length,
          showWorkHire: widget.workerHiringEnabled,
          onDestinationSelected: _onDestinationSelected,
        ),
      ),
    );
  }

  List<Widget> _buildTabChildren(BuildContext context, Set<String> wishlist) {
    switch (_selectedDestination) {
      case StoreNavDestination.home:
        return _buildHomeTab(context);
      case StoreNavDestination.categories:
        return _buildCategoriesTab(context);
      case StoreNavDestination.workHire:
        return _buildHomeTab(context);
      case StoreNavDestination.wishlist:
        return _buildWishlistTab(context, wishlist);
      case StoreNavDestination.account:
        return _buildAccountTab(context);
    }
  }

  Widget _buildSearchField() {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: TextField(
        key: const Key('home_search_field'),
        controller: _searchController,
        onChanged: (String value) => setState(() => _searchQuery = value),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search products...',
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: Color(0xFF94A3B8),
          ),
          suffixIcon: _searchQuery.isEmpty
              ? null
              : IconButton(
                  key: const Key('home_search_clear'),
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _clearSearch,
                ),
        ),
      ),
    );
  }

  List<Widget> _buildHomeTab(BuildContext context) {
    final ProductRepository? repo = ref.watch(productRepositoryProvider);
    return <Widget>[
      _buildSearchField(),
      const SizedBox(height: 16),
      if (_loading)
        const SizedBox(height: 340, child: LoadingView())
      else if (_error != null)
        _buildErrorCard()
      else ...<Widget>[
        _buildBanner(context, repo),
        if (widget.workerHiringEnabled) ...<Widget>[
          const SizedBox(height: 14),
          _buildWorkHireCard(),
        ],
        const SizedBox(height: 22),
        _sectionHeader(
          title: 'Categories',
          action: TextButton(
            key: const Key('home_view_all_categories'),
            onPressed: () =>
                _onDestinationSelected(StoreNavDestination.categories),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('View All', style: TextStyle(fontWeight: FontWeight.w700)),
                SizedBox(width: 2),
                Icon(Icons.arrow_forward_rounded, size: 17),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (_categories.isEmpty)
          const _InlineEmpty(message: 'No categories available yet.')
        else
          StoreCategoryGrid(
            categories: _categories,
            maxItems: 4,
            onCategoryTap: _openCategory,
          ),
        if (_categories.isNotEmpty) ...<Widget>[
          const SizedBox(height: 16),
          _buildCategoryChips(),
        ],
        const SizedBox(height: 20),
        _sectionHeader(
          title: 'Popular Products',
          action: _searchQuery.trim().isNotEmpty
              ? TextButton(
                  key: const Key('home_clear_filters'),
                  onPressed: _clearSearch,
                  child: const Text('Clear'),
                )
              : null,
        ),
        const SizedBox(height: 10),
        ..._buildProductList(context, _homeProducts, repo),
      ],
    ];
  }

  List<Widget> _buildCategoriesTab(BuildContext context) {
    final ProductRepository? repo = ref.watch(productRepositoryProvider);
    final bool searching = _searchQuery.trim().isNotEmpty;
    final List<ProductModel> results = _searchResults;
    return <Widget>[
      _buildSearchField(),
      const SizedBox(height: 16),
      if (_loading)
        const SizedBox(height: 340, child: LoadingView())
      else if (_error != null)
        _buildErrorCard()
      else if (searching) ...<Widget>[
        _sectionHeader(title: 'Search results'),
        const SizedBox(height: 10),
        if (results.isEmpty)
          const _InlineEmpty(message: 'No products match your search.')
        else
          ..._buildProductList(context, results, repo),
      ] else ...<Widget>[
        _sectionHeader(
          title: 'Categories',
          action: _categories.isEmpty
              ? null
              : Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    '${_categories.length} categories',
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 10),
        if (_categories.isEmpty)
          const _InlineEmpty(message: 'No categories available yet.')
        else
          StoreCategoryGrid(
            categories: _categories,
            onCategoryTap: _openCategory,
          ),
        const SizedBox(height: 20),
        _sectionHeader(title: 'Popular Products'),
        const SizedBox(height: 10),
        ..._buildProductList(context, _products.take(6).toList(), repo),
      ],
    ];
  }

  List<Widget> _buildWishlistTab(BuildContext context, Set<String> wishlist) {
    final ProductRepository? repo = ref.watch(productRepositoryProvider);
    final List<ProductModel> saved = _products
        .where((ProductModel p) => wishlist.contains(p.id))
        .toList();
    return <Widget>[
      const Text(
        'My Wishlist',
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          color: AppTheme.brandNavy,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        saved.isEmpty
            ? 'Save your favourite products here.'
            : '${saved.length} saved product${saved.length == 1 ? '' : 's'}',
        style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
      ),
      const SizedBox(height: 18),
      if (_loading)
        const SizedBox(height: 260, child: LoadingView())
      else if (saved.isEmpty)
        Column(
          children: <Widget>[
            const EmptyState(
              icon: Icons.favorite_border_rounded,
              title: 'Your wishlist is empty',
              message: 'Tap the heart on any product to save it here.',
            ),
            FilledButton.icon(
              key: const Key('wishlist_browse_button'),
              onPressed: () => _onDestinationSelected(StoreNavDestination.home),
              icon: const Icon(Icons.storefront_rounded, size: 18),
              label: const Text('Browse products'),
            ),
          ],
        )
      else
        ..._buildProductList(context, saved, repo, showBestSeller: false),
    ];
  }

  List<Widget> _buildAccountTab(BuildContext context) {
    final ProfileModel? profile = ref.watch(authNotifierProvider).value;
    final String name = profile?.fullName.trim().isNotEmpty == true
        ? profile!.fullName.trim()
        : 'Lee Shop Customer';
    final String initial = name.isNotEmpty ? name[0].toUpperCase() : 'L';
    final String subtitle = profile?.phone?.trim().isNotEmpty == true
        ? profile!.phone!.trim()
        : profile?.role == UserRole.admin
        ? 'Admin account'
        : 'Customer account';

    return <Widget>[
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: <Color>[Color(0xFFFFF7ED), Color(0xFFFFEDD5)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 58,
              height: 58,
              decoration: const BoxDecoration(
                color: AppTheme.brandOrange,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                initial,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.brandNavy,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      _accountTile(
        key: const Key('account_orders_tile'),
        icon: Icons.receipt_long_rounded,
        title: 'My Orders',
        subtitle: 'Track and review your orders',
        onTap: _openOrders,
      ),
      _accountTile(
        key: const Key('account_notifications_tile'),
        icon: Icons.notifications_none_rounded,
        title: 'Notifications',
        subtitle: 'Order updates and alerts',
        onTap: _openNotifications,
      ),
      if (widget.workerHiringEnabled)
        _accountTile(
          key: const Key('account_work_hire_tile'),
          icon: Icons.handyman_rounded,
          title: 'Work Hire',
          subtitle: 'Find and book local workers',
          onTap: _openWorkHire,
        ),
      _accountTile(
        key: const Key('account_settings_tile'),
        icon: Icons.settings_outlined,
        title: 'Settings',
        subtitle: 'Addresses, profile and app settings',
        onTap: _openSettings,
      ),
      _accountTile(
        key: const Key('account_sign_out_tile'),
        icon: Icons.logout_rounded,
        title: 'Sign out',
        subtitle: 'Sign out of this account',
        onTap: _signOut,
        color: const Color(0xFFEF4444),
      ),
    ];
  }

  Widget _accountTile({
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    Color color = AppTheme.brandOrange,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: key,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          leading: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 21),
          ),
          title: Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: AppTheme.brandNavy,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
          ),
          trailing: const Icon(
            Icons.chevron_right_rounded,
            color: Color(0xFF94A3B8),
          ),
          onTap: onTap,
        ),
      ),
    );
  }

  Widget _buildErrorCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: <Widget>[
          const Icon(
            Icons.cloud_off_rounded,
            size: 42,
            color: Color(0xFF94A3B8),
          ),
          const SizedBox(height: 10),
          Text(
            _error ?? 'Could not load products.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('home_retry_button'),
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader({required String title, Widget? action}) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppTheme.brandNavy,
              letterSpacing: -0.3,
            ),
          ),
        ),
        ?action,
      ],
    );
  }

  Widget _buildBanner(BuildContext context, ProductRepository? repo) {
    final List<ProductModel> featured = _products.take(3).toList();
    if (featured.isEmpty) {
      return Container(
        key: const Key('home_banner'),
        height: 176,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(
            colors: <Color>[Color(0xFFF97316), Color(0xFFFBBF24)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        padding: const EdgeInsets.all(20),
        alignment: Alignment.centerLeft,
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Lee Shop',
              style: TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w900,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Fresh picks, delivered to your door.',
              style: TextStyle(color: Colors.white, fontSize: 14),
            ),
          ],
        ),
      );
    }

    return Column(
      key: const Key('home_banner'),
      children: <Widget>[
        SizedBox(
          height: 176,
          child: PageView.builder(
            controller: _bannerController,
            itemCount: featured.length,
            onPageChanged: (int index) => setState(() => _bannerIndex = index),
            itemBuilder: (BuildContext context, int index) {
              final ProductModel product = featured[index];
              final String? imageUrl = _imageUrlFor(product, repo);
              return GestureDetector(
                key: Key('home_banner_item_${product.id}'),
                onTap: () => _openProduct(product),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      if (imageUrl != null)
                        Image.network(
                          imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              const _BannerFallbackBackground(),
                        )
                      else
                        const _BannerFallbackBackground(),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: <Color>[
                              Color(0xCC0F172A),
                              Color(0x330F172A),
                              Colors.transparent,
                            ],
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 20,
                        right: 20,
                        bottom: 22,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              product.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.w900,
                                height: 1.05,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              product.description?.trim().isNotEmpty == true
                                  ? product.description!.trim()
                                  : 'Pure & Fresh',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            for (int i = 0; i < featured.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _bannerIndex ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == _bannerIndex
                      ? AppTheme.brandOrange
                      : const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildWorkHireCard() {
    return Container(
      key: const Key('home_work_hire_card'),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFFEFF6FF), Color(0xFFDBEAFE)],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _openWorkHire,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppTheme.brandBlue,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.handyman_rounded,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Work Hire',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: AppTheme.brandNavy,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Find trusted local workers near you',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.arrow_forward_rounded,
                  color: AppTheme.brandBlue,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryChips() {
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: <Widget>[
          _categoryChip(
            key: const Key('home_category_chip_all'),
            label: 'All',
            selected: _selectedCategoryId == null,
            onTap: () => setState(() => _selectedCategoryId = null),
          ),
          for (final CategoryModel category in _categories) ...<Widget>[
            const SizedBox(width: 8),
            _categoryChip(
              key: Key('home_category_chip_${category.id}'),
              label: category.name,
              selected: _selectedCategoryId == category.id,
              onTap: () => setState(() {
                _selectedCategoryId = _selectedCategoryId == category.id
                    ? null
                    : category.id;
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _categoryChip({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: selected ? AppTheme.brandNavy : const Color(0xFFEEF1F7),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : const Color(0xFF475569),
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildProductList(
    BuildContext context,
    List<ProductModel> products,
    ProductRepository? repo, {
    bool showBestSeller = true,
  }) {
    if (_loading) return const <Widget>[];
    if (products.isEmpty) {
      return const <Widget>[
        _InlineEmpty(
          message: 'No products found. Try another category or search.',
        ),
      ];
    }
    return <Widget>[
      for (int i = 0; i < products.length; i++)
        StoreProductCard(
          key: ValueKey<String>('card_${products[i].id}'),
          product: products[i],
          imageUrl: _imageUrlFor(products[i], repo),
          showBestSeller: showBestSeller && i == 0,
        ),
    ];
  }
}

class _InlineEmpty extends StatelessWidget {
  const _InlineEmpty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Color(0xFF64748B), fontSize: 13.5),
      ),
    );
  }
}

class _BannerFallbackBackground extends StatelessWidget {
  const _BannerFallbackBackground();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            Color(0xFF7C2D12),
            Color(0xFFF97316),
            Color(0xFFFBBF24),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: const Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: EdgeInsets.only(right: 24),
          child: Icon(
            Icons.shopping_bag_rounded,
            size: 96,
            color: Color(0x33FFFFFF),
          ),
        ),
      ),
    );
  }
}

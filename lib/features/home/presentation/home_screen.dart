import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/config/env.dart';
import '../../auth/presentation/providers/auth_providers.dart';
import '../../cart/presentation/cart_screen.dart';
import '../../cart/presentation/providers/cart_notifier.dart';
import '../../orders/presentation/orders_screen.dart';
import 'category_browse_screen.dart';
import 'widgets/store_bottom_navigation_bar.dart';

/// Storefront home for customers.
///
/// Shows categories, cart, and orders all on one screen. The Material 3 bottom
/// navigation bar exposes the Home, Work Hire (when enabled), Cart and
/// Categories destinations without changing the existing top AppBar actions.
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
  bool _navigationInProgress = false;

  Future<void> _onDestinationSelected(StoreNavDestination destination) async {
    if (destination == _selectedDestination) {
      // Repeated taps on the current destination never stack a new screen.
      return;
    }
    if (destination == StoreNavDestination.workHire &&
        !widget.workerHiringEnabled) {
      return;
    }
    if (_navigationInProgress) return;

    switch (destination) {
      case StoreNavDestination.home:
      case StoreNavDestination.categories:
        // Home and Categories reuse the storefront category content in place.
        setState(() => _selectedDestination = destination);
      case StoreNavDestination.workHire:
      case StoreNavDestination.cart:
        _navigationInProgress = true;
        setState(() => _selectedDestination = destination);
        try {
          if (destination == StoreNavDestination.workHire) {
            await context.push(AppRoutes.workHire);
          } else {
            await Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const CartScreen()));
          }
        } finally {
          _navigationInProgress = false;
          if (mounted) {
            setState(() => _selectedDestination = StoreNavDestination.home);
          }
        }
    }
  }

  void _handleSystemBack(bool didPop, Object? result) {
    if (didPop) return;
    if (_selectedDestination != StoreNavDestination.home) {
      setState(() => _selectedDestination = StoreNavDestination.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<CartState> cartState = ref.watch(cartNotifierProvider);
    final int cartCount = cartState.value?.itemCount ?? 0;
    final bool onHome = _selectedDestination == StoreNavDestination.home;
    final bool onCategories =
        _selectedDestination == StoreNavDestination.categories;

    return PopScope(
      canPop: onHome,
      onPopInvokedWithResult: _handleSystemBack,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Lee_shop'),
          actions: [
            IconButton(
              tooltip: 'My orders',
              icon: const Icon(Icons.receipt_long_outlined),
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const OrdersScreen())),
            ),
            IconButton(
              tooltip: 'Cart',
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const CartScreen())),
              icon: Badge(
                isLabelVisible: cartCount > 0,
                label: Text('$cartCount'),
                child: const Icon(Icons.shopping_cart_outlined),
              ),
            ),
            IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout),
              onPressed: () async {
                await ref.read(authNotifierProvider.notifier).signOut();
                if (context.mounted) context.go(AppRoutes.login);
              },
            ),
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings),
              onPressed: () => context.push(AppRoutes.settings),
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (onHome) ..._homeIntro(),
              if (onCategories) ..._categoriesIntro(),
              // One embedded category content instance is shared by the Home
              // and Categories destinations: no nested Scaffold/AppBar, no
              // duplicate category query.
              const CategoryBrowseScreen(
                key: Key('home_storefront_categories'),
                embedded: true,
              ),
            ],
          ),
        ),
        bottomNavigationBar: StoreBottomNavigationBar(
          selectedDestination: _selectedDestination,
          cartItemCount: cartCount,
          showWorkHire: widget.workerHiringEnabled,
          onDestinationSelected: _onDestinationSelected,
        ),
      ),
    );
  }

  List<Widget> _homeIntro() {
    return <Widget>[
      const Text(
        'Browse categories',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 16),
      const Text(
        'Fresh products sold by weight or piece. '
        'Choose delivery or store pickup at checkout.',
        style: TextStyle(color: Colors.grey, fontSize: 14),
      ),
      const SizedBox(height: 24),
    ];
  }

  List<Widget> _categoriesIntro() {
    return const <Widget>[
      Text(
        'Categories',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
      ),
      SizedBox(height: 8),
      Text(
        'Browse all product categories to find what you need.',
        style: TextStyle(color: Colors.grey, fontSize: 14),
      ),
      SizedBox(height: 24),
    ];
  }
}

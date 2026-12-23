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

/// Storefront home for customers.
/// Shows categories, cart, and orders all on one screen.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<CartState> cartState = ref.watch(cartNotifierProvider);
    final int cartCount = cartState.value?.itemCount ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Lee_shop'),
        actions: [
          IconButton(
            tooltip: 'My orders',
            icon: const Icon(Icons.receipt_long_outlined),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const OrdersScreen())),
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
            onPressed: () => context.go(AppRoutes.settings),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
            if (Env.workerHiringEnabled) ...[
              const SizedBox(height: 16),
              Card(
                child: ListTile(
                  key: const Key('home_work_hire_card'),
                  contentPadding: const EdgeInsets.all(16),
                  leading: const Icon(Icons.work_outline, size: 32),
                  title: Text(
                    'Work Hire',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  subtitle: const Text(
                    'Find local workers or offer your skills',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(AppRoutes.workHire),
                ),
              ),
            ],
            const SizedBox(height: 24),
            // Category browse grid
            Expanded(child: CategoryBrowseScreen()),
          ],
        ),
      ),
    );
  }
}

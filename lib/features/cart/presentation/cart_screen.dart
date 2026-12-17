import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money.dart';
import '../../../core/models/enums.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';
import '../../../core/widgets/weight_quantity_selector.dart';
import '../../catalog/presentation/providers/catalog_providers.dart';
import '../../checkout/presentation/checkout_screen.dart';
import '../data/models/cart_line.dart';
import 'providers/cart_notifier.dart';

class CartScreen extends ConsumerWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<CartState> cartState = ref.watch(cartNotifierProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cart'),
        actions: [
          cartState.value?.isEmpty ?? true
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Clear cart',
                  icon: const Icon(Icons.delete_sweep_outlined),
                  onPressed: () async {
                    final bool? confirmed = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Clear cart?'),
                        content: const Text(
                          'All items will be removed from your cart.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Clear'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true) {
                      await ref.read(cartNotifierProvider.notifier).clear();
                    }
                  },
                ),
        ],
      ),
      body: cartState.when(
        loading: () => const LoadingView(),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Could not load cart: $e', textAlign: TextAlign.center),
                const SizedBox(height: 16),
                AppButton(
                  label: 'Try again',
                  expand: false,
                  onPressed: () =>
                      ref.read(cartNotifierProvider.notifier).load(),
                ),
              ],
            ),
          ),
        ),
        data: (cart) {
          if (cart.isEmpty) {
            return EmptyState(
              icon: Icons.shopping_cart_outlined,
              title: 'Your cart is empty',
              message: 'Add products to start an order.',
              action: AppButton(
                label: 'Continue shopping',
                expand: false,
                onPressed: () => Navigator.of(context).pop(),
              ),
            );
          }
          return Column(
            children: [
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: cart.lines.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) => _CartLineTile(line: cart.lines[i]),
                ),
              ),
              _CartSummary(cart: cart),
            ],
          );
        },
      ),
    );
  }
}

class _CartLineTile extends ConsumerWidget {
  const _CartLineTile({required this.line});

  final CartLine line;

  double get _step {
    if (line.product.unit == ProductUnit.piece) return 1;
    if (line.product.unit == ProductUnit.gram) return 50;
    return 0.25;
  }

  static String _formatQty(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(productRepositoryProvider);
    final String? imageUrl =
        line.product.primaryImagePath == null || repo == null
        ? null
        : repo.getPublicImageUrl(line.product.primaryImagePath!);
    final bool atMax =
        line.product.stockQuantity != null &&
        line.item.quantity + _step > line.product.stockQuantity!;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 64,
                height: 64,
                child: imageUrl == null
                    ? Container(
                        color: Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest,
                        child: const Icon(Icons.image_outlined),
                      )
                    : Image.network(
                        imageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          child: const Icon(Icons.broken_image_outlined),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.product.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${Money.formatPaise(line.product.pricePaise)} / ${line.product.unit.name}',
                  ),
                  Text(
                    'Line total: ${Money.formatPaise(line.lineTotalPaise)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (line.product.unit == ProductUnit.piece)
                    Row(
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: () {
                            final double next = line.item.quantity - 1;
                            if (next >= 1) {
                              ref
                                  .read(cartNotifierProvider.notifier)
                                  .updateQuantity(line, next);
                            }
                          },
                        ),
                        Text(
                          '${_formatQty(line.item.quantity)} ${line.product.unit.name}',
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add_circle_outline),
                          onPressed: atMax
                              ? null
                              : () {
                                  final double next = line.item.quantity + 1;
                                  ref
                                      .read(cartNotifierProvider.notifier)
                                      .updateQuantity(line, next);
                                },
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => ref
                              .read(cartNotifierProvider.notifier)
                              .removeItem(line),
                        ),
                      ],
                    )
                  else
                    Row(
                      children: [
                        WeightQuantitySelector(
                          initialValue: line.item.quantity,
                          unit: line.product.unit.name,
                          min: 0.1,
                          step: line.product.unit == ProductUnit.gram
                              ? 50
                              : 0.25,
                          onChanged: (v) {
                            ref
                                .read(cartNotifierProvider.notifier)
                                .updateQuantity(line, v);
                          },
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => ref
                              .read(cartNotifierProvider.notifier)
                              .removeItem(line),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CartSummary extends ConsumerWidget {
  const _CartSummary({required this.cart});

  final CartState cart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Material(
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${cart.itemCount} item${cart.itemCount == 1 ? '' : 's'}',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  Text(
                    Money.formatPaise(cart.totalPaise),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              AppButton(
                label: 'Proceed to Checkout',
                icon: Icons.arrow_forward,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CheckoutScreen(totalPaise: cart.totalPaise),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

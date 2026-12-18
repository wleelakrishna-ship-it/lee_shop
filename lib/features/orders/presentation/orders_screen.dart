import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money.dart';
import '../../../core/models/enums.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';
import '../../auth/presentation/providers/auth_providers.dart';
import '../../cart/presentation/cart_screen.dart';
import '../data/models/order_model.dart';
import 'order_detail_screen.dart';
import 'order_ui.dart';
import 'providers/order_providers.dart';

class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  List<OrderModel> _orders = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final userId = ref.read(authNotifierProvider).value?.id;
      final repo = ref.read(orderRepositoryProvider);
      if (userId == null || repo == null) {
        if (mounted) {
          setState(() {
            _error = 'Please sign in to view your orders.';
            _loading = false;
          });
        }
        return;
      }
      final orders = await repo.getOrders(userId: userId);
      if (!mounted) return;
      setState(() => _orders = orders);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    final userId = ref.read(authNotifierProvider).value?.id;
    final repo = ref.read(orderRepositoryProvider);
    if (userId == null || repo == null) return;
    try {
      final orders = await repo.getOrders(userId: userId);
      if (!mounted) return;
      setState(() => _orders = orders);
    } catch (_) {
      // Keep the current list if a background refresh fails.
    }
  }

  Future<void> _cancelOrder(OrderModel order) async {
    final repo = ref.read(orderRepositoryProvider);
    if (repo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Supabase is not configured.')),
      );
      return;
    }
    try {
      final updated = await repo.updateOrderStatus(
        order.id,
        OrderStatus.cancelled,
      );
      if (!mounted) return;
      setState(() {
        _orders = _orders.map((o) => o.id == updated.id ? updated : o).toList();
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Order cancelled.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed to cancel order: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Orders'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
          IconButton(
            tooltip: 'Cart',
            icon: const Icon(Icons.shopping_cart_outlined),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const CartScreen())),
          ),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : _error != null
          ? Center(child: Text(_error!))
          : _orders.isEmpty
          ? const EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'No orders yet',
              message: 'Your placed orders will appear here.',
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: _orders.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (ctx, i) {
                  final OrderModel order = _orders[i];
                  return Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(12),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              order.orderNumber,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          Chip(
                            visualDensity: VisualDensity.compact,
                            label: Text(
                              orderStatusLabel(order.status),
                              style: TextStyle(
                                color: orderStatusColor(context, order.status),
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${fulfillmentLabel(order.fulfillmentType)} · '
                              '${paymentMethodLabel(order.paymentMethod)} · '
                              '${paymentStatusLabel(order.paymentStatus)}',
                            ),
                            Text(
                              'Placed ${_formatDate(order.createdAt)}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (isCancellableOrder(order.status)) ...[
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton(
                                  onPressed: () async {
                                    final bool confirmed =
                                        await confirmCancelOrder(
                                          context,
                                          order.orderNumber,
                                        );
                                    if (confirmed) {
                                      await _cancelOrder(order);
                                    }
                                  },
                                  child: const Text('Cancel'),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      trailing: Text(
                        Money.formatPaise(order.totalPaise),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      onTap: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => OrderDetailScreen(order: order),
                          ),
                        );
                        if (mounted) {
                          await _refresh();
                        }
                      },
                    ),
                  );
                },
              ),
            ),
    );
  }

  static String _formatDate(DateTime value) {
    final DateTime local = value.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money.dart';
import '../../../core/models/enums.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';
import '../../orders/data/models/order_model.dart';
import '../../orders/presentation/order_detail_screen.dart';
import '../../orders/presentation/order_ui.dart';
import '../../orders/presentation/providers/order_providers.dart';

class OrderManagementScreen extends ConsumerStatefulWidget {
  const OrderManagementScreen({super.key});

  @override
  ConsumerState<OrderManagementScreen> createState() =>
      _OrderManagementScreenState();
}

class _OrderManagementScreenState extends ConsumerState<OrderManagementScreen> {
  List<OrderModel> _orders = const [];
  bool _loading = true;
  String? _error;
  OrderStatus? _filter;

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
      final repo = ref.read(orderRepositoryProvider);
      if (repo == null) {
        if (mounted) {
          setState(() {
            _error = 'Supabase is not configured.';
            _loading = false;
          });
        }
        return;
      }
      final orders = await repo.getOrders();
      if (!mounted) return;
      setState(() => _orders = orders);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  OrderStatus? _nextStatus(OrderModel order) {
    switch (order.status) {
      case OrderStatus.pending:
        return OrderStatus.confirmed;
      case OrderStatus.confirmed:
        return OrderStatus.preparing;
      case OrderStatus.preparing:
        return order.fulfillmentType == FulfillmentType.delivery
            ? OrderStatus.outForDelivery
            : OrderStatus.readyForPickup;
      case OrderStatus.outForDelivery:
        return OrderStatus.delivered;
      case OrderStatus.readyForPickup:
        return OrderStatus.pickedUp;
      case OrderStatus.delivered:
      case OrderStatus.pickedUp:
      case OrderStatus.cancelled:
        return null;
    }
  }

  String _nextStatusActionLabel(OrderModel order) {
    switch (order.status) {
      case OrderStatus.pending:
        return 'Accept order';
      case OrderStatus.confirmed:
        return 'Start preparing';
      case OrderStatus.preparing:
        return order.fulfillmentType == FulfillmentType.delivery
            ? 'Out for delivery'
            : 'Ready for pickup';
      case OrderStatus.outForDelivery:
        return 'Mark delivered';
      case OrderStatus.readyForPickup:
        return 'Mark picked up';
      case OrderStatus.delivered:
      case OrderStatus.pickedUp:
      case OrderStatus.cancelled:
        return '';
    }
  }

  Future<void> _advance(OrderModel order) async {
    final OrderStatus? next = _nextStatus(order);
    if (next == null) return;
    final repo = ref.read(orderRepositoryProvider);
    if (repo == null) return;
    try {
      await repo.updateOrderStatus(order.id, next);
      // COD is collected when the order is delivered or picked up.
      if (order.paymentMethod == PaymentMethod.cod &&
          (next == OrderStatus.delivered || next == OrderStatus.pickedUp)) {
        await _markPaid(order, reload: false);
      }
      await _load();
    } catch (e) {
      _showError('Could not update order: $e');
    }
  }

  Future<void> _cancel(OrderModel order) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel order?'),
        content: Text('Cancel order ${order.orderNumber}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel order'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final repo = ref.read(orderRepositoryProvider);
      await repo?.updateOrderStatus(order.id, OrderStatus.cancelled);
      await _load();
    } catch (e) {
      _showError('Could not cancel order: $e');
    }
  }

  Future<void> _markPaid(OrderModel order, {bool reload = true}) async {
    final repo = ref.read(orderRepositoryProvider);
    if (repo == null) return;
    try {
      await repo.updatePaymentStatus(order.id, PaymentStatus.paid);
      final existing = await repo.getPaymentRecords(order.id);
      final DateTime now = DateTime.now();
      if (existing.isEmpty) {
        await repo.createPaymentRecord(
          PaymentRecordModel(
            id: '',
            orderId: order.id,
            method: order.paymentMethod,
            status: PaymentStatus.paid,
            amountPaise: order.totalPaise,
            paidAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
      } else {
        await repo.updatePaymentRecord(
          existing.first.copyWith(status: PaymentStatus.paid, paidAt: now),
        );
      }
      if (reload) await _load();
    } catch (e) {
      _showError('Could not mark payment as paid: $e');
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  List<OrderModel> get _visibleOrders => _filter == null
      ? _orders
      : _orders.where((o) => o.status == _filter).toList();

  @override
  Widget build(BuildContext context) {
    final List<OrderModel> visible = _visibleOrders;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Orders'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : _error != null
          ? Center(child: Text(_error!))
          : Column(
              children: [
                SizedBox(
                  height: 52,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text('All (${_orders.length})'),
                          selected: _filter == null,
                          onSelected: (_) => setState(() => _filter = null),
                        ),
                      ),
                      for (final OrderStatus status in OrderStatus.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(
                              '${orderStatusLabel(status)} '
                              '(${_orders.where((o) => o.status == status).length})',
                            ),
                            selected: _filter == status,
                            onSelected: (_) => setState(() => _filter = status),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: visible.isEmpty
                      ? EmptyState(
                          icon: Icons.receipt_long_outlined,
                          title: _orders.isEmpty
                              ? 'No orders yet'
                              : 'No orders in this status',
                          message: _orders.isEmpty
                              ? 'Customer orders will appear here.'
                              : 'Choose another filter to see more orders.',
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.separated(
                            padding: const EdgeInsets.all(12),
                            itemCount: visible.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (ctx, i) => _OrderCard(
                              order: visible[i],
                              nextStatus: _nextStatus(visible[i]),
                              nextActionLabel: _nextStatusActionLabel(
                                visible[i],
                              ),
                              onAdvance: () => _advance(visible[i]),
                              onCancel: () => _cancel(visible[i]),
                              onMarkPaid:
                                  visible[i].paymentStatus == PaymentStatus.paid
                                  ? null
                                  : () => _markPaid(visible[i]),
                              onDetails: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      OrderDetailScreen(order: visible[i]),
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
              ],
            ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.nextStatus,
    required this.nextActionLabel,
    required this.onAdvance,
    required this.onCancel,
    required this.onMarkPaid,
    required this.onDetails,
  });

  final OrderModel order;
  final OrderStatus? nextStatus;
  final String nextActionLabel;
  final VoidCallback onAdvance;
  final VoidCallback onCancel;
  final VoidCallback? onMarkPaid;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final bool canCancel =
        order.status != OrderStatus.cancelled &&
        order.status != OrderStatus.delivered &&
        order.status != OrderStatus.pickedUp;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onDetails,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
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
              const SizedBox(height: 6),
              Text(
                '${fulfillmentLabel(order.fulfillmentType)} · '
                '${paymentMethodLabel(order.paymentMethod)} · '
                '${paymentStatusLabel(order.paymentStatus)}',
              ),
              Text(
                'Customer: ${order.userId.substring(0, 8)}… · '
                'Total ${Money.formatPaise(order.totalPaise)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (order.notes != null) ...[
                const SizedBox(height: 4),
                Text(
                  order.notes!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (nextStatus != null)
                    FilledButton.tonal(
                      onPressed: onAdvance,
                      child: Text(nextActionLabel),
                    ),
                  if (onMarkPaid != null)
                    OutlinedButton(
                      onPressed: onMarkPaid,
                      child: const Text('Mark paid'),
                    ),
                  if (canCancel)
                    TextButton(
                      onPressed: onCancel,
                      child: const Text('Cancel'),
                    ),
                  TextButton(
                    onPressed: onDetails,
                    child: const Text('Details'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

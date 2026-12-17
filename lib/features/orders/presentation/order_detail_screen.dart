import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money.dart';
import '../../../core/models/enums.dart';
import '../../../core/widgets/loading_view.dart';
import '../../auth/data/models/address_model.dart';
import '../../auth/presentation/providers/auth_providers.dart';
import '../data/models/order_model.dart';
import 'order_ui.dart';
import 'providers/order_providers.dart';

class OrderDetailScreen extends ConsumerStatefulWidget {
  const OrderDetailScreen({super.key, required this.order});

  final OrderModel order;

  @override
  ConsumerState<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends ConsumerState<OrderDetailScreen> {
  List<OrderItemModel> _items = const [];
  List<PaymentRecordModel> _payments = const [];
  AddressModel? _address;
  bool _loading = true;
  String? _error;
  OrderModel? _order;

  @override
  void initState() {
    super.initState();
    _order = widget.order;
    _load();
  }

  Future<void> _cancelOrder() async {
    final repo = ref.read(orderRepositoryProvider);
    if (repo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Supabase is not configured.')),
      );
      return;
    }
    try {
      final updated = await repo.updateOrderStatus(
        _order!.id,
        OrderStatus.cancelled,
      );
      if (!mounted) return;
      setState(() {
        _order = updated;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Order cancelled.')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to cancel order: $e')));
      }
    }
  }

  Future<void> _load() async {
    final repo = ref.read(orderRepositoryProvider);
    if (repo == null) {
      setState(() {
        _error = 'Supabase is not configured.';
        _loading = false;
      });
      return;
    }
    try {
      final items = await repo.getOrderItems(_order!.id);
      final payments = await repo.getPaymentRecords(_order!.id);
      AddressModel? address;
      final addressId = _order!.deliveryAddressId;
      final addressRepo = ref.read(addressRepositoryProvider);
      if (addressId != null && addressRepo != null) {
        address = await addressRepo.getAddress(addressId);
      }
      if (!mounted) return;
      setState(() {
        _items = items;
        _payments = payments;
        _address = address;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final OrderModel order = _order!;
    return Scaffold(
      appBar: AppBar(
        title: Text(order.orderNumber),
        actions: [
          if (isCancellableOrder(order.status))
            IconButton(
              tooltip: 'Cancel Order',
              icon: const Icon(Icons.cancel),
              onPressed: () async {
                final bool confirmed = await confirmCancelOrder(
                  context,
                  order.orderNumber,
                );
                if (confirmed) {
                  await _cancelOrder();
                }
              },
            ),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : _error != null
          ? Center(child: Text(_error!))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  orderStatusLabel(order.status),
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(
                                        color: orderStatusColor(
                                          context,
                                          order.status,
                                        ),
                                      ),
                                ),
                              ),
                              Chip(
                                label: Text(
                                  paymentStatusLabel(order.paymentStatus),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _DetailRow(
                            label: 'Fulfillment',
                            value: fulfillmentLabel(order.fulfillmentType),
                          ),
                          _DetailRow(
                            label: 'Payment',
                            value: paymentMethodLabel(order.paymentMethod),
                          ),
                          _DetailRow(
                            label: 'Placed',
                            value: _formatDate(order.createdAt),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Items', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Card(
                    child: Column(
                      children: [
                        for (final item in _items)
                          ListTile(
                            title: Text(item.productName),
                            subtitle: Text(
                              '${_formatQty(item.quantity)} ${item.unit.name} '
                              '× ${Money.formatPaise(item.unitPricePaise)}',
                            ),
                            trailing: Text(
                              Money.formatPaise(item.lineTotalPaise),
                            ),
                          ),
                        if (_items.isEmpty)
                          const ListTile(title: Text('No items found')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          _DetailRow(
                            label: 'Subtotal',
                            value: Money.formatPaise(order.subtotalPaise),
                          ),
                          _DetailRow(
                            label: 'Delivery fee',
                            value: Money.formatPaise(order.deliveryFeePaise),
                          ),
                          const Divider(),
                          _DetailRow(
                            label: 'Total',
                            value: Money.formatPaise(order.totalPaise),
                            bold: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_address != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Delivery address',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.location_on_outlined),
                        title: Text(_address!.line1),
                        subtitle: Text(
                          '${_address!.line2 == null ? '' : '${_address!.line2}, '}'
                          '${_address!.city}, ${_address!.state} - '
                          '${_address!.pincode}'
                          '${_address!.phone == null ? '' : '\nPhone: ${_address!.phone}'}',
                        ),
                        isThreeLine: true,
                      ),
                    ),
                  ],
                  if (order.notes != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Notes',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(order.notes!),
                      ),
                    ),
                  ],
                  if (_payments.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Payments',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Card(
                      child: Column(
                        children: [
                          for (final payment in _payments)
                            ListTile(
                              leading: const Icon(Icons.payments_outlined),
                              title: Text(
                                '${paymentMethodLabel(payment.method)} · '
                                '${paymentStatusLabel(payment.status)}',
                              ),
                              subtitle: Text(
                                payment.upiTransactionId == null
                                    ? Money.formatPaise(payment.amountPaise)
                                    : 'Ref: ${payment.upiTransactionId}',
                              ),
                              trailing: Text(
                                Money.formatPaise(payment.amountPaise),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                ],
              ),
            ),
    );
  }

  static String _formatQty(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  static String _formatDate(DateTime value) {
    final DateTime local = value.toLocal();
    final String hour = local.hour.toString().padLeft(2, '0');
    final String minute = local.minute.toString().padLeft(2, '0');
    return '${local.day}/${local.month}/${local.year} $hour:$minute';
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    this.bold = false,
  });

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final TextStyle? style = bold
        ? Theme.of(context).textTheme.titleMedium
        : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(value, textAlign: TextAlign.end, style: style),
          ),
        ],
      ),
    );
  }
}

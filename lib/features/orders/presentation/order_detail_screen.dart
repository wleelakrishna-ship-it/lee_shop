import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money.dart';
import '../../../core/models/enums.dart';
import '../../../core/widgets/loading_view.dart';
import '../../auth/data/models/address_model.dart';
import '../../auth/presentation/providers/auth_providers.dart';
import '../../reviews/data/models/review_model.dart';
import '../../reviews/presentation/providers/review_providers.dart';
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
  Map<String, ReviewModel> _reviewsByProductId = const {};
  bool _loading = true;
  String? _error;
  OrderModel? _order;
  String? _savingReviewProductId;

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

  Future<void> _showReviewDialog(OrderItemModel item) async {
    final order = _order;
    final userId = ref.read(authNotifierProvider).value?.id;
    final reviewRepo = ref.read(reviewRepositoryProvider);
    if (order == null || userId == null || reviewRepo == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please sign in to review this product.')),
      );
      return;
    }

    final existing = _reviewsByProductId[item.productId];
    int selectedRating = existing?.rating ?? 5;
    final commentController = TextEditingController(
      text: existing?.comment ?? '',
    );
    String? validationError;

    final bool? shouldSave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: Text(existing == null ? 'Review product' : 'Edit review'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.productName,
                      style: Theme.of(dialogContext).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 12),
                    const Text('Rating'),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List<Widget>.generate(5, (index) {
                        final value = index + 1;
                        return IconButton(
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          tooltip: '$value star${value == 1 ? '' : 's'}',
                          onPressed: () {
                            setDialogState(() {
                              selectedRating = value;
                              validationError = null;
                            });
                          },
                          icon: Icon(
                            value <= selectedRating
                                ? Icons.star
                                : Icons.star_border,
                            color: Colors.amber.shade700,
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: commentController,
                      maxLines: 3,
                      maxLength: 500,
                      decoration: const InputDecoration(
                        labelText: 'Comment (optional)',
                        hintText: 'How was the product?',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (validationError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        validationError!,
                        style: TextStyle(
                          color: Theme.of(dialogContext).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    if (selectedRating < 1 || selectedRating > 5) {
                      setDialogState(() {
                        validationError = 'Please select a rating.';
                      });
                      return;
                    }
                    Navigator.pop(dialogContext, true);
                  },
                  child: const Text('Submit'),
                ),
              ],
            );
          },
        );
      },
    );

    final comment = commentController.text.trim();
    commentController.dispose();
    if (shouldSave != true || !mounted) return;

    setState(() => _savingReviewProductId = item.productId);
    try {
      final saved = await reviewRepo.upsertReview(
        productId: item.productId,
        userId: userId,
        orderId: order.id,
        rating: selectedRating,
        comment: comment.isEmpty ? null : comment,
      );
      if (!mounted) return;
      setState(() {
        _reviewsByProductId = {..._reviewsByProductId, item.productId: saved};
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            existing == null ? 'Review submitted.' : 'Review updated.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save review: $e')));
    } finally {
      if (mounted) {
        setState(() => _savingReviewProductId = null);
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
      final reviewsByProductId = await _loadMyReviewsForOrder();
      if (!mounted) return;
      setState(() {
        _items = items;
        _payments = payments;
        _address = address;
        _reviewsByProductId = reviewsByProductId;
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

  Future<Map<String, ReviewModel>> _loadMyReviewsForOrder() async {
    final order = _order;
    if (order == null || !isReviewableOrder(order.status)) {
      return const {};
    }
    final userId = ref.read(authNotifierProvider).value?.id;
    final reviewRepo = ref.read(reviewRepositoryProvider);
    if (userId == null || reviewRepo == null) return const {};
    try {
      final reviews = await reviewRepo.getMyOrderReviews(
        orderId: order.id,
        userId: userId,
      );
      return {for (final review in reviews) review.productId: review};
    } catch (_) {
      // Reviews are optional; keep the order details usable.
      return const {};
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
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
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
                                if (isReviewableOrder(order.status))
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      0,
                                      16,
                                      8,
                                    ),
                                    child: _ReviewAction(
                                      review:
                                          _reviewsByProductId[item.productId],
                                      isSaving:
                                          _savingReviewProductId ==
                                          item.productId,
                                      onPressed: () => _showReviewDialog(item),
                                    ),
                                  ),
                              ],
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

class _ReviewAction extends StatelessWidget {
  const _ReviewAction({
    required this.review,
    required this.isSaving,
    required this.onPressed,
  });

  final ReviewModel? review;
  final bool isSaving;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final existing = review;
    if (existing == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: isSaving ? null : onPressed,
          icon: isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.star_outline),
          label: const Text('Write review'),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ...List<Widget>.generate(5, (index) {
              final value = index + 1;
              return Icon(
                value <= existing.rating ? Icons.star : Icons.star_border,
                size: 18,
                color: Colors.amber.shade700,
              );
            }),
            const SizedBox(width: 8),
            Text(
              '${existing.rating}/5',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Spacer(),
            TextButton(
              onPressed: isSaving ? null : onPressed,
              child: const Text('Edit'),
            ),
          ],
        ),
        if (existing.comment != null && existing.comment!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              existing.comment!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

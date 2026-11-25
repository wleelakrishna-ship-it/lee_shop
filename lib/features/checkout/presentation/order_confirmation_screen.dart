import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money.dart';
import '../../../core/models/enums.dart';
import '../../../core/widgets/app_button.dart';
import '../../orders/data/models/order_model.dart';
import '../../orders/presentation/orders_screen.dart';

class OrderConfirmationScreen extends ConsumerWidget {
  const OrderConfirmationScreen({super.key, required this.order});

  final OrderModel order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isCod = order.paymentMethod == PaymentMethod.cod;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Order placed'),
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Icon(
            Icons.check_circle,
            size: 72,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text(
            'Thank you!',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            'Your order has been placed successfully.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _Row(label: 'Order number', value: order.orderNumber),
                  _Row(
                    label: 'Fulfillment',
                    value: order.fulfillmentType == FulfillmentType.delivery
                        ? 'Delivery'
                        : 'Pickup',
                  ),
                  _Row(
                    label: 'Payment method',
                    value: isCod ? 'Cash on Delivery' : 'UPI',
                  ),
                  _Row(
                    label: 'Payment status',
                    value: order.paymentStatus.name.toUpperCase(),
                  ),
                  _Row(label: 'Order status', value: order.status.name),
                  const Divider(height: 24),
                  _Row(
                    label: 'Total',
                    value: Money.formatPaise(order.totalPaise),
                    bold: true,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isCod
                ? 'Please keep the exact amount ready. You can pay when the '
                      'order is delivered or picked up.'
                : 'Your order will be confirmed after the store verifies your '
                      'UPI payment.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 24),
          AppButton(
            label: 'View my orders',
            icon: Icons.receipt_long,
            onPressed: () => Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const OrdersScreen()),
              (route) => route.isFirst,
            ),
          ),
          const SizedBox(height: 8),
          AppButton(
            label: 'Continue shopping',
            variant: AppButtonVariant.outlined,
            onPressed: () =>
                Navigator.of(context).popUntil((route) => route.isFirst),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, this.bold = false});

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final TextStyle? style = bold
        ? Theme.of(context).textTheme.titleMedium
        : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(value, textAlign: TextAlign.end, style: style),
          ),
        ],
      ),
    );
  }
}

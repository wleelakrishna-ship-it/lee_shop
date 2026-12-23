import 'package:flutter/material.dart';

import '../../../core/models/enums.dart';

String orderStatusLabel(OrderStatus status) {
  switch (status) {
    case OrderStatus.pending:
      return 'Pending';
    case OrderStatus.confirmed:
      return 'Confirmed';
    case OrderStatus.preparing:
      return 'Preparing';
    case OrderStatus.outForDelivery:
      return 'Out for delivery';
    case OrderStatus.readyForPickup:
      return 'Ready for pickup';
    case OrderStatus.delivered:
      return 'Delivered';
    case OrderStatus.pickedUp:
      return 'Picked up';
    case OrderStatus.cancelled:
      return 'Cancelled';
  }
}

String fulfillmentLabel(FulfillmentType type) {
  return type == FulfillmentType.delivery ? 'Delivery' : 'Pickup';
}

String paymentMethodLabel(PaymentMethod method) {
  return method == PaymentMethod.cod ? 'Cash on Delivery' : 'UPI';
}

String paymentStatusLabel(PaymentStatus status) {
  switch (status) {
    case PaymentStatus.pending:
      return 'Pending';
    case PaymentStatus.paid:
      return 'Paid';
    case PaymentStatus.failed:
      return 'Failed';
    case PaymentStatus.refunded:
      return 'Refunded';
  }
}

Color orderStatusColor(BuildContext context, OrderStatus status) {
  final ColorScheme colors = Theme.of(context).colorScheme;
  switch (status) {
    case OrderStatus.pending:
      return colors.tertiary;
    case OrderStatus.confirmed:
    case OrderStatus.preparing:
      return colors.primary;
    case OrderStatus.outForDelivery:
    case OrderStatus.readyForPickup:
      return colors.secondary;
    case OrderStatus.delivered:
    case OrderStatus.pickedUp:
      return Colors.green.shade700;
    case OrderStatus.cancelled:
      return colors.error;
  }
}

bool isCancellableOrder(OrderStatus status) {
  return status == OrderStatus.pending ||
      status == OrderStatus.confirmed ||
      status == OrderStatus.preparing;
}

bool isReviewableOrder(OrderStatus status) {
  return status == OrderStatus.delivered || status == OrderStatus.pickedUp;
}

Future<bool> confirmCancelOrder(
  BuildContext context,
  String orderNumber,
) async {
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Cancel order'),
      content: Text('Cancel order $orderNumber? This cannot be undone.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Keep order'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Cancel order'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

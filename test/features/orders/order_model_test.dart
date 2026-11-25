import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/models/enums.dart';
import 'package:lee_shop/features/orders/data/models/order_model.dart';

void main() {
  group('PaymentRecordModel.copyWith', () {
    test('marks a pending payment as paid and keeps its identity', () {
      final DateTime now = DateTime.utc(2026, 1, 1);
      final record = PaymentRecordModel(
        id: 'pay1',
        orderId: 'o1',
        method: PaymentMethod.upi,
        status: PaymentStatus.pending,
        amountPaise: 5000,
        createdAt: now,
        updatedAt: now,
      );

      final paid = record.copyWith(
        status: PaymentStatus.paid,
        paidAt: DateTime.utc(2026, 1, 2),
      );

      expect(paid.id, 'pay1');
      expect(paid.orderId, 'o1');
      expect(paid.method, PaymentMethod.upi);
      expect(paid.status, PaymentStatus.paid);
      expect(paid.amountPaise, 5000);
      expect(paid.paidAt, DateTime.utc(2026, 1, 2));
    });
  });

  group('OrderModel JSON', () {
    test('round-trips snake_case status values', () {
      final DateTime now = DateTime.utc(2026, 1, 1);
      final order = OrderModel(
        id: 'o1',
        userId: 'u1',
        orderNumber: 'LS-1',
        status: OrderStatus.readyForPickup,
        fulfillmentType: FulfillmentType.pickup,
        paymentMethod: PaymentMethod.cod,
        paymentStatus: PaymentStatus.pending,
        subtotalPaise: 1000,
        deliveryFeePaise: 0,
        totalPaise: 1000,
        createdAt: now,
        updatedAt: now,
      );

      final json = order.toJson();
      expect(json['status'], 'ready_for_pickup');
      expect(json['fulfillment_type'], 'pickup');

      final parsed = OrderModel.fromJson(json);
      expect(parsed.status, OrderStatus.readyForPickup);
      expect(parsed.fulfillmentType, FulfillmentType.pickup);
    });
  });
}

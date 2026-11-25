import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/features/notifications/data/models/notification_model.dart';

void main() {
  group('NotificationModel.fromJson', () {
    test('parses order payload with items and customer details', () {
      final NotificationModel model = NotificationModel.fromJson(
        <String, dynamic>{
          'id': 'n1',
          'user_id': 'admin1',
          'title': 'New order LS-1',
          'body': 'From Ram · Delivery · ₹650.00',
          'type': 'order_placed',
          'is_read': false,
          'created_at': '2026-11-25T10:00:00.000Z',
          'payload': <String, dynamic>{
            'order_id': 'o1',
            'order_number': 'LS-1',
            'customer_name': 'Ram',
            'customer_email': 'ram@example.in',
            'fulfillment': 'delivery',
            'payment_method': 'cod',
            'total_paise': 65000,
            'items': <dynamic>[
              <String, dynamic>{
                'product_name': 'Live Kenda',
                'quantity': 0.5,
                'unit': 'kg',
                'line_total_paise': 6500,
              },
              <String, dynamic>{
                'product_name': 'Soap',
                'quantity': 2,
                'unit': 'piece',
                'line_total_paise': 58500,
              },
            ],
          },
        },
      );

      expect(model.id, 'n1');
      expect(model.userId, 'admin1');
      expect(model.isRead, isFalse);
      expect(model.orderId, 'o1');
      expect(model.orderNumber, 'LS-1');
      expect(model.customerName, 'Ram');
      expect(model.customerEmail, 'ram@example.in');
      expect(model.fulfillment, 'delivery');
      expect(model.paymentMethod, 'cod');
      expect(model.totalPaise, 65000);
      expect(model.items.length, 2);
      expect(model.items.first.productName, 'Live Kenda');
      expect(model.items.first.quantity, 0.5);
      expect(model.items.first.unit, 'kg');
      expect(model.items.first.lineTotalPaise, 6500);
      expect(model.items.last.quantity, 2);
      expect(model.createdAt, DateTime.utc(2026, 11, 25, 10));
    });

    test('tolerates missing payload and malformed items', () {
      final NotificationModel model = NotificationModel.fromJson(
        <String, dynamic>{
          'id': 'n2',
          'user_id': 'admin1',
          'title': 'Hello',
          'body': 'No payload',
          'created_at': '2026-11-25T10:00:00.000Z',
        },
      );

      expect(model.payload, isEmpty);
      expect(model.items, isEmpty);
      expect(model.orderId, isEmpty);
      expect(model.totalPaise, 0);
      expect(model.isRead, isFalse);
      expect(model.type, 'order_placed');
    });
  });
}

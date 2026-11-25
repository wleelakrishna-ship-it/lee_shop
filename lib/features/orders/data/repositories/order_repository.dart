import '../../../../core/models/enums.dart';
import '../models/order_model.dart';

/// Contract for order data access.
abstract class OrderRepository {
  Future<List<OrderModel>> getOrders({
    String? userId,
    OrderStatus? status,
    int limit = 50,
    int offset = 0,
  });

  Future<OrderModel?> getOrder(String orderId);
  Future<OrderModel> createOrder(OrderModel order);
  Future<OrderModel> updateOrderStatus(String orderId, OrderStatus status);
  Future<OrderModel> updatePaymentStatus(String orderId, PaymentStatus status);

  Future<List<OrderItemModel>> getOrderItems(String orderId);
  Future<OrderItemModel> addOrderItem(OrderItemModel item);
  Future<List<OrderItemModel>> addOrderItems(List<OrderItemModel> items);

  Future<List<PaymentRecordModel>> getPaymentRecords(String orderId);
  Future<PaymentRecordModel> createPaymentRecord(PaymentRecordModel record);
  Future<PaymentRecordModel> updatePaymentRecord(PaymentRecordModel record);
}

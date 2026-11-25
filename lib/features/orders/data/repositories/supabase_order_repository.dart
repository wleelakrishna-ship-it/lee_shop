// ignore_for_file: prefer_initializing_formals

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/models/enums.dart';
import '../models/order_model.dart';
import 'order_repository.dart';

class SupabaseOrderRepository implements OrderRepository {
  SupabaseOrderRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  @override
  Future<List<OrderModel>> getOrders({
    String? userId,
    OrderStatus? status,
    int limit = 50,
    int offset = 0,
  }) async {
    var query = _client.from('orders').select();
    if (userId != null) {
      query = query.eq('user_id', userId);
    }
    if (status != null) {
      query = query.eq('status', _statusToString(status));
    }
    final List<dynamic> data = await query
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1);
    return data
        .map((e) => OrderModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<OrderModel?> getOrder(String orderId) async {
    final Map<String, dynamic>? data = await _client
        .from('orders')
        .select()
        .eq('id', orderId)
        .maybeSingle();
    if (data == null) return null;
    return OrderModel.fromJson(data);
  }

  @override
  Future<OrderModel> createOrder(OrderModel order) async {
    final Map<String, dynamic> data = await _client
        .from('orders')
        .insert(
          order.toJson()
            ..remove('id')
            ..remove('created_at')
            ..remove('updated_at'),
        )
        .select()
        .single();
    return OrderModel.fromJson(data);
  }

  @override
  Future<OrderModel> updateOrderStatus(
    String orderId,
    OrderStatus status,
  ) async {
    final Map<String, dynamic> data = await _client
        .from('orders')
        .update({
          'status': _statusToString(status),
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('id', orderId)
        .select()
        .single();
    return OrderModel.fromJson(data);
  }

  @override
  Future<OrderModel> updatePaymentStatus(
    String orderId,
    PaymentStatus status,
  ) async {
    final Map<String, dynamic> data = await _client
        .from('orders')
        .update({
          'payment_status': _paymentStatusToString(status),
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('id', orderId)
        .select()
        .single();
    return OrderModel.fromJson(data);
  }

  @override
  Future<List<OrderItemModel>> getOrderItems(String orderId) async {
    final List<dynamic> data = await _client
        .from('order_items')
        .select()
        .eq('order_id', orderId)
        .order('created_at');
    return data
        .map((e) => OrderItemModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<OrderItemModel> addOrderItem(OrderItemModel item) async {
    final Map<String, dynamic> data = await _client
        .from('order_items')
        .insert(
          item.toJson()
            ..remove('id')
            ..remove('created_at'),
        )
        .select()
        .single();
    return OrderItemModel.fromJson(data);
  }

  @override
  Future<List<OrderItemModel>> addOrderItems(List<OrderItemModel> items) async {
    if (items.isEmpty) return const [];
    final List<Map<String, dynamic>> payload = items
        .map(
          (item) => item.toJson()
            ..remove('id')
            ..remove('created_at'),
        )
        .toList();
    final List<dynamic> data = await _client
        .from('order_items')
        .insert(payload)
        .select();
    return data
        .map((e) => OrderItemModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<PaymentRecordModel>> getPaymentRecords(String orderId) async {
    final List<dynamic> data = await _client
        .from('payment_records')
        .select()
        .eq('order_id', orderId)
        .order('created_at');
    return data
        .map((e) => PaymentRecordModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<PaymentRecordModel> createPaymentRecord(
    PaymentRecordModel record,
  ) async {
    final Map<String, dynamic> data = await _client
        .from('payment_records')
        .insert(
          record.toJson()
            ..remove('id')
            ..remove('created_at')
            ..remove('updated_at'),
        )
        .select()
        .single();
    return PaymentRecordModel.fromJson(data);
  }

  @override
  Future<PaymentRecordModel> updatePaymentRecord(
    PaymentRecordModel record,
  ) async {
    final Map<String, dynamic> data = await _client
        .from('payment_records')
        .update(
          record.toJson()
            ..remove('id')
            ..remove('order_id')
            ..remove('created_at'),
        )
        .eq('id', record.id)
        .select()
        .single();
    return PaymentRecordModel.fromJson(data);
  }

  String _statusToString(OrderStatus status) {
    switch (status) {
      case OrderStatus.outForDelivery:
        return 'out_for_delivery';
      case OrderStatus.readyForPickup:
        return 'ready_for_pickup';
      case OrderStatus.pickedUp:
        return 'picked_up';
      default:
        return status.name;
    }
  }

  String _paymentStatusToString(PaymentStatus status) {
    return status.name;
  }
}

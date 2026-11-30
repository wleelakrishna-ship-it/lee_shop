// ignore_for_file: prefer_initializing_formals

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/notification_model.dart';
import 'notification_repository.dart';

class SupabaseNotificationRepository implements NotificationRepository {
  SupabaseNotificationRepository({required SupabaseClient client})
    : _client = client;

  final SupabaseClient _client;

  @override
  Future<List<NotificationModel>> getNotifications({int limit = 50}) async {
    final List<dynamic> data = await _client
        .from('notifications')
        .select()
        .order('is_read', ascending: true)
        .order('created_at', ascending: false)
        .limit(limit);
    return data
        .map((e) => NotificationModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> markRead(String notificationId) async {
    await _client
        .from('notifications')
        .update({'is_read': true})
        .eq('id', notificationId);
  }

  @override
  Future<void> markAllRead() async {
    await _client
        .from('notifications')
        .update({'is_read': true})
        .eq('is_read', false);
  }

  @override
  Future<void> createNotification({
    required String userId,
    required String title,
    required String body,
    required String type,
    required Map<String, dynamic> payload,
  }) async {
    await _client.from('notifications').insert({
      'user_id': userId,
      'title': title,
      'body': body,
      'type': type,
      'payload': payload,
    });
  }
}

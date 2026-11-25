import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/providers/supabase_provider.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/models/notification_model.dart';
import '../../data/repositories/notification_repository.dart';
import '../../data/repositories/supabase_notification_repository.dart';

final Provider<NotificationRepository?> notificationRepositoryProvider =
    Provider<NotificationRepository?>((ref) {
      final SupabaseClient? client = ref.watch(supabaseClientProvider);
      if (client == null) return null;
      return SupabaseNotificationRepository(client: client);
    });

/// Notifications for the signed-in admin, newest unread first.
final FutureProvider<List<NotificationModel>> notificationsProvider =
    FutureProvider<List<NotificationModel>>((ref) async {
      final repo = ref.watch(notificationRepositoryProvider);
      final String? userId = ref.watch(authNotifierProvider).value?.id;
      if (repo == null || userId == null) return const [];
      return repo.getNotifications();
    });

/// Keeps a Supabase Realtime subscription alive while an admin screen watches
/// it. Each INSERT invalidates [notificationsProvider] so lists refresh live.
final Provider<void> notificationRealtimeProvider = Provider<void>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final String? userId = ref.watch(authNotifierProvider).value?.id;
  if (client == null || userId == null) return;

  final RealtimeChannel channel = client
      .channel('notifications:$userId')
      .onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'notifications',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'user_id',
          value: userId,
        ),
        callback: (payload) {
          ref.invalidate(notificationsProvider);
        },
      )
      .subscribe();

  ref.onDispose(() {
    client.removeChannel(channel);
  });
});

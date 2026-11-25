import '../models/notification_model.dart';

/// Contract for in-app notification data access.
abstract class NotificationRepository {
  Future<List<NotificationModel>> getNotifications({int limit = 50});
  Future<void> markRead(String notificationId);
  Future<void> markAllRead();
}

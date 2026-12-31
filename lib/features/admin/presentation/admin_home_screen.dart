import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/widgets/app_button.dart';
import '../../auth/presentation/providers/auth_providers.dart';
import '../../notifications/data/models/notification_model.dart';
import '../../notifications/presentation/notification_list_screen.dart';
import '../../notifications/presentation/providers/notification_providers.dart';
import 'category_management_screen.dart';
import 'product_management_screen.dart';
import 'order_management_screen.dart';
import 'store_settings_screen.dart';
import 'worker_verification_queue_screen.dart';

class AdminHomeScreen extends ConsumerWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Live subscription: refreshes notifications as new orders arrive.
    ref.watch(notificationRealtimeProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin'),
        actions: [
          const _NotificationBell(),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await ref.read(authNotifierProvider.notifier).signOut();
              if (context.mounted) context.go(AppRoutes.login);
            },
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const CategoryManagementScreen(),
                ),
              ),
              label: 'Manage Categories',
            ),
            const SizedBox(height: 12),
            AppButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const ProductManagementScreen(),
                ),
              ),
              label: 'Manage Products',
            ),
            const SizedBox(height: 12),
            AppButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const OrderManagementScreen(),
                ),
              ),
              label: 'Manage Orders',
            ),
            const SizedBox(height: 12),
            AppButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const WorkerVerificationQueueScreen(),
                ),
              ),
              label: 'Worker Verification',
            ),
            const SizedBox(height: 12),
            AppButton(
              variant: AppButtonVariant.outlined,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const StoreSettingsScreen()),
              ),
              label: 'Store Settings',
            ),
          ],
        ),
      ),
    );
  }
}

/// Bell action with an unread-count badge.
class _NotificationBell extends ConsumerWidget {
  const _NotificationBell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<NotificationModel>> notifications = ref.watch(
      notificationsProvider,
    );
    final int unread = notifications.value?.where((n) => !n.isRead).length ?? 0;

    return IconButton(
      tooltip: 'Notifications',
      icon: unread > 0
          ? Badge.count(
              count: unread,
              child: const Icon(Icons.notifications_active_outlined),
            )
          : const Icon(Icons.notifications_none),
      onPressed: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const NotificationListScreen())),
    );
  }
}

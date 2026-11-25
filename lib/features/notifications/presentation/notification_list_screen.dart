import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/loading_view.dart';
import '../../orders/presentation/order_detail_screen.dart';
import '../../orders/presentation/providers/order_providers.dart';
import '../data/models/notification_model.dart';
import 'providers/notification_providers.dart';

class NotificationListScreen extends ConsumerWidget {
  const NotificationListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(notificationRealtimeProvider);
    final AsyncValue<List<NotificationModel>> notifications = ref.watch(
      notificationsProvider,
    );
    final int unread = notifications.value?.where((n) => !n.isRead).length ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (unread > 0)
            IconButton(
              tooltip: 'Mark all read',
              icon: const Icon(Icons.done_all),
              onPressed: () async {
                try {
                  await ref.read(notificationRepositoryProvider)?.markAllRead();
                  ref.invalidate(notificationsProvider);
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Could not update: $e')),
                    );
                  }
                }
              },
            ),
        ],
      ),
      body: notifications.when(
        loading: () => const LoadingView(),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Could not load notifications: $e',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => ref.invalidate(notificationsProvider),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
        data: (list) {
          if (list.isEmpty) {
            return const EmptyState(
              icon: Icons.notifications_none,
              title: 'No notifications yet',
              message: 'New orders will appear here.',
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(notificationsProvider);
              await ref.read(notificationsProvider.future);
            },
            child: ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) => _NotificationTile(
                notification: list[i],
                onOpen: () => _openOrder(context, ref, list[i]),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openOrder(
    BuildContext context,
    WidgetRef ref,
    NotificationModel notification,
  ) async {
    try {
      if (!notification.isRead) {
        await ref
            .read(notificationRepositoryProvider)
            ?.markRead(notification.id);
        ref.invalidate(notificationsProvider);
      }
      if (notification.orderId.isEmpty) return;
      final order = await ref
          .read(orderRepositoryProvider)
          ?.getOrder(notification.orderId);
      if (!context.mounted) return;
      if (order == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('That order could not be found.')),
        );
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => OrderDetailScreen(order: order)),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not open order: $e')));
    }
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.notification, required this.onOpen});

  final NotificationModel notification;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool unread = !notification.isRead;
    final String fulfillment = notification.fulfillment == 'pickup'
        ? 'Pickup'
        : 'Delivery';
    final String payment = notification.paymentMethod == 'upi' ? 'UPI' : 'COD';
    final String items = notification.items
        .map(
          (item) =>
              '${item.productName} × ${_formatQty(item.quantity)} ${item.unit}',
        )
        .join(', ');

    return Card(
      color: unread
          ? colors.primaryContainer.withValues(alpha: 0.35)
          : colors.surfaceContainerLow,
      child: ListTile(
        contentPadding: const EdgeInsets.all(12),
        onTap: onOpen,
        leading: Icon(
          unread ? Icons.notifications_active : Icons.notifications_none,
          color: unread ? colors.primary : colors.onSurfaceVariant,
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                notification.title,
                style: TextStyle(
                  fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            if (unread)
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (notification.customerName.isNotEmpty)
                Text(
                  '${notification.customerName}'
                  '${notification.customerEmail.isEmpty ? '' : ' · ${notification.customerEmail}'}',
                ),
              if (items.isNotEmpty)
                Text(items, maxLines: 2, overflow: TextOverflow.ellipsis),
              Text(
                '$fulfillment · $payment · ${_formatDate(notification.createdAt)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              Money.formatPaise(notification.totalPaise),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }

  static String _formatQty(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  static String _formatDate(DateTime value) {
    final DateTime local = value.toLocal();
    final String hour = local.hour.toString().padLeft(2, '0');
    final String minute = local.minute.toString().padLeft(2, '0');
    return '${local.day}/${local.month}/${local.year} $hour:$minute';
  }
}

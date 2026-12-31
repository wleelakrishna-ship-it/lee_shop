import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/widgets/app_button.dart';
import '../../auth/presentation/providers/auth_providers.dart';
import '../../notifications/data/models/notification_model.dart';
import '../../notifications/presentation/notification_list_screen.dart';
import '../../notifications/presentation/providers/notification_providers.dart';
import '../../worker_hiring/data/models/work_admin_models.dart';
import '../../worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'category_management_screen.dart';
import 'product_management_screen.dart';
import 'order_management_screen.dart';
import 'store_settings_screen.dart';
import 'worker_verification_queue_screen.dart';
import 'work_hire_category_management_screen.dart';

class AdminHomeScreen extends ConsumerWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Live subscription: refreshes notifications as new orders arrive.
    ref.watch(notificationRealtimeProvider);
    final AsyncValue<AdminContext> adminContext = ref.watch(
      adminContextProvider,
    );
    final AdminContext permissions =
        adminContext.asData?.value ?? AdminContext.signedOut;
    final bool showAdminContextError =
        !adminContext.hasValue &&
        adminContext.hasError &&
        !adminContext.isLoading;
    final bool showAdminContextLoading =
        !adminContext.hasValue && !showAdminContextError;
    final bool showBookings = permissions.can(AdminPermissions.bookingSupport);
    final bool showPayments = permissions.can(
      AdminPermissions.paymentReconcile,
    );
    final bool showRefunds =
        permissions.can(AdminPermissions.refundRequest) ||
        permissions.can(AdminPermissions.refundApprove) ||
        showPayments;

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
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (showAdminContextError) ...[
            Card(
              key: const Key('admin_context_error'),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Could not verify admin access',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      mapError(
                        adminContext.error!,
                        stackTrace: adminContext.stackTrace,
                      ).userMessage,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    AppButton(
                      key: const Key('admin_context_retry'),
                      label: 'Retry',
                      icon: Icons.refresh,
                      variant: AppButtonVariant.outlined,
                      expand: false,
                      onPressed: () => ref.invalidate(adminContextProvider),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ] else if (showAdminContextLoading) ...[
            Padding(
              key: const Key('admin_context_loading'),
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Checking admin access...',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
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
              MaterialPageRoute(builder: (_) => const OrderManagementScreen()),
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
            key: const Key('admin_work_hire_categories_button'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const WorkHireCategoryManagementScreen(),
              ),
            ),
            label: 'Work Hire Categories',
          ),
          const SizedBox(height: 12),
          AppButton(
            variant: AppButtonVariant.outlined,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const StoreSettingsScreen()),
            ),
            label: 'Store Settings',
          ),
          if (permissions.hasAnyAdminPermission) ...[
            const SizedBox(height: 24),
            Text(
              'Work Hire support',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (showBookings) ...[
              AppButton(
                key: const Key('admin_work_hire_bookings_button'),
                variant: AppButtonVariant.outlined,
                onPressed: () => context.push(AppRoutes.workHireAdminBookings),
                label: 'Work Hire Bookings',
              ),
              const SizedBox(height: 12),
              AppButton(
                key: const Key('admin_work_hire_disputes_button'),
                variant: AppButtonVariant.outlined,
                onPressed: () => context.push(AppRoutes.workHireAdminDisputes),
                label: 'Work Hire Disputes',
              ),
              const SizedBox(height: 12),
            ],
            if (showPayments) ...[
              AppButton(
                key: const Key('admin_work_hire_payments_button'),
                variant: AppButtonVariant.outlined,
                onPressed: () => context.push(AppRoutes.workHireAdminPayments),
                label: 'Payments & Reconciliation',
              ),
              const SizedBox(height: 12),
              AppButton(
                key: const Key('admin_work_hire_payout_readiness_button'),
                variant: AppButtonVariant.outlined,
                onPressed: () =>
                    context.push(AppRoutes.workHireAdminPayoutReadiness),
                label: 'Payout Readiness',
              ),
              const SizedBox(height: 12),
            ],
            if (showRefunds) ...[
              AppButton(
                key: const Key('admin_work_hire_refunds_button'),
                variant: AppButtonVariant.outlined,
                onPressed: () => context.push(AppRoutes.workHireAdminRefunds),
                label: 'Refunds',
              ),
              const SizedBox(height: 12),
            ],
            if (permissions.can(AdminPermissions.auditRead)) ...[
              AppButton(
                key: const Key('admin_work_hire_audit_log_button'),
                variant: AppButtonVariant.outlined,
                onPressed: () => context.push(AppRoutes.workHireAdminAuditLog),
                label: 'Audit Log',
              ),
              const SizedBox(height: 12),
            ],
          ],
        ],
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

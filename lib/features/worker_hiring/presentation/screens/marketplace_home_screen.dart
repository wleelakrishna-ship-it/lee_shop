import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../admin/presentation/worker_verification_queue_screen.dart';
import '../../data/models/work_admin_models.dart';
import '../providers/worker_hiring_providers.dart';

/// Landing screen for Work Hire: one account can hire workers or offer work.
///
/// Payment tracking is available to every signed-in account. Admin & security
/// links are shown only when the server-resolved [adminContextProvider]
/// grants the matching least-privilege permission, and server-side checks
/// still enforce every action.
class WorkHireHomeScreen extends ConsumerWidget {
  const WorkHireHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final AsyncValue<AdminContext> adminContext = ref.watch(
      adminContextProvider,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Work Hire')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        children: <Widget>[
          Text(
            'Hire local workers or offer your skills.',
            style: text.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Find workers, book them for a job, or register yourself as a '
            'worker.',
            style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'For customers',
            style: text.labelLarge?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          _WorkHireEntryCard(
            key: const Key('work_hire_find_workers_card'),
            icon: Icons.search,
            title: 'Find Workers',
            subtitle:
                'Search available workers by skill, location and daily salary.',
            onTap: () => context.push(AppRoutes.workHireFindWorkers),
          ),
          const SizedBox(height: AppSpacing.md),
          _WorkHireEntryCard(
            key: const Key('work_hire_my_bookings_card'),
            icon: Icons.event_note_outlined,
            title: 'My Bookings',
            subtitle: 'Track the jobs you requested as a customer.',
            onTap: () => context.push(AppRoutes.workHireMyBookings),
          ),
          const SizedBox(height: AppSpacing.md),
          _WorkHireEntryCard(
            key: const Key('work_hire_payments_card'),
            icon: Icons.receipt_long_outlined,
            title: 'Payments & Receipts',
            subtitle:
                'Track advances, balances, Razorpay test payments and '
                'refunds.',
            onTap: () => context.push(AppRoutes.workHirePayments),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'For workers',
            style: text.labelLarge?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          _WorkHireEntryCard(
            key: const Key('work_hire_register_card'),
            icon: Icons.badge_outlined,
            title: 'Register as Worker',
            subtitle: 'Create or update your worker profile and availability.',
            onTap: () => context.push(AppRoutes.workHireRegister),
          ),
          const SizedBox(height: AppSpacing.md),
          _WorkHireEntryCard(
            key: const Key('work_hire_services_card'),
            icon: Icons.miscellaneous_services_outlined,
            title: 'My Services',
            subtitle: 'Add fixed-price services customers can choose.',
            onTap: () => context.push(AppRoutes.workHireServices),
          ),
          const SizedBox(height: AppSpacing.md),
          _WorkHireEntryCard(
            key: const Key('work_hire_availability_card'),
            icon: Icons.event_available_outlined,
            title: 'My Availability',
            subtitle: 'Manage future time slots customers can request.',
            onTap: () => context.push(AppRoutes.workHireAvailability),
          ),
          const SizedBox(height: AppSpacing.md),
          _WorkHireEntryCard(
            key: const Key('work_hire_my_requests_card'),
            icon: Icons.assignment_ind_outlined,
            title: 'My Work Requests',
            subtitle: 'Review customer requests for your services.',
            onTap: () => context.push(AppRoutes.workHireMyWorkRequests),
          ),
          _AdminSupportSection(adminContext: adminContext),
        ],
      ),
    );
  }
}

/// Permission-gated Admin & security section.
///
/// Non-admins and admins without any Work Hire permission see nothing.
class _AdminSupportSection extends ConsumerWidget {
  const _AdminSupportSection({required this.adminContext});

  final AsyncValue<AdminContext> adminContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;

    if (!adminContext.hasValue) {
      if (adminContext.hasError && !adminContext.isLoading) {
        final Object error = adminContext.error!;
        return Padding(
          key: const Key('work_hire_admin_context_error'),
          padding: const EdgeInsets.only(top: AppSpacing.lg),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Admin & security', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Could not verify admin access.',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    mapError(
                      error,
                      stackTrace: adminContext.stackTrace,
                    ).userMessage,
                    style: text.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AppButton(
                    key: const Key('work_hire_admin_context_retry'),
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
        );
      }
      return Padding(
        key: const Key('work_hire_admin_context_loading'),
        padding: const EdgeInsets.only(top: AppSpacing.lg),
        child: Row(
          children: <Widget>[
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              'Checking admin access...',
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    final AdminContext admin = adminContext.requireValue;
    if (!admin.hasAnyAdminPermission) return const SizedBox.shrink();

    final bool showVerification = admin.can(
      AdminPermissions.verificationReview,
    );
    final bool showCategories = admin.can(AdminPermissions.categoryManage);
    final bool showBookings = admin.can(AdminPermissions.bookingSupport);
    final bool showPayments = admin.can(AdminPermissions.paymentReconcile);
    final bool showRefunds =
        admin.can(AdminPermissions.refundRequest) ||
        admin.can(AdminPermissions.refundApprove) ||
        showPayments;
    final bool showAudit = admin.can(AdminPermissions.auditRead);

    return Column(
      key: const Key('work_hire_admin_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: AppSpacing.lg),
        Text('Admin & security', style: text.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Access is limited to the support permissions granted to your '
          'account and enforced server-side. Sensitive details are protected '
          'and admin actions are recorded in the audit log.',
          style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (showVerification) ...<Widget>[
          _WorkHireEntryCard(
            key: const Key('work_hire_admin_verification_card'),
            icon: Icons.verified_user_outlined,
            title: 'Worker Verification',
            subtitle: 'Review pending worker profiles.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const WorkerVerificationQueueScreen(),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (showCategories) ...<Widget>[
          _WorkHireEntryCard(
            key: const Key('work_hire_admin_categories_card'),
            icon: Icons.category_outlined,
            title: 'Work Hire Categories',
            subtitle: 'Manage Work Hire service categories.',
            onTap: () => context.push(AppRoutes.workHireCategories),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (showBookings) ...<Widget>[
          _WorkHireEntryCard(
            key: const Key('work_hire_admin_bookings_card'),
            icon: Icons.support_agent_outlined,
            title: 'Work Hire Bookings',
            subtitle: 'Search bookings and view support details.',
            onTap: () => context.push(AppRoutes.workHireAdminBookings),
          ),
          const SizedBox(height: AppSpacing.md),
          _WorkHireEntryCard(
            key: const Key('work_hire_admin_disputes_card'),
            icon: Icons.gavel_outlined,
            title: 'Work Hire Disputes',
            subtitle: 'Assign and resolve open dispute cases.',
            onTap: () => context.push(AppRoutes.workHireAdminDisputes),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (showPayments) ...<Widget>[
          _WorkHireEntryCard(
            key: const Key('work_hire_admin_payments_card'),
            icon: Icons.account_balance_wallet_outlined,
            title: 'Payments & Reconciliation',
            subtitle: 'Review payment attempts and reconcile open cases.',
            onTap: () => context.push(AppRoutes.workHireAdminPayments),
          ),
          const SizedBox(height: AppSpacing.md),
          _WorkHireEntryCard(
            key: const Key('work_hire_admin_payouts_card'),
            icon: Icons.pie_chart_outline,
            title: 'Payout Readiness',
            subtitle: 'Planning-only payout estimates; payouts are disabled.',
            onTap: () => context.push(AppRoutes.workHireAdminPayoutReadiness),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (showRefunds) ...<Widget>[
          _WorkHireEntryCard(
            key: const Key('work_hire_admin_refunds_card'),
            icon: Icons.currency_exchange_outlined,
            title: 'Refunds',
            subtitle: 'Request, approve and monitor provider refunds.',
            onTap: () => context.push(AppRoutes.workHireAdminRefunds),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (showAudit) ...<Widget>[
          _WorkHireEntryCard(
            key: const Key('work_hire_admin_audit_card'),
            icon: Icons.history_edu_outlined,
            title: 'Audit Log',
            subtitle: 'Read the redacted, append-only admin action log.',
            onTap: () => context.push(AppRoutes.workHireAdminAuditLog),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
      ],
    );
  }
}

class _WorkHireEntryCard extends StatelessWidget {
  const _WorkHireEntryCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: <Widget>[
              CircleAvatar(
                radius: 24,
                backgroundColor: colors.primaryContainer,
                foregroundColor: colors.onPrimaryContainer,
                child: Icon(icon),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: text.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      subtitle,
                      style: text.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

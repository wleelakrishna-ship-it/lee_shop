import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../worker_hiring/data/models/work_admin_models.dart';
import '../../worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'work_hire_admin_common.dart';

/// Read-only payout readiness projection (`payment.reconcile`).
///
/// Shows a test estimate only: payouts remain disabled, no bank or identity
/// documents are collected, and the app cannot initiate transfers.
class WorkHireAdminPayoutReadinessScreen extends ConsumerWidget {
  const WorkHireAdminPayoutReadinessScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<AdminPayoutReadiness> state = ref.watch(
      adminPayoutReadinessProvider,
    );
    return Scaffold(
      key: const Key('admin_payout_readiness_screen'),
      appBar: AppBar(
        title: const Text('Payout readiness'),
        actions: <Widget>[
          IconButton(
            key: const Key('admin_payout_readiness_refresh'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(adminPayoutReadinessProvider),
          ),
        ],
      ),
      body: state.when(
        loading: () =>
            const LoadingView(message: 'Loading payout readiness...'),
        error: (Object error, StackTrace stackTrace) => ErrorView(
          key: const Key('admin_payout_readiness_error'),
          title: 'Could not load payout readiness',
          message: mapError(error, stackTrace: stackTrace).userMessage,
          onRetry: () => ref.invalidate(adminPayoutReadinessProvider),
        ),
        data: (AdminPayoutReadiness readiness) {
          final AdminPayoutSettings settings = readiness.settings;
          final AdminPayoutPrivacyNotice notice = readiness.privacyNotice;
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: <Widget>[
              Card(
                key: const Key('admin_payout_settings'),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        'Planning only — payouts disabled',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      AdminInfoRow(label: 'Provider', value: settings.provider),
                      AdminInfoRow(
                        label: 'Payment mode',
                        value: settings.paymentMode,
                      ),
                      AdminInfoRow(
                        label: 'Live payments',
                        value: settings.livePaymentsEnabled
                            ? 'Enabled'
                            : 'Disabled',
                      ),
                      AdminInfoRow(
                        label: 'Payouts',
                        value: settings.payoutsEnabled ? 'Enabled' : 'Disabled',
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Amounts below are estimates for planning only. The app '
                        'cannot execute a payout or transfer.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Card(
                key: const Key('admin_payout_privacy_notice'),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        'Worker privacy notice',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      AdminInfoRow(
                        label: 'Identity documents',
                        value: notice.identityDocumentsCollected
                            ? 'Collected'
                            : 'Not collected',
                      ),
                      AdminInfoRow(
                        label: 'Bank documents',
                        value: notice.bankDocumentsCollected
                            ? 'Collected'
                            : 'Not collected',
                      ),
                      AdminInfoRow(
                        label: 'Onboarding',
                        value: notice.onboardingStatus,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (readiness.items.isEmpty)
                const EmptyState(
                  key: Key('admin_payout_empty'),
                  icon: Icons.account_balance_wallet_outlined,
                  title: 'No completed bookings',
                  message:
                      'Completed Work Hire bookings will appear here as a '
                      'payout readiness estimate.',
                )
              else ...<Widget>[
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text(
                    'Completed bookings (${readiness.items.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                for (final AdminPayoutReadinessItem item in readiness.items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: _readinessCard(context, item),
                  ),
                if (readiness.hasMore)
                  Text(
                    'More completed bookings are available than shown.',
                    key: const Key('admin_payout_has_more'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _readinessCard(BuildContext context, AdminPayoutReadinessItem item) {
    final TextTheme text = Theme.of(context).textTheme;
    return Card(
      key: Key('admin_payout_row_${item.bookingId}'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    item.workerName.isEmpty ? 'Worker' : item.workerName,
                    style: text.titleSmall,
                  ),
                ),
                AdminStatusChip(label: item.transferStatus),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text('Booking ${item.bookingId} • ${item.bookingStatus}'),
            if (item.customerName.isNotEmpty)
              Text('Customer: ${item.customerName}', style: text.bodySmall),
            if (item.completedAt != null)
              Text(
                'Completed ${formatAdminDateTime(item.completedAt!)}',
                style: text.bodySmall,
              ),
            const SizedBox(height: AppSpacing.xs),
            AdminInfoRow(
              label: 'Captured',
              value: formatAdminPaise(item.capturedPaise),
            ),
            AdminInfoRow(
              label: 'Refunded',
              value: formatAdminPaise(item.refundedPaise),
            ),
            AdminInfoRow(
              label: 'Commission',
              value: formatAdminPaise(item.commissionPaise),
            ),
            AdminInfoRow(
              label: 'Estimated worker share',
              value: formatAdminPaise(item.estimatedWorkerSharePaise),
              valueKey: Key('admin_payout_estimate_${item.bookingId}'),
            ),
            AdminInfoRow(label: 'Onboarding', value: item.onboardingStatus),
            Text(item.note, style: text.bodySmall),
          ],
        ),
      ),
    );
  }
}

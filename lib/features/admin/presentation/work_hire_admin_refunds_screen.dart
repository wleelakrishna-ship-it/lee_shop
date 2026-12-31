import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../worker_hiring/data/models/work_admin_models.dart';
import '../../worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'work_hire_admin_common.dart';

/// Permission-gated refund obligations queue with two-person approval for
/// provider refunds (`refund.request` / `refund.approve` / `payment.reconcile`).
class WorkHireAdminRefundsScreen extends ConsumerStatefulWidget {
  const WorkHireAdminRefundsScreen({super.key});

  @override
  ConsumerState<WorkHireAdminRefundsScreen> createState() =>
      _WorkHireAdminRefundsScreenState();
}

class _WorkHireAdminRefundsScreenState
    extends ConsumerState<WorkHireAdminRefundsScreen> {
  String _status = '';
  bool _busy = false;

  Future<void> _approve(AdminRefundItem item) async {
    if (_busy) return;
    final String? note = await showDialog<String>(
      context: context,
      builder: (_) => _ApproveRefundDialog(refundId: item.id),
    );
    if (note == null || !mounted) return;
    setState(() => _busy = true);
    final AdminRefundApprovalResult? result = await ref
        .read(workHireAdminActionControllerProvider.notifier)
        .approveRefund(
          refundId: item.id,
          note: note.trim().isEmpty ? null : note.trim(),
        );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null) {
      final Object? error = ref
          .read(workHireAdminActionControllerProvider)
          .error;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error == null
                ? 'Could not approve the refund.'
                : mapError(error).userMessage,
          ),
        ),
      );
      return;
    }
    ref.invalidate(adminRefundsProvider(_status));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Refund approved. It can now be processed by an authorized admin.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<AdminRefundListResult> state = ref.watch(
      adminRefundsProvider(_status),
    );
    return Scaffold(
      key: const Key('admin_refunds_screen'),
      appBar: AppBar(
        title: const Text('Refunds'),
        actions: <Widget>[
          IconButton(
            key: const Key('admin_refunds_refresh'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(adminRefundsProvider(_status)),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              0,
            ),
            child: Row(
              key: const Key('admin_refunds_policy_notice'),
              children: <Widget>[
                const Icon(Icons.verified_user_outlined, size: 18),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Provider refunds need approval from a different '
                    'administrator before processing.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          AdminFilterChips(
            keyPrefix: 'admin_refunds_status',
            selected: _status,
            onSelected: (String value) => setState(() => _status = value),
            options: const <({String value, String label})>[
              (value: '', label: 'All'),
              (value: 'REQUESTED', label: 'Requested'),
              (value: 'PROCESSING', label: 'Processing'),
              (value: 'PROCESSED', label: 'Processed'),
              (value: 'FAILED', label: 'Failed'),
              (value: 'RECONCILIATION_REQUIRED', label: 'Reconciliation'),
              (value: 'NEEDS_ASSISTANCE', label: 'Needs assistance'),
            ],
          ),
          Expanded(
            child: state.when(
              loading: () => const LoadingView(message: 'Loading refunds...'),
              error: (Object error, StackTrace stackTrace) => ErrorView(
                key: const Key('admin_refunds_error'),
                title: 'Could not load refunds',
                message: mapError(error, stackTrace: stackTrace).userMessage,
                onRetry: () => ref.invalidate(adminRefundsProvider(_status)),
              ),
              data: (AdminRefundListResult result) {
                if (result.items.isEmpty) {
                  return const EmptyState(
                    key: Key('admin_refunds_empty'),
                    icon: Icons.currency_exchange_outlined,
                    title: 'No refunds found',
                    message: 'Try another status filter.',
                  );
                }
                return ListView.separated(
                  key: const Key('admin_refunds_list'),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  itemCount: result.items.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (_, int index) =>
                      _refundCard(result.items[index]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _refundCard(AdminRefundItem item) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Card(
      key: Key('admin_refund_row_${item.id}'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${formatAdminPaise(item.amountPaise)} • ${item.provider}',
                    style: text.titleSmall,
                  ),
                ),
                AdminStatusChip(label: item.statusLabel),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text('Booking ${item.bookingId}', style: text.bodyMedium),
            if (item.customerName.isNotEmpty || item.workerName.isNotEmpty)
              Text(
                'Customer: ${item.customerName} • Worker: ${item.workerName}',
                style: text.bodySmall,
              ),
            Text('Reason: ${item.reason}', style: text.bodySmall),
            if (item.requestedBy != null)
              Text('Requested by ${item.requestedBy}', style: text.bodySmall),
            if (item.approvedBy != null)
              Text(
                'Approved by ${item.approvedBy}'
                '${item.approvedAt == null ? '' : ' at ${formatAdminDateTime(item.approvedAt!)}'}',
                style: text.bodySmall,
              ),
            if (item.approvalNote != null && item.approvalNote!.isNotEmpty)
              Text(
                'Approval note: ${item.approvalNote}',
                style: text.bodySmall,
              ),
            if (item.providerRefundId != null)
              Text(
                'Provider refund ${item.providerRefundId} '
                '(${item.providerStatus ?? 'unknown'})',
                style: text.bodySmall,
              ),
            if (item.failureReason != null && item.failureReason!.isNotEmpty)
              Text(
                'Failure: ${item.failureReason}',
                style: text.bodySmall?.copyWith(color: colors.error),
              ),
            Text(
              'Created ${formatAdminDateTime(item.createdAt)} • '
              'attempts ${item.attemptCount}',
              style: text.bodySmall,
            ),
            if (item.needsApproval) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              if (item.canApprove)
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    key: Key('admin_refund_approve_${item.id}'),
                    onPressed: _busy ? null : () => _approve(item),
                    child: const Text('Approve refund'),
                  ),
                )
              else
                Text(
                  'Awaiting approval from a different administrator with '
                  'refund approval permission.',
                  key: Key('admin_refund_waiting_${item.id}'),
                  style: text.bodySmall,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ApproveRefundDialog extends StatefulWidget {
  const _ApproveRefundDialog({required this.refundId});

  final String refundId;

  @override
  State<_ApproveRefundDialog> createState() => _ApproveRefundDialogState();
}

class _ApproveRefundDialogState extends State<_ApproveRefundDialog> {
  final TextEditingController _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Approve refund'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Refund ${widget.refundId}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              key: const Key('admin_refund_approve_note'),
              controller: _note,
              label: 'Approval note (optional)',
              maxLines: 2,
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('admin_refund_approve_submit'),
          onPressed: () => Navigator.of(context).pop(_note.text),
          child: const Text('Approve'),
        ),
      ],
    );
  }
}

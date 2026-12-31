import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../worker_hiring/data/models/work_admin_models.dart';
import '../../worker_hiring/data/models/work_booking_model.dart';
import '../../worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'work_hire_admin_common.dart';

/// Permission-gated (`booking.support`) dispute support queue.
class WorkHireAdminDisputesScreen extends ConsumerStatefulWidget {
  const WorkHireAdminDisputesScreen({super.key});

  @override
  ConsumerState<WorkHireAdminDisputesScreen> createState() =>
      _WorkHireAdminDisputesScreenState();
}

class _WorkHireAdminDisputesScreenState
    extends ConsumerState<WorkHireAdminDisputesScreen> {
  String _status = '';
  bool _busy = false;

  Future<void> _assign(AdminDisputeItem item) async {
    if (_busy) return;
    final String? assigneeId = await showDialog<String>(
      context: context,
      builder: (_) => _AssignDisputeDialog(disputeId: item.id),
    );
    if (assigneeId == null || !mounted) return;
    setState(() => _busy = true);
    final AdminDisputeItem? result = await ref
        .read(workHireAdminActionControllerProvider.notifier)
        .assignDispute(
          disputeId: item.id,
          assigneeId: assigneeId.trim().isEmpty ? null : assigneeId.trim(),
        );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null) {
      _showActionError('Could not update the dispute assignment.');
      return;
    }
    ref.invalidate(adminDisputesProvider(_status));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.assignedTo == null
              ? 'Dispute assignment cleared.'
              : 'Dispute assigned.',
        ),
      ),
    );
  }

  Future<void> _resolve(AdminDisputeItem item) async {
    if (_busy) return;
    final DisputeResolutionInput? input = await showResolveDisputeDialog(
      context,
      disputeId: item.id,
    );
    if (input == null || !mounted) return;
    setState(() => _busy = true);
    final WorkBookingModel? result = await ref
        .read(workHireAdminActionControllerProvider.notifier)
        .resolveDispute(
          disputeId: item.id,
          outcome: input.outcome,
          resolution: input.resolution,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null) {
      _showActionError('Could not resolve the dispute.');
      return;
    }
    ref.invalidate(adminDisputesProvider(_status));
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Dispute resolved.')));
  }

  void _showActionError(String fallback) {
    final Object? error = ref.read(workHireAdminActionControllerProvider).error;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error == null ? fallback : mapError(error).userMessage),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<AdminDisputeListResult> state = ref.watch(
      adminDisputesProvider(_status),
    );
    return Scaffold(
      key: const Key('admin_disputes_screen'),
      appBar: AppBar(
        title: const Text('Disputes'),
        actions: <Widget>[
          IconButton(
            key: const Key('admin_disputes_refresh'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(adminDisputesProvider(_status)),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_busy) const LinearProgressIndicator(),
          AdminFilterChips(
            keyPrefix: 'admin_disputes_status',
            selected: _status,
            onSelected: (String value) => setState(() => _status = value),
            options: const <({String value, String label})>[
              (value: '', label: 'All'),
              (value: 'OPEN', label: 'Open'),
              (value: 'UNDER_REVIEW', label: 'Under review'),
              (value: 'RESOLVED', label: 'Resolved'),
            ],
          ),
          Expanded(
            child: state.when(
              loading: () => const LoadingView(message: 'Loading disputes...'),
              error: (Object error, StackTrace stackTrace) => ErrorView(
                key: const Key('admin_disputes_error'),
                title: 'Could not load disputes',
                message: mapError(error, stackTrace: stackTrace).userMessage,
                onRetry: () => ref.invalidate(adminDisputesProvider(_status)),
              ),
              data: (AdminDisputeListResult result) {
                if (result.items.isEmpty) {
                  return const EmptyState(
                    key: Key('admin_disputes_empty'),
                    icon: Icons.gavel_outlined,
                    title: 'No disputes found',
                    message: 'Try another status filter.',
                  );
                }
                return ListView.separated(
                  key: const Key('admin_disputes_list'),
                  padding: const EdgeInsets.all(AppSpacing.md),
                  itemCount: result.items.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (_, int index) =>
                      _disputeCard(result.items[index]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _disputeCard(AdminDisputeItem item) {
    final TextTheme text = Theme.of(context).textTheme;
    return Card(
      key: Key('admin_dispute_row_${item.id}'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${item.category} • ${item.statusLabel}',
                    style: text.titleSmall,
                  ),
                ),
                if (item.isResolved)
                  const AdminStatusChip(label: 'Resolved', color: Colors.green)
                else
                  const AdminStatusChip(label: 'Needs review'),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Booking ${item.bookingId}'
              '${item.totalPaise > 0 ? ' • ${formatAdminPaise(item.totalPaise)} ${item.currency}' : ''}',
              style: text.bodyMedium,
            ),
            if (item.customerName.isNotEmpty || item.workerName.isNotEmpty)
              Text(
                'Customer: ${item.customerName} • Worker: ${item.workerName}',
                style: text.bodySmall,
              ),
            if (item.details.isNotEmpty)
              Text('Details: ${item.details}', style: text.bodySmall),
            if (item.previousStatus.isNotEmpty)
              Text(
                'Previous booking status: ${item.previousStatus}',
                style: text.bodySmall,
              ),
            Text(
              item.assignedTo == null
                  ? 'Unassigned'
                  : 'Assigned to ${item.assignedName ?? item.assignedTo}',
              style: text.bodySmall,
            ),
            if (item.resolution != null && item.resolution!.isNotEmpty)
              Text('Resolution: ${item.resolution}', style: text.bodySmall),
            Text(
              'Opened ${formatAdminDateTime(item.createdAt)}',
              style: text.bodySmall,
            ),
            if (!item.isResolved) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                alignment: WrapAlignment.end,
                children: <Widget>[
                  OutlinedButton(
                    key: Key('admin_dispute_assign_${item.id}'),
                    onPressed: _busy ? null : () => _assign(item),
                    child: Text(
                      item.assignedTo == null ? 'Assign' : 'Reassign',
                    ),
                  ),
                  FilledButton(
                    key: Key('admin_dispute_resolve_${item.id}'),
                    onPressed: _busy ? null : () => _resolve(item),
                    child: const Text('Resolve'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AssignDisputeDialog extends StatefulWidget {
  const _AssignDisputeDialog({required this.disputeId});

  final String disputeId;

  @override
  State<_AssignDisputeDialog> createState() => _AssignDisputeDialogState();
}

class _AssignDisputeDialogState extends State<_AssignDisputeDialog> {
  final TextEditingController _assignee = TextEditingController();

  @override
  void dispose() {
    _assignee.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Assign dispute'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Dispute ${widget.disputeId}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              key: const Key('admin_dispute_assignee'),
              controller: _assignee,
              label: 'Administrator user ID',
              hint: 'Leave blank to clear assignment',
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
          key: const Key('admin_dispute_assign_submit'),
          onPressed: () => Navigator.of(context).pop(_assignee.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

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

/// Permission-gated (`payment.reconcile`) payments and reconciliation cases.
class WorkHireAdminPaymentsScreen extends ConsumerStatefulWidget {
  const WorkHireAdminPaymentsScreen({super.key});

  @override
  ConsumerState<WorkHireAdminPaymentsScreen> createState() =>
      _WorkHireAdminPaymentsScreenState();
}

class _WorkHireAdminPaymentsScreenState
    extends ConsumerState<WorkHireAdminPaymentsScreen> {
  String _paymentStatus = '';
  String _caseStatus = 'OPEN';
  bool _busy = false;

  Future<void> _resolveCase(AdminReconciliationCase item) async {
    if (_busy) return;
    final String? note = await showDialog<String>(
      context: context,
      builder: (_) => _ResolveCaseDialog(caseId: item.id),
    );
    if (note == null || !mounted) return;
    setState(() => _busy = true);
    final AdminReconciliationCase? result = await ref
        .read(workHireAdminActionControllerProvider.notifier)
        .resolveReconciliationCase(caseId: item.id, note: note);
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
                ? 'Could not resolve the reconciliation case.'
                : mapError(error).userMessage,
          ),
        ),
      );
      return;
    }
    ref.invalidate(adminReconciliationCasesProvider('OPEN'));
    ref.invalidate(adminPaymentsProvider(_paymentStatus));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Reconciliation case resolved.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        key: const Key('admin_payments_screen'),
        appBar: AppBar(
          title: const Text('Payments & reconciliation'),
          actions: <Widget>[
            IconButton(
              key: const Key('admin_payments_refresh'),
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: () {
                ref.invalidate(adminPaymentsProvider);
                ref.invalidate(adminReconciliationCasesProvider);
              },
            ),
          ],
          bottom: const TabBar(
            tabs: <Widget>[
              Tab(key: Key('admin_payments_tab_payments'), text: 'Payments'),
              Tab(
                key: Key('admin_payments_tab_reconciliation'),
                text: 'Reconciliation',
              ),
            ],
          ),
        ),
        body: Column(
          children: <Widget>[
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: TabBarView(
                children: <Widget>[_paymentsTab(), _reconciliationTab()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _paymentsTab() {
    final AsyncValue<AdminPaymentListResult> state = ref.watch(
      adminPaymentsProvider(_paymentStatus),
    );
    return Column(
      children: <Widget>[
        AdminFilterChips(
          keyPrefix: 'admin_payments_status',
          selected: _paymentStatus,
          onSelected: (String value) => setState(() => _paymentStatus = value),
          options: const <({String value, String label})>[
            (value: '', label: 'All'),
            (value: 'PENDING', label: 'Pending'),
            (value: 'AUTHORIZED', label: 'Authorized'),
            (value: 'CAPTURED', label: 'Captured'),
            (value: 'FAILED', label: 'Failed'),
            (value: 'RECONCILIATION_REQUIRED', label: 'Reconciliation'),
            (value: 'LATE_UNRECONCILED', label: 'Late unreconciled'),
          ],
        ),
        Expanded(
          child: state.when(
            loading: () => const LoadingView(message: 'Loading payments...'),
            error: (Object error, StackTrace stackTrace) => ErrorView(
              key: const Key('admin_payments_error'),
              title: 'Could not load payments',
              message: mapError(error, stackTrace: stackTrace).userMessage,
              onRetry: () =>
                  ref.invalidate(adminPaymentsProvider(_paymentStatus)),
            ),
            data: (AdminPaymentListResult result) {
              return Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                    ),
                    child: Row(
                      key: const Key('admin_payments_mode'),
                      children: <Widget>[
                        const Icon(Icons.science_outlined, size: 18),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            'Payment mode: ${result.paymentMode} • live payments '
                            'disabled • payouts '
                            '${result.payoutsEnabled ? 'enabled' : 'disabled'}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: result.items.isEmpty
                        ? const EmptyState(
                            key: Key('admin_payments_empty'),
                            icon: Icons.payments_outlined,
                            title: 'No payments found',
                            message: 'Try another status filter.',
                          )
                        : ListView.separated(
                            key: const Key('admin_payments_list'),
                            padding: const EdgeInsets.all(AppSpacing.md),
                            itemCount: result.items.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: AppSpacing.sm),
                            itemBuilder: (_, int index) =>
                                _paymentCard(result.items[index]),
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _paymentCard(AdminPaymentItem item) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme text = Theme.of(context).textTheme;
    return Card(
      key: Key('admin_payment_row_${item.id}'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${item.purpose} • ${item.provider}',
                    style: text.titleSmall,
                  ),
                ),
                AdminStatusChip(
                  label: item.statusLabel,
                  color: item.status == 'CAPTURED' ? Colors.green : null,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Booking ${item.bookingId} • ${formatAdminPaise(item.amountPaise)} '
              '${item.currency}',
              style: text.bodyMedium,
            ),
            if (item.customerName.isNotEmpty || item.workerName.isNotEmpty)
              Text(
                'Customer: ${item.customerName} • Worker: ${item.workerName}',
                style: text.bodySmall,
              ),
            if (item.providerPaymentId != null)
              Text(
                'Provider payment ${item.providerPaymentId} '
                '(${item.providerStatus ?? 'unknown'})',
                style: text.bodySmall,
              ),
            if (item.failureReason != null && item.failureReason!.isNotEmpty)
              Text(
                'Failure: ${item.failureReason}',
                style: text.bodySmall?.copyWith(color: colors.error),
              ),
            if (item.reconciliationReason != null &&
                item.reconciliationReason!.isNotEmpty)
              Text(
                'Reconciliation: ${item.reconciliationReason}',
                style: text.bodySmall,
              ),
            if (item.hasOpenCase)
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.xs),
                child: AdminStatusChip(
                  label: 'Open reconciliation case',
                  color: Colors.orange,
                ),
              ),
            Text(
              'Created ${formatAdminDateTime(item.createdAt)}',
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _reconciliationTab() {
    final AsyncValue<AdminReconciliationCaseListResult> state = ref.watch(
      adminReconciliationCasesProvider(_caseStatus),
    );
    return Column(
      children: <Widget>[
        AdminFilterChips(
          keyPrefix: 'admin_reconciliation_status',
          selected: _caseStatus,
          onSelected: (String value) => setState(() => _caseStatus = value),
          options: const <({String value, String label})>[
            (value: 'OPEN', label: 'Open'),
            (value: 'RESOLVED', label: 'Resolved'),
            (value: 'ALL', label: 'All'),
          ],
        ),
        Expanded(
          child: state.when(
            loading: () =>
                const LoadingView(message: 'Loading reconciliation cases...'),
            error: (Object error, StackTrace stackTrace) => ErrorView(
              key: const Key('admin_reconciliation_error'),
              title: 'Could not load reconciliation cases',
              message: mapError(error, stackTrace: stackTrace).userMessage,
              onRetry: () =>
                  ref.invalidate(adminReconciliationCasesProvider(_caseStatus)),
            ),
            data: (AdminReconciliationCaseListResult result) {
              if (result.items.isEmpty) {
                return const EmptyState(
                  key: Key('admin_reconciliation_empty'),
                  icon: Icons.fact_check_outlined,
                  title: 'No reconciliation cases',
                  message: 'Nothing needs manual review for this filter.',
                );
              }
              return ListView.separated(
                key: const Key('admin_reconciliation_list'),
                padding: const EdgeInsets.all(AppSpacing.md),
                itemCount: result.items.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.sm),
                itemBuilder: (_, int index) =>
                    _reconciliationCard(result.items[index]),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _reconciliationCard(AdminReconciliationCase item) {
    final TextTheme text = Theme.of(context).textTheme;
    final bool open = item.isOpen;
    return Card(
      key: Key('admin_reconciliation_row_${item.id}'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${item.kind} • ${item.provider}',
                    style: text.titleSmall,
                  ),
                ),
                AdminStatusChip(
                  label: item.status,
                  color: open ? Colors.orange : Colors.green,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Booking ${item.bookingId} • '
              '${formatAdminPaise(item.amountPaise)}',
              style: text.bodyMedium,
            ),
            if (item.customerName.isNotEmpty || item.workerName.isNotEmpty)
              Text(
                'Customer: ${item.customerName} • Worker: ${item.workerName}',
                style: text.bodySmall,
              ),
            if (item.details != null && item.details!.isNotEmpty)
              Text(item.details!, style: text.bodySmall),
            if (item.resolutionNote != null && item.resolutionNote!.isNotEmpty)
              Text('Resolution: ${item.resolutionNote}', style: text.bodySmall),
            Text(
              'Created ${formatAdminDateTime(item.createdAt)}',
              style: text.bodySmall,
            ),
            if (open) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  key: Key('admin_reconcile_case_${item.id}'),
                  onPressed: _busy ? null : () => _resolveCase(item),
                  child: const Text('Mark resolved'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ResolveCaseDialog extends StatefulWidget {
  const _ResolveCaseDialog({required this.caseId});

  final String caseId;

  @override
  State<_ResolveCaseDialog> createState() => _ResolveCaseDialogState();
}

class _ResolveCaseDialogState extends State<_ResolveCaseDialog> {
  final TextEditingController _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final String note = _note.text.trim();
    if (note.length < 3) {
      setState(() {
        _error = 'Enter a note explaining how this case was checked.';
      });
      return;
    }
    Navigator.of(context).pop(note);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Resolve reconciliation case'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              'Case ${widget.caseId}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              key: const Key('admin_reconcile_note'),
              controller: _note,
              label: 'Resolution note',
              hint: 'What was verified with the provider?',
              maxLines: 3,
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _error!,
                key: const Key('admin_reconcile_error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('admin_reconcile_submit'),
          onPressed: _submit,
          child: const Text('Resolve'),
        ),
      ],
    );
  }
}

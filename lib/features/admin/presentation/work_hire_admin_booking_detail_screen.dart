import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/format/money.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../worker_hiring/data/models/work_admin_models.dart';
import '../../worker_hiring/data/models/work_booking_engine_models.dart';
import '../../worker_hiring/data/models/work_booking_model.dart';
import '../../worker_hiring/data/models/work_payment_engine_models.dart';
import '../../worker_hiring/domain/booking_engine_action.dart';
import '../../worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'work_hire_admin_common.dart';

/// Permission-gated Work Hire admin booking detail with server-scoped
/// exact address/contact details (`booking.support`) and audit on view.
class WorkHireAdminBookingDetailScreen extends ConsumerStatefulWidget {
  const WorkHireAdminBookingDetailScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  ConsumerState<WorkHireAdminBookingDetailScreen> createState() =>
      _WorkHireAdminBookingDetailScreenState();
}

class _WorkHireAdminBookingDetailScreenState
    extends ConsumerState<WorkHireAdminBookingDetailScreen> {
  final TextEditingController _refundAmount = TextEditingController();
  final TextEditingController _refundReason = TextEditingController();
  bool _busy = false;
  String? _refundError;

  @override
  void dispose() {
    _refundAmount.dispose();
    _refundReason.dispose();
    super.dispose();
  }

  Future<void> _requestRefund(String bookingId, int totalPaise) async {
    if (_busy) return;
    final int? amountPaise = Money.parseRupeesToPaise(_refundAmount.text);
    final String reason = _refundReason.text.trim();
    if (amountPaise == null || amountPaise <= 0) {
      setState(() => _refundError = 'Enter a valid refund amount in rupees.');
      return;
    }
    if (amountPaise > totalPaise) {
      setState(() => _refundError = 'Refund cannot exceed the booking total.');
      return;
    }
    if (reason.length < 3) {
      setState(() => _refundError = 'Enter a reason (at least 3 characters).');
      return;
    }
    setState(() {
      _refundError = null;
      _busy = true;
    });
    final RefundRequestResult? result = await ref
        .read(workHireAdminActionControllerProvider.notifier)
        .requestRefund(
          bookingId: bookingId,
          amountPaise: amountPaise,
          reason: reason,
          requestKey: 'admin-${DateTime.now().microsecondsSinceEpoch}',
        );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null) {
      final Object? error = ref
          .read(workHireAdminActionControllerProvider)
          .error;
      setState(() {
        _refundError = error == null
            ? 'Could not request the refund.'
            : mapError(error).userMessage;
      });
      return;
    }
    _refundAmount.clear();
    _refundReason.clear();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.approvalRequired
              ? 'Refund requested. A different administrator must approve it before processing.'
              : 'Refund requested.',
        ),
      ),
    );
  }

  Future<void> _resolveDispute(
    String disputeId, {
    required DisputeResolutionOutcome outcome,
    required String resolution,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    final WorkBookingModel? result = await ref
        .read(workHireAdminActionControllerProvider.notifier)
        .resolveDispute(
          disputeId: disputeId,
          outcome: outcome,
          resolution: resolution,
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
                ? 'Could not resolve the dispute.'
                : mapError(error).userMessage,
          ),
        ),
      );
      return;
    }
    ref.invalidate(adminBookingDetailProvider(widget.bookingId));
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Dispute resolved.')));
  }

  Future<void> _openResolveDialog(AdminDisputeItem dispute) async {
    final DisputeResolutionInput? input = await showResolveDisputeDialog(
      context,
      disputeId: dispute.id,
    );
    if (input == null || !mounted) return;
    await _resolveDispute(
      dispute.id,
      outcome: input.outcome,
      resolution: input.resolution,
    );
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<AdminBookingDetail> state = ref.watch(
      adminBookingDetailProvider(widget.bookingId),
    );

    return Scaffold(
      key: const Key('admin_booking_detail_screen'),
      appBar: AppBar(
        title: const Text('Booking support'),
        actions: <Widget>[
          IconButton(
            key: const Key('admin_booking_detail_refresh'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () =>
                ref.invalidate(adminBookingDetailProvider(widget.bookingId)),
          ),
        ],
      ),
      body: state.when(
        loading: () => const LoadingView(message: 'Loading booking...'),
        error: (Object error, StackTrace stackTrace) => ErrorView(
          key: const Key('admin_booking_detail_error'),
          title: 'Could not load booking',
          message: mapError(error, stackTrace: stackTrace).userMessage,
          onRetry: () =>
              ref.invalidate(adminBookingDetailProvider(widget.bookingId)),
        ),
        data: (AdminBookingDetail detail) {
          final WorkBookingModel booking = detail.booking;
          final AdminContext permissions = detail.permissions;
          final bool canSupport = permissions.can(
            AdminPermissions.bookingSupport,
          );
          final bool canRequestRefund = permissions.can(
            AdminPermissions.refundRequest,
          );
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: <Widget>[
              if (_busy) const LinearProgressIndicator(),
              _summaryCard(detail),
              const SizedBox(height: AppSpacing.md),
              _flagsCard(detail),
              const SizedBox(height: AppSpacing.md),
              _privateDetailsCard(detail),
              const SizedBox(height: AppSpacing.md),
              _moneyCard(booking),
              if (canRequestRefund) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                _refundRequestCard(booking),
              ],
              const SizedBox(height: AppSpacing.md),
              _sectionList<BookingObligationModel>(
                title: 'Payment obligations',
                emptyText: 'No payment obligations recorded.',
                items: detail.obligations,
                keyPrefix: 'admin_obligation',
                idOf: (BookingObligationModel o) => o.id,
                itemBuilder: (BookingObligationModel o) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${o.purpose} • ${o.status} • required '
                      '${Money.formatPaise(o.requiredPaise)}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    Text(
                      'Captured ${Money.formatPaise(o.capturedPaise)} • '
                      'refunded ${Money.formatPaise(o.netRefundedPaise)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _sectionList<BookingAttemptModel>(
                title: 'Payment attempts',
                emptyText: 'No payment attempts recorded.',
                items: detail.attempts,
                keyPrefix: 'admin_attempt',
                idOf: (BookingAttemptModel a) => a.id,
                itemBuilder: (BookingAttemptModel a) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${a.purpose} • ${a.provider} • ${a.statusLabel} • '
                      '${Money.formatPaise(a.amountPaise)}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (a.failureReason != null && a.failureReason!.isNotEmpty)
                      Text(
                        'Failure: ${a.failureReason}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (a.reconciliationReason != null &&
                        a.reconciliationReason!.isNotEmpty)
                      Text(
                        'Reconciliation: ${a.reconciliationReason}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _sectionList<BookingRefundModel>(
                title: 'Refunds',
                emptyText: 'No refunds recorded.',
                items: detail.refunds,
                keyPrefix: 'admin_booking_refund',
                idOf: (BookingRefundModel r) => r.id,
                itemBuilder: (BookingRefundModel r) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${r.statusLabel} • ${Money.formatPaise(r.amountPaise)} • '
                      '${r.provider}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    Text(
                      r.reason,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (r.approvedBy == null &&
                        r.provider == 'razorpay' &&
                        r.status == 'REQUESTED')
                      Text(
                        'Awaiting approval by a different administrator.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _disputesCard(detail, canSupport),
              const SizedBox(height: AppSpacing.md),
              _sectionList<BookingTimelineEntry>(
                title: 'Timeline',
                emptyText: 'No timeline entries recorded.',
                items: detail.timeline,
                keyPrefix: 'admin_timeline',
                idOf: (BookingTimelineEntry t) => t.id.toString(),
                itemBuilder: (BookingTimelineEntry t) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${t.toStatus} • ${t.actorType}'
                      '${t.reasonCode == null ? '' : ' • ${t.reasonCode}'}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    if (t.reason != null && t.reason!.isNotEmpty)
                      Text(
                        t.reason!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    Text(
                      formatAdminDateTime(t.createdAt),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _sectionList<AdminBookingNotification>(
                title: 'Notification outbox',
                emptyText: 'No booking notifications queued.',
                items: detail.notifications,
                keyPrefix: 'admin_booking_notification',
                idOf: (AdminBookingNotification n) => n.id,
                itemBuilder: (AdminBookingNotification n) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${n.templateKey} • ${n.status} • attempts ${n.attempts}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    Text(
                      'Recipient ${n.userId}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _summaryCard(AdminBookingDetail detail) {
    final WorkBookingModel booking = detail.booking;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    booking.serviceTitle.isEmpty
                        ? 'Booking ${booking.id}'
                        : booking.serviceTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                AdminStatusChip(label: booking.status.dbValue),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text('Booking ${booking.id}'),
            Text(
              'Engine ${booking.engineVersion} • version ${booking.version}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            AdminInfoRow(label: 'Customer', value: booking.customerName),
            AdminInfoRow(label: 'Worker', value: booking.workerName),
            AdminInfoRow(
              label: 'Primary skill',
              value: booking.workerPrimarySkill.isEmpty
                  ? '—'
                  : booking.workerPrimarySkill,
            ),
            AdminInfoRow(
              label: 'Work date',
              value: formatAdminDate(booking.workDate),
            ),
            AdminInfoRow(label: 'Days', value: booking.numberOfDays.toString()),
            AdminInfoRow(
              label: 'Work location',
              value: booking.workLocation.isEmpty ? '—' : booking.workLocation,
            ),
            AdminInfoRow(
              label: 'Work description',
              value: booking.workDescription.isEmpty
                  ? '—'
                  : booking.workDescription,
            ),
            if (booking.serviceScope.isNotEmpty)
              AdminInfoRow(label: 'Service scope', value: booking.serviceScope),
            if (booking.cancellationTerms.isNotEmpty)
              AdminInfoRow(
                label: 'Cancellation terms',
                value: booking.cancellationTerms,
              ),
            AdminInfoRow(
              label: 'Created',
              value: formatAdminDateTime(booking.createdAt),
            ),
          ],
        ),
      ),
    );
  }

  Widget _flagsCard(AdminBookingDetail detail) {
    final AdminBookingFlags flags = detail.flags;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Card(
      key: const Key('admin_booking_flags'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: <Widget>[
            AdminStatusChip(
              label: flags.disputed ? 'Dispute open' : 'No open dispute',
              color: flags.disputed ? colors.error : null,
            ),
            AdminStatusChip(
              label: flags.reconciliationRequired
                  ? 'Reconciliation required'
                  : 'No reconciliation case',
              color: flags.reconciliationRequired ? Colors.orange : null,
            ),
            AdminStatusChip(
              label: flags.refundPending
                  ? 'Refund pending'
                  : 'No pending refund',
            ),
            if (flags.isOwnBooking)
              const AdminStatusChip(label: 'Includes your own booking'),
          ],
        ),
      ),
    );
  }

  Widget _privateDetailsCard(AdminBookingDetail detail) {
    if (!detail.exactDetailsVisible || detail.privateDetails == null) {
      return Card(
        key: const Key('admin_booking_private_restricted'),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: <Widget>[
              const Icon(Icons.lock_outline),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Exact service address, contact number and task notes are '
                  'visible only to booking support staff.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final AdminPrivateDetails details = detail.privateDetails!;
    return AdminSection(
      key: const Key('admin_booking_private_details'),
      title: 'Exact service details',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AdminInfoRow(
            label: 'Locality',
            value: details.locality.isEmpty ? '—' : details.locality,
          ),
          AdminInfoRow(
            label: 'Service address',
            value: details.serviceAddress.isEmpty
                ? '—'
                : details.serviceAddress,
            valueKey: const Key('admin_booking_service_address'),
          ),
          AdminInfoRow(
            label: 'Contact number',
            value: details.contactNumber.isEmpty ? '—' : details.contactNumber,
            valueKey: const Key('admin_booking_contact_number'),
          ),
          AdminInfoRow(
            label: 'Task notes',
            value: details.taskNotes.isEmpty ? '—' : details.taskNotes,
            valueKey: const Key('admin_booking_task_notes'),
          ),
        ],
      ),
    );
  }

  Widget _moneyCard(WorkBookingModel booking) {
    return AdminSection(
      title: 'Money snapshot (integer paise)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AdminInfoRow(
            label: 'Total',
            value: Money.formatPaise(booking.totalAmountPaise),
          ),
          AdminInfoRow(
            label: 'Advance',
            value: Money.formatPaise(booking.advanceAmountPaise),
          ),
          AdminInfoRow(
            label: 'Balance',
            value: Money.formatPaise(booking.balanceAmountPaise),
          ),
          AdminInfoRow(
            label: 'Commission',
            value: Money.formatPaise(booking.commissionPaise ?? 0),
          ),
          AdminInfoRow(
            label: 'Payment method',
            value: booking.paymentMethod.name,
          ),
          if (booking.policyVersion != null &&
              booking.policyVersion!.isNotEmpty)
            AdminInfoRow(
              label: 'Policy version',
              value: booking.policyVersion!,
            ),
        ],
      ),
    );
  }

  Widget _refundRequestCard(WorkBookingModel booking) {
    return AdminSection(
      title: 'Request refund',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Provider refunds need approval from a different administrator.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          AppTextField(
            key: const Key('admin_refund_amount'),
            controller: _refundAmount,
            label: 'Amount (INR)',
            hint: 'e.g. 500.00',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppTextField(
            key: const Key('admin_refund_reason'),
            controller: _refundReason,
            label: 'Reason',
            hint: 'Why is this refund being requested?',
            maxLines: 2,
          ),
          if (_refundError != null) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _refundError!,
              key: const Key('admin_refund_error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          FilledButton(
            key: const Key('admin_refund_request_submit'),
            onPressed: _busy
                ? null
                : () => _requestRefund(booking.id, booking.totalAmountPaise),
            child: const Text('Request refund'),
          ),
        ],
      ),
    );
  }

  Widget _disputesCard(AdminBookingDetail detail, bool canSupport) {
    final List<AdminDisputeItem> disputes = detail.disputes;
    return AdminSection(
      title: 'Disputes',
      child: disputes.isEmpty
          ? Text(
              'No disputes recorded for this booking.',
              style: Theme.of(context).textTheme.bodySmall,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final AdminDisputeItem dispute in disputes)
                  Padding(
                    key: Key('admin_booking_dispute_${dispute.id}'),
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                '${dispute.category} • ${dispute.statusLabel}',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ),
                            if (canSupport && !dispute.isResolved)
                              TextButton(
                                key: Key(
                                  'admin_booking_dispute_resolve_${dispute.id}',
                                ),
                                onPressed: () => _openResolveDialog(dispute),
                                child: const Text('Resolve'),
                              ),
                          ],
                        ),
                        if (dispute.details.isNotEmpty)
                          Text(
                            dispute.details,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        if (dispute.resolution != null &&
                            dispute.resolution!.isNotEmpty)
                          Text(
                            'Resolution: ${dispute.resolution}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        if (dispute.assignedTo != null)
                          Text(
                            'Assigned to ${dispute.assignedName ?? dispute.assignedTo}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _sectionList<T>({
    required String title,
    required String emptyText,
    required List<T> items,
    required String keyPrefix,
    required String Function(T item) idOf,
    required Widget Function(T item) itemBuilder,
  }) {
    return AdminSection(
      title: title,
      child: items.isEmpty
          ? Text(emptyText, style: Theme.of(context).textTheme.bodySmall)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final T item in items)
                  Padding(
                    key: Key('${keyPrefix}_${idOf(item)}'),
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: itemBuilder(item),
                  ),
              ],
            ),
    );
  }
}

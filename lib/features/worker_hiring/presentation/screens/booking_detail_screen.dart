import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/errors/app_exception.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/format/money.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/loading_view.dart';
import '../../../../core/widgets/price_text.dart';
import '../../data/models/work_booking_engine_models.dart';
import '../../data/models/work_booking_model.dart';
import '../../data/repositories/worker_hiring_repository.dart';
import '../../domain/booking_engine_action.dart';
import '../../domain/booking_time.dart';
import '../../domain/work_booking_engine_input.dart';
import '../../domain/worker_booking_action.dart';
import '../../domain/worker_booking_status.dart';
import '../providers/worker_hiring_providers.dart';
import '../widgets/booking_payment_card.dart';
import '../widgets/booking_status_badge.dart';

/// Booking detail and lifecycle actions for a customer or assigned worker.
///
/// Reads a single `work_bookings` row through RLS and applies only the
/// transitions allowed by the database guard trigger:
/// customer cancels pending; worker accepts/rejects pending, starts accepted
/// work and completes in-progress work. Booking details and price snapshots
/// are server-owned and cannot be edited here.
class BookingDetailScreen extends ConsumerStatefulWidget {
  const BookingDetailScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  ConsumerState<BookingDetailScreen> createState() =>
      _BookingDetailScreenState();
}

class _BookingDetailScreenState extends ConsumerState<BookingDetailScreen> {
  String? _busyAction;
  String? _actionError;
  bool _acting = false;

  // Phase 3 booking-engine action state.
  String? _engineBusyAction;
  String? _engineActionError;
  bool _engineActing = false;
  bool _expireScheduled = false;
  final Map<String, String> _engineActionKeys = <String, String>{};

  bool get _busy =>
      _acting ||
      _busyAction != null ||
      _engineActing ||
      _engineBusyAction != null;

  Future<void> _refresh() async {
    final bool phase3 =
        ref.read(workBookingProvider(widget.bookingId)).value?.isPhase3 ??
        false;
    if (phase3) {
      if (mounted) {
        setState(() {
          _engineActionError = null;
        });
      }
      await ref.read(workBookingExpiryControllerProvider.notifier).expireDue();
      if (!mounted) return;
    }
    _expireScheduled = phase3;
    ref.invalidate(workBookingProvider(widget.bookingId));
    ref.invalidate(workPaymentProvider(widget.bookingId));
  }

  void _scheduleExpirySweep(WorkBookingModel booking) {
    if (!booking.isPhase3 || _expireScheduled) return;
    _expireScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await ref.read(workBookingExpiryControllerProvider.notifier).expireDue();
    });
  }

  Future<void> _runAction(
    WorkBookingModel booking,
    WorkerBookingAction action, {
    String? reason,
  }) async {
    if (_busy) return;
    final String actionKey = switch (action) {
      WorkerBookingAction.accept => 'accept',
      WorkerBookingAction.reject => 'reject',
      WorkerBookingAction.start => 'start',
      WorkerBookingAction.complete => 'complete',
      WorkerBookingAction.cancel => 'cancel',
    };
    setState(() {
      _acting = true;
      _busyAction = actionKey;
      _actionError = null;
    });

    final WorkBookingModel? updated = await ref
        .read(workerBookingControllerProvider.notifier)
        .applyAction(bookingId: booking.id, action: action, reason: reason);
    if (!mounted) return;
    setState(() {
      _acting = false;
      _busyAction = null;
    });

    if (updated == null) {
      final Object? error = ref.read(workerBookingControllerProvider).error;
      setState(() {
        _actionError = error == null
            ? 'Something went wrong. Please try again.'
            : mapError(error).userMessage;
      });
      return;
    }

    final String message = switch (action) {
      WorkerBookingAction.accept => 'Booking accepted.',
      WorkerBookingAction.reject => 'Booking rejected.',
      WorkerBookingAction.start => 'Work started.',
      WorkerBookingAction.complete => 'Work marked as completed.',
      WorkerBookingAction.cancel => 'Booking cancelled.',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _onAccept(WorkBookingModel booking) {
    return _runAction(booking, WorkerBookingAction.accept);
  }

  Future<void> _onStart(WorkBookingModel booking) {
    return _runAction(booking, WorkerBookingAction.start);
  }

  Future<void> _onReject(WorkBookingModel booking) async {
    final String? reason = await showDialog<String>(
      context: context,
      builder: (_) => const _RejectBookingDialog(),
    );
    if (!mounted || reason == null) return;
    await _runAction(booking, WorkerBookingAction.reject, reason: reason);
  }

  Future<void> _onComplete(WorkBookingModel booking) async {
    final bool confirmed = await _confirmDialog(
      title: 'Mark work as completed?',
      message:
          'Confirm the work is finished. This closes the booking and '
          'cannot be undone from the app.',
      confirmLabel: 'Mark completed',
      cancelLabel: 'Not yet',
      confirmKey: const Key('booking_complete_confirm'),
    );
    if (!mounted || !confirmed) return;
    await _runAction(booking, WorkerBookingAction.complete);
  }

  Future<void> _onCancel(WorkBookingModel booking) async {
    final bool confirmed = await _confirmDialog(
      title: 'Cancel booking?',
      message:
          'This hire request will be cancelled. The worker will no longer '
          'receive this request.',
      confirmLabel: 'Cancel booking',
      cancelLabel: 'Keep booking',
      confirmKey: const Key('booking_cancel_confirm'),
    );
    if (!mounted || !confirmed) return;
    await _runAction(booking, WorkerBookingAction.cancel);
  }

  Future<bool> _confirmDialog({
    required String title,
    required String message,
    required String confirmLabel,
    required String cancelLabel,
    required Key confirmKey,
  }) async {
    final bool? result = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(cancelLabel),
          ),
          TextButton(
            key: confirmKey,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  // ---------------------------------------------------------------------------
  // Phase 3 booking-engine actions (server next_actions are authoritative)
  // ---------------------------------------------------------------------------

  Future<void> _runEngineAction(
    WorkBookingModel booking,
    BookingEngineAction action, {
    String? reason,
    DisputeCategory? disputeCategory,
  }) async {
    if (_busy) return;
    final String busyKey = action.wireValue.toLowerCase();
    final String trimmedReason = reason?.trim() ?? '';
    final String keyScope = <String>[
      booking.id,
      action.wireValue,
      booking.version.toString(),
      trimmedReason,
      disputeCategory?.wireValue ?? '',
    ].join('|');
    final String requestKey = _engineActionKeys.putIfAbsent(
      keyScope,
      generateRequestKey,
    );
    setState(() {
      _engineActing = true;
      _engineBusyAction = busyKey;
      _engineActionError = null;
    });
    final WorkBookingModel? updated = await ref
        .read(workBookingEngineControllerProvider.notifier)
        .applyAction(
          bookingId: booking.id,
          action: action,
          reason: trimmedReason.isEmpty ? null : trimmedReason,
          requestKey: requestKey,
          expectedVersion: booking.version,
          disputeCategory: disputeCategory,
        );
    if (!mounted) return;
    setState(() {
      _engineActing = false;
      _engineBusyAction = null;
    });
    if (updated == null) {
      final Object? error = ref.read(workBookingEngineControllerProvider).error;
      final AppException mapped = mapError(
        error ?? const UnexpectedException(),
      );
      setState(() {
        _engineActionError = mapped.userMessage;
      });
      if (mapped is ConflictException) {
        ref.invalidate(workBookingProvider(widget.bookingId));
      }
      return;
    }
    _engineActionKeys.remove(keyScope);
    ref.invalidate(workBookingProvider(widget.bookingId));
    final String message = switch (action) {
      BookingEngineAction.accept => 'Booking accepted.',
      BookingEngineAction.reject => 'Booking rejected.',
      BookingEngineAction.cancel => 'Booking cancelled.',
      BookingEngineAction.start => 'Work started.',
      BookingEngineAction.markWorkDone => 'Work marked as done.',
      BookingEngineAction.confirmWork =>
        updated.status == WorkerBookingStatus.balanceDue
            ? 'Work confirmed. The remaining balance is now due.'
            : 'Work confirmed. Booking completed.',
      BookingEngineAction.openDispute => 'Dispute opened for support review.',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _onEngineAccept(WorkBookingModel booking) {
    return _runEngineAction(booking, BookingEngineAction.accept);
  }

  Future<void> _onEngineReject(WorkBookingModel booking) async {
    final String? reason = await showDialog<String>(
      context: context,
      builder: (_) => const _EngineReasonDialog(
        title: 'Reject request?',
        message:
            'Tell the customer why you cannot take this work. If the '
            'advance was already paid, a refund will be requested under '
            'the test policy.',
        fieldLabel: 'Reason',
        hintText: 'e.g. Already booked on this time slot',
        confirmLabel: 'Reject request',
        cancelLabel: 'Keep request',
        required: true,
        minLength: 3,
        fieldKey: Key('booking_engine_reason_field'),
        confirmKey: Key('booking_engine_reason_confirm'),
      ),
    );
    if (!mounted || reason == null) return;
    await _runEngineAction(booking, BookingEngineAction.reject, reason: reason);
  }

  Future<void> _onEngineCancel(
    WorkBookingModel booking, {
    required bool worker,
  }) async {
    final String? reason = await showDialog<String>(
      context: context,
      builder: (_) => _EngineReasonDialog(
        title: 'Cancel booking?',
        message: worker
            ? 'The customer will be notified and any captured advance will '
                  'be refunded under the test policy.'
            : 'Any captured advance will be refunded under the test policy. '
                  'The worker will be notified.',
        fieldLabel: worker ? 'Reason' : 'Reason (optional)',
        hintText: worker
            ? 'e.g. Unable to reach the location'
            : 'e.g. Plans changed',
        confirmLabel: 'Cancel booking',
        cancelLabel: 'Keep booking',
        required: worker,
        minLength: worker ? 3 : 0,
        fieldKey: const Key('booking_engine_reason_field'),
        confirmKey: const Key('booking_cancel_confirm'),
      ),
    );
    if (!mounted || reason == null) return;
    await _runEngineAction(booking, BookingEngineAction.cancel, reason: reason);
  }

  Future<void> _onEngineStart(WorkBookingModel booking) async {
    final bool confirmed = await _confirmDialog(
      title: 'Start work?',
      message:
          'Confirm you are starting the work for this booking now. The '
          'customer will see that work is in progress.',
      confirmLabel: 'Start work',
      cancelLabel: 'Not yet',
      confirmKey: const Key('booking_engine_start_confirm'),
    );
    if (!mounted || !confirmed) return;
    await _runEngineAction(booking, BookingEngineAction.start);
  }

  Future<void> _onEngineMarkDone(WorkBookingModel booking) async {
    final bool confirmed = await _confirmDialog(
      title: 'Mark work as done?',
      message:
          'Confirm the work is finished. The customer will be asked to '
          'confirm completion and pay any remaining balance.',
      confirmLabel: 'Mark done',
      cancelLabel: 'Not yet',
      confirmKey: const Key('booking_engine_mark_done_confirm'),
    );
    if (!mounted || !confirmed) return;
    await _runEngineAction(booking, BookingEngineAction.markWorkDone);
  }

  Future<void> _onEngineConfirmWork(WorkBookingModel booking) async {
    final bool hasBalance = booking.balanceAmountPaise > 0;
    final bool confirmed = await _confirmDialog(
      title: 'Confirm work completed?',
      message: hasBalance
          ? 'Confirm the work is complete. You will then need to pay the '
                'remaining balance of '
                '${Money.formatPaise(booking.balanceAmountPaise)}.'
          : 'Confirm the work is complete. This closes the booking.',
      confirmLabel: 'Confirm work',
      cancelLabel: 'Not yet',
      confirmKey: const Key('booking_engine_confirm_work_confirm'),
    );
    if (!mounted || !confirmed) return;
    await _runEngineAction(booking, BookingEngineAction.confirmWork);
  }

  Future<void> _onEngineOpenDispute(WorkBookingModel booking) async {
    final ({DisputeCategory category, String details})? result =
        await showDialog<({DisputeCategory category, String details})>(
          context: context,
          builder: (_) => const _DisputeDialog(),
        );
    if (!mounted || result == null) return;
    await _runEngineAction(
      booking,
      BookingEngineAction.openDispute,
      reason: result.details,
      disputeCategory: result.category,
    );
  }

  Future<void> _onPay(WorkBookingModel booking, PaymentPurpose purpose) async {
    if (_busy) return;
    final String purposeWire = purpose == PaymentPurpose.balance
        ? 'balance'
        : 'advance';
    await context.push(
      AppRoutes.workHireAdvanceCheckoutPath(booking.id, purpose: purposeWire),
    );
    if (!mounted) return;
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final WorkerHiringRepository? repo = ref.watch(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      return const Scaffold(
        appBar: _BookingAppBar(),
        body: EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Work Hire unavailable',
          message: 'Supabase is not configured for this build.',
        ),
      );
    }
    if (repo.currentUserId == null) {
      return Scaffold(
        appBar: const _BookingAppBar(),
        body: EmptyState(
          icon: Icons.login_outlined,
          title: 'Sign in to continue',
          message: 'Sign in to view this booking.',
          action: AppButton(
            label: 'Sign in',
            icon: Icons.login,
            expand: false,
            onPressed: () => context.go(AppRoutes.login),
          ),
        ),
      );
    }

    final AsyncValue<WorkBookingModel?> bookingState = ref.watch(
      workBookingProvider(widget.bookingId),
    );
    return Scaffold(
      appBar: _BookingAppBar(onRefresh: _busy ? null : _refresh),
      body: bookingState.when(
        loading: () => const LoadingView(message: 'Loading booking...'),
        error: (Object error, StackTrace stackTrace) => ErrorView(
          key: const Key('booking_detail_error'),
          title: 'Could not load booking',
          message: mapError(error, stackTrace: stackTrace).userMessage,
          onRetry: _refresh,
        ),
        data: (WorkBookingModel? booking) {
          if (booking == null) {
            return EmptyState(
              key: const Key('booking_not_found'),
              icon: Icons.event_busy_outlined,
              title: 'Booking not found',
              message:
                  'This booking does not exist or you do not have access '
                  'to it.',
              action: AppButton(
                label: 'Go back',
                icon: Icons.arrow_back,
                variant: AppButtonVariant.outlined,
                expand: false,
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go(AppRoutes.workHireFindWorkers);
                  }
                },
              ),
            );
          }
          if (booking.isPhase3) {
            _scheduleExpirySweep(booking);
            return _buildPhase3Body(context, booking, repo.currentUserId);
          }
          return _buildBody(context, booking, repo.currentUserId);
        },
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WorkBookingModel booking,
    String? currentUserId,
  ) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final DateFormat dateFormat = DateFormat('d MMM yyyy');
    final DateFormat dateTimeFormat = DateFormat('d MMM yyyy, h:mm a');
    final String? reason = booking.statusReason?.trim();
    final bool customer = booking.isCustomer(currentUserId);
    final bool worker = booking.isWorker(currentUserId);
    final String? instructions = booking.additionalInstructions?.trim();
    final String duration =
        '${booking.numberOfDays} '
        '${booking.numberOfDays == 1 ? 'day' : 'days'}';

    final bool canCancel = booking.canCustomerCancel(currentUserId);
    final bool canAccept = booking.canWorkerAccept(currentUserId);
    final bool canReject = booking.canWorkerReject(currentUserId);
    final bool canStart = booking.canWorkerStart(currentUserId);
    final bool canComplete = booking.canWorkerComplete(currentUserId);
    final bool hasActions =
        canCancel || canAccept || canReject || canStart || canComplete;

    String? hint;
    if (!hasActions) {
      if (booking.status == WorkerBookingStatus.pending && customer) {
        hint = 'Waiting for the worker to accept or reject your request.';
      } else if (booking.status == WorkerBookingStatus.accepted && customer) {
        hint = 'The worker will start the work on the scheduled date.';
      } else if (booking.status == WorkerBookingStatus.pending && worker) {
        hint = 'Respond to this request from the actions below.';
      } else if (booking.status.isTerminal) {
        hint = 'No further actions are available for this booking.';
      }
    }

    final String guidance = _nextStepGuidance(
      booking,
      customer: customer,
      worker: worker,
    );
    final List<Widget> actionButtons = <Widget>[
      if (canCancel)
        AppButton(
          key: const Key('booking_action_cancel'),
          label: 'Cancel booking',
          icon: Icons.cancel_outlined,
          variant: AppButtonVariant.outlined,
          isLoading: _busyAction == 'cancel',
          onPressed: _busy ? null : () => _onCancel(booking),
        ),
      if (canAccept)
        AppButton(
          key: const Key('booking_action_accept'),
          label: 'Accept request',
          icon: Icons.check_circle_outline,
          isLoading: _busyAction == 'accept',
          onPressed: _busy ? null : () => _onAccept(booking),
        ),
      if (canReject)
        AppButton(
          key: const Key('booking_action_reject'),
          label: 'Reject request',
          icon: Icons.close_outlined,
          variant: AppButtonVariant.outlined,
          isLoading: _busyAction == 'reject',
          onPressed: _busy ? null : () => _onReject(booking),
        ),
      if (canStart)
        AppButton(
          key: const Key('booking_action_start'),
          label: 'Start work',
          icon: Icons.play_arrow_outlined,
          isLoading: _busyAction == 'start',
          onPressed: _busy ? null : () => _onStart(booking),
        ),
      if (canComplete)
        AppButton(
          key: const Key('booking_action_complete'),
          label: 'Mark as completed',
          icon: Icons.task_alt_outlined,
          isLoading: _busyAction == 'complete',
          onPressed: _busy ? null : () => _onComplete(booking),
        ),
    ];

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        key: const Key('booking_detail_body'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        children: <Widget>[
          Card(
            key: const Key('booking_status_card'),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Text('Booking status', style: text.titleMedium),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      BookingStatusBadge(
                        key: const Key('booking_status_label'),
                        status: booking.status,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(booking.status.description, style: text.bodyMedium),
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    key: const Key('booking_next_step'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          Icons.lightbulb_outline,
                          size: 18,
                          color: colors.primary,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text('Next step', style: text.labelLarge),
                              const SizedBox(height: AppSpacing.xs),
                              Text(guidance, style: text.bodySmall),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (reason != null && reason.isNotEmpty) ...<Widget>[
                    const SizedBox(height: AppSpacing.md),
                    Container(
                      key: const Key('booking_status_reason'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: colors.errorContainer.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('Reason', style: text.labelLarge),
                          const SizedBox(height: AppSpacing.xs),
                          Text(reason, style: text.bodyMedium),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Work and booking', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  _DetailRow(label: 'Worker', value: booking.workerName),
                  _DetailRow(
                    label: 'Primary skill',
                    value: booking.workerPrimarySkill,
                  ),
                  _DetailRow(
                    label: 'Requested by',
                    value: booking.customerName,
                  ),
                  _DetailRow(
                    label: 'Work date',
                    value: dateFormat.format(booking.workDate),
                  ),
                  _DetailRow(label: 'Duration', value: duration),
                  _DetailRow(
                    label: 'Work location',
                    value: booking.workLocation,
                  ),
                  _DetailRow(
                    label: 'Contact number',
                    value: booking.contactNumber,
                  ),
                  _DetailRow(
                    label: 'Payment method',
                    value: booking.paymentMethod.label,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            key: const Key('booking_price_card'),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Price breakdown', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  _DetailRow(
                    label: 'Daily salary',
                    value:
                        '${Money.formatPaise(booking.dailySalaryPaise)} / day',
                  ),
                  _DetailRow(
                    label: 'Number of days',
                    value: '${booking.numberOfDays}',
                  ),
                  const Divider(height: AppSpacing.lg),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text('Estimated total', style: text.labelLarge),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'Fixed when this request was sent.',
                              style: text.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      PriceText(
                        booking.estimatedTotalPaise,
                        key: const Key('booking_total'),
                        style: text.titleMedium?.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          BookingPaymentCard(
            bookingId: booking.id,
            currentUserId: currentUserId,
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Work description', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  Text(booking.workDescription, style: text.bodyMedium),
                ],
              ),
            ),
          ),
          if (instructions != null && instructions.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Additional instructions', style: text.titleMedium),
                    const SizedBox(height: AppSpacing.sm),
                    Text(instructions, style: text.bodyMedium),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Card(
            key: const Key('booking_activity_card'),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Activity', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  _ActivityRow(
                    icon: Icons.send_outlined,
                    label: 'Request sent',
                    value: dateTimeFormat.format(booking.createdAt.toLocal()),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _ActivityRow(
                    icon: Icons.update_outlined,
                    label: 'Last updated',
                    value: dateTimeFormat.format(booking.updatedAt.toLocal()),
                  ),
                ],
              ),
            ),
          ),
          if (hasActions || _actionError != null) ...<Widget>[
            const SizedBox(height: AppSpacing.lg),
            Card(
              key: const Key('booking_actions_card'),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Actions', style: text.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      _actionsHelp(
                        canCancel: canCancel,
                        canAccept: canAccept,
                        canReject: canReject,
                        canStart: canStart,
                        canComplete: canComplete,
                      ),
                      style: text.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    for (int i = 0; i < actionButtons.length; i++) ...<Widget>[
                      if (i > 0) const SizedBox(height: AppSpacing.sm),
                      actionButtons[i],
                    ],
                    if (_actionError != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        _actionError!,
                        key: const Key('booking_action_error'),
                        style: text.bodyMedium?.copyWith(color: colors.error),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ] else if (hint != null) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Text(
              hint,
              key: const Key('booking_no_actions_hint'),
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPhase3Body(
    BuildContext context,
    WorkBookingModel booking,
    String? currentUserId,
  ) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool customer = booking.isCustomer(currentUserId);
    final bool worker = booking.isWorker(currentUserId);
    final String? reason = booking.statusReason?.trim();
    final String guidance = _nextStepGuidance(
      booking,
      customer: customer,
      worker: worker,
    );
    final DateTime? startsAt = booking.startsAt;
    final DateTime? endsAt = booking.endsAt;
    final String slotText = startsAt != null && endsAt != null
        ? formatIstRange(startsAt, endsAt)
        : 'Not scheduled';
    final String durationText = booking.durationMinutes != null
        ? '${booking.durationMinutes} min'
        : 'Not specified';
    final String localityText = booking.locality.trim().isNotEmpty
        ? booking.locality.trim()
        : booking.workLocation;
    final String? address = booking.serviceAddress?.trim();
    final bool exactVisible =
        booking.privateDetailsVisible && address != null && address.isNotEmpty;
    final String exactAddressText = exactVisible
        ? address
        : 'Shared with the worker after they accept.';
    final String contactNumber = booking.contactNumber.trim();
    final String contactText =
        booking.privateDetailsVisible && contactNumber.isNotEmpty
        ? contactNumber
        : 'Shared with the worker after they accept.';
    final String taskNotes = (booking.taskNotes?.trim().isNotEmpty ?? false)
        ? booking.taskNotes!.trim()
        : booking.workDescription.trim();
    final bool hasActionsCard =
        booking.nextActions.isNotEmpty || _engineActionError != null;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        key: const Key('booking_detail_body'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        children: <Widget>[
          Card(
            key: const Key('booking_status_card'),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Text('Booking status', style: text.titleMedium),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      BookingStatusBadge(
                        key: const Key('booking_status_label'),
                        status: booking.status,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(booking.status.description, style: text.bodyMedium),
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    key: const Key('booking_next_step'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Icon(
                          Icons.lightbulb_outline,
                          size: 18,
                          color: colors.primary,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text('Next step', style: text.labelLarge),
                              const SizedBox(height: AppSpacing.xs),
                              Text(guidance, style: text.bodySmall),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (reason != null && reason.isNotEmpty) ...<Widget>[
                    const SizedBox(height: AppSpacing.md),
                    Container(
                      key: const Key('booking_status_reason'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: colors.errorContainer.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('Reason', style: text.labelLarge),
                          const SizedBox(height: AppSpacing.xs),
                          Text(reason, style: text.bodyMedium),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            key: const Key('booking_phase3_details_card'),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Work and booking', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  _DetailRow(label: 'Worker', value: booking.workerName),
                  if (booking.workerPrimarySkill.trim().isNotEmpty)
                    _DetailRow(
                      label: 'Primary skill',
                      value: booking.workerPrimarySkill,
                    ),
                  _DetailRow(
                    label: 'Requested by',
                    value: booking.customerName,
                  ),
                  _DetailRow(
                    label: 'Service',
                    value: booking.serviceTitle.trim().isNotEmpty
                        ? booking.serviceTitle
                        : 'Not specified',
                  ),
                  if (booking.serviceScope.trim().isNotEmpty)
                    _DetailRow(
                      label: 'Scope',
                      value: booking.serviceScope.trim(),
                    ),
                  _DetailRow(label: 'Time slot', value: slotText),
                  _DetailRow(label: 'Duration', value: durationText),
                  _DetailRow(label: 'Locality', value: localityText),
                  _DetailRow(label: 'Service address', value: exactAddressText),
                  _DetailRow(label: 'Contact number', value: contactText),
                  if (booking.policyVersion != null &&
                      booking.policyVersion!.trim().isNotEmpty)
                    _DetailRow(
                      label: 'Policy version',
                      value: booking.policyVersion!,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            key: const Key('booking_price_card'),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Price breakdown', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  _Phase3AmountRow(
                    label: 'Service total',
                    paise: booking.totalAmountPaise,
                    valueKey: const Key('booking_total'),
                  ),
                  _Phase3AmountRow(
                    label: 'Advance',
                    paise: booking.advanceAmountPaise,
                    valueKey: const Key('booking_advance'),
                  ),
                  _Phase3AmountRow(
                    label: 'Balance after work',
                    paise: booking.balanceAmountPaise,
                    valueKey: const Key('booking_balance'),
                  ),
                  if (booking.commissionPaise != null) ...<Widget>[
                    const Divider(height: AppSpacing.lg),
                    Text(
                      'Platform commission snapshot '
                      '(payouts disabled in this phase)',
                      style: text.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    PriceText(
                      booking.commissionPaise!,
                      key: const Key('booking_commission'),
                      style: text.bodyMedium,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Estimated worker share (test-mode estimate only)',
                      style: text.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    PriceText(
                      (booking.totalAmountPaise - booking.commissionPaise!)
                          .clamp(0, booking.totalAmountPaise),
                      key: const Key('booking_estimated_worker_share'),
                      style: text.bodyMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Payouts are disabled. This is an estimate, not settled '
                      'earnings or a transfer.',
                      key: const Key('booking_payout_disabled_note'),
                      style: text.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (booking.cancellationTerms.trim().isNotEmpty) ...<Widget>[
                    const Divider(height: AppSpacing.lg),
                    Text(
                      'Cancellation & refund policy',
                      style: text.labelLarge,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      booking.cancellationTerms.trim(),
                      style: text.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (booking.holdExpiresAt != null ||
              booking.acceptanceExpiresAt != null ||
              booking.completedAt != null) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Card(
              key: const Key('booking_deadlines_card'),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Deadlines', style: text.titleMedium),
                    const SizedBox(height: AppSpacing.sm),
                    if (booking.holdExpiresAt != null)
                      _DetailRow(
                        label: 'Advance hold',
                        value: formatIstDateTime(booking.holdExpiresAt!),
                      ),
                    if (booking.acceptanceExpiresAt != null)
                      _DetailRow(
                        label: 'Worker deadline',
                        value: formatIstDateTime(booking.acceptanceExpiresAt!),
                      ),
                    if (booking.completedAt != null)
                      _DetailRow(
                        label: 'Completed',
                        value: formatIstDateTime(booking.completedAt!),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Card(
            key: const Key('booking_task_notes_card'),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Task notes', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    taskNotes.isEmpty
                        ? 'No task notes were provided.'
                        : taskNotes,
                    key: const Key('booking_task_notes'),
                    style: text.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
          if (booking.obligations.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Card(
              key: const Key('booking_obligations_card'),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Payment obligations', style: text.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Test policy: online payments run in test mode only; '
                      'refunds are processed through the payment provider and '
                      'the server records the final status.',
                      style: text.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    for (final BookingObligationModel obligation
                        in booking.obligations)
                      _Phase3ObligationRow(obligation: obligation),
                  ],
                ),
              ),
            ),
          ],
          if (booking.refunds.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Card(
              key: const Key('booking_refunds_card'),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Refunds', style: text.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Refund status is updated by the server after test-mode '
                      'provider processing. Only a confirmed processed refund '
                      'is final.',
                      style: text.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    for (final BookingRefundModel refund in booking.refunds)
                      _Phase3RefundRow(refund: refund),
                  ],
                ),
              ),
            ),
          ],
          if (booking.attempts.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Card(
              key: const Key('booking_attempts_card'),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Payment attempts (test)', style: text.titleMedium),
                    const SizedBox(height: AppSpacing.sm),
                    for (final BookingAttemptModel attempt in booking.attempts)
                      _Phase3AttemptRow(attempt: attempt),
                  ],
                ),
              ),
            ),
          ],
          if (booking.dispute != null) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            _Phase3DisputeCard(dispute: booking.dispute!),
          ],
          const SizedBox(height: AppSpacing.md),
          Card(
            key: const Key('booking_timeline_card'),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Timeline', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  if (booking.timeline.isEmpty)
                    Text(
                      'No timeline entries yet.',
                      style: text.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    )
                  else
                    for (final BookingTimelineEntry entry in booking.timeline)
                      _Phase3TimelineRow(entry: entry),
                ],
              ),
            ),
          ),
          if (hasActionsCard) ...<Widget>[
            const SizedBox(height: AppSpacing.lg),
            Card(
              key: const Key('booking_actions_card'),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Actions', style: text.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Actions are provided by the server for your role and '
                      'the current booking state.',
                      style: text.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    for (int i = 0; i < booking.nextActions.length; i++) ...[
                      if (i > 0) const SizedBox(height: AppSpacing.sm),
                      _buildEngineActionButton(
                        booking,
                        booking.nextActions[i],
                        worker: worker,
                      ),
                    ],
                    if (_engineActionError != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        _engineActionError!,
                        key: const Key('booking_action_error'),
                        style: text.bodyMedium?.copyWith(color: colors.error),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          key: const Key('booking_action_refresh'),
                          onPressed: _busy ? null : _refresh,
                          child: const Text('Refresh booking'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ] else ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Text(
              _phase3NoActionsHint(booking),
              key: const Key('booking_no_actions_hint'),
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Card(
            key: const Key('booking_activity_card'),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Activity', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  _ActivityRow(
                    icon: Icons.send_outlined,
                    label: 'Booking created',
                    value: formatIstDateTime(booking.createdAt),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _ActivityRow(
                    icon: Icons.update_outlined,
                    label: 'Last updated',
                    value: formatIstDateTime(booking.updatedAt),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEngineActionButton(
    WorkBookingModel booking,
    BookingNextAction next, {
    required bool worker,
  }) {
    switch (next) {
      case BookingNextAction.payAdvance:
        return AppButton(
          key: const Key('booking_action_pay_advance'),
          label: 'Pay advance',
          icon: Icons.payments_outlined,
          onPressed: _busy
              ? null
              : () => _onPay(booking, PaymentPurpose.advance),
        );
      case BookingNextAction.payBalance:
        return AppButton(
          key: const Key('booking_action_pay_balance'),
          label: 'Pay balance',
          icon: Icons.account_balance_wallet_outlined,
          onPressed: _busy
              ? null
              : () => _onPay(booking, PaymentPurpose.balance),
        );
      case BookingNextAction.accept:
        return AppButton(
          key: const Key('booking_action_accept'),
          label: 'Accept request',
          icon: Icons.check_circle_outline,
          isLoading: _engineBusyAction == 'accept',
          onPressed: _busy ? null : () => _onEngineAccept(booking),
        );
      case BookingNextAction.reject:
        return AppButton(
          key: const Key('booking_action_reject'),
          label: 'Reject request',
          icon: Icons.close_outlined,
          variant: AppButtonVariant.outlined,
          isLoading: _engineBusyAction == 'reject',
          onPressed: _busy ? null : () => _onEngineReject(booking),
        );
      case BookingNextAction.cancel:
        return AppButton(
          key: const Key('booking_action_cancel'),
          label: 'Cancel booking',
          icon: Icons.cancel_outlined,
          variant: AppButtonVariant.outlined,
          isLoading: _engineBusyAction == 'cancel',
          onPressed: _busy
              ? null
              : () => _onEngineCancel(booking, worker: worker),
        );
      case BookingNextAction.start:
        return AppButton(
          key: const Key('booking_action_start'),
          label: 'Start work',
          icon: Icons.play_arrow_outlined,
          isLoading: _engineBusyAction == 'start',
          onPressed: _busy ? null : () => _onEngineStart(booking),
        );
      case BookingNextAction.markWorkDone:
        return AppButton(
          key: const Key('booking_action_mark_done'),
          label: 'Mark work done',
          icon: Icons.task_alt_outlined,
          isLoading: _engineBusyAction == 'mark_work_done',
          onPressed: _busy ? null : () => _onEngineMarkDone(booking),
        );
      case BookingNextAction.confirmWork:
        return AppButton(
          key: const Key('booking_action_confirm_work'),
          label: 'Confirm work',
          icon: Icons.verified_outlined,
          isLoading: _engineBusyAction == 'confirm_work',
          onPressed: _busy ? null : () => _onEngineConfirmWork(booking),
        );
      case BookingNextAction.openDispute:
        return AppButton(
          key: const Key('booking_action_open_dispute'),
          label: 'Open dispute',
          icon: Icons.report_problem_outlined,
          variant: AppButtonVariant.outlined,
          isLoading: _engineBusyAction == 'open_dispute',
          onPressed: _busy ? null : () => _onEngineOpenDispute(booking),
        );
    }
  }

  static String _phase3NoActionsHint(WorkBookingModel booking) {
    return switch (booking.status) {
      WorkerBookingStatus.disputed =>
        'Support is reviewing this dispute. Actions are paused until it is '
            'resolved.',
      WorkerBookingStatus.completed =>
        'This booking is complete. No further actions are available.',
      WorkerBookingStatus.cancelled ||
      WorkerBookingStatus.expired ||
      WorkerBookingStatus.rejected =>
        'This booking is closed. No further actions are available.',
      _ => 'No actions are available for your role right now.',
    };
  }

  static String _nextStepGuidance(
    WorkBookingModel booking, {
    required bool customer,
    required bool worker,
  }) {
    return switch (booking.status) {
      WorkerBookingStatus.pending =>
        customer
            ? 'You can cancel this request while it is pending. The '
                  'worker\'s response will appear here.'
            : worker
            ? 'Accept to confirm this job, or reject it with a reason.'
            : 'Waiting for the worker to respond.',
      WorkerBookingStatus.accepted =>
        worker
            ? 'Start the work when you begin. Mark it completed once the '
                  'work is finished.'
            : customer
            ? 'Pull down or tap refresh to see status updates. The worker '
                  'marks the work completed when finished.'
            : 'The worker has accepted this request.',
      WorkerBookingStatus.inProgress =>
        worker
            ? 'Mark the work as completed once it is finished.'
            : customer
            ? 'Work has started. The worker will mark it completed when '
                  'finished.'
            : 'Work is in progress.',
      WorkerBookingStatus.completed =>
        'This booking is closed. The worker records payment receipt '
            'separately in the payment section.',
      WorkerBookingStatus.rejected =>
        'This request is closed. You can find another available worker from '
            'Find Workers.',
      WorkerBookingStatus.cancelled =>
        'This request is closed. You can send a new hire request from Find '
            'Workers.',
      WorkerBookingStatus.pendingAdvance =>
        customer
            ? 'Pay the advance before the hold expires, or cancel the booking.'
            : 'Waiting for the customer to pay the advance.',
      WorkerBookingStatus.awaitingWorker =>
        worker
            ? 'Accept the request before the deadline, or reject it with a reason.'
            : 'The advance is paid. Waiting for the worker to accept.',
      WorkerBookingStatus.confirmed =>
        worker ? 'Start the work when you begin, or open a dispute if needed.' : 'The worker confirmed the booking. You can cancel before work starts.',
      WorkerBookingStatus.workDone =>
        customer
            ? 'Confirm the work is complete, or open a dispute with support.'
            : 'Waiting for the customer to confirm the work is complete.',
      WorkerBookingStatus.balanceDue =>
        customer
            ? 'Pay the remaining balance to complete the booking, or open a dispute.'
            : 'Waiting for the customer to pay the remaining balance.',
      WorkerBookingStatus.expired => 'The booking hold expired. Reserve an available slot again to continue.',
      WorkerBookingStatus.disputed =>
        'Support is reviewing this booking. Payment and completion are paused '
            'until the dispute is resolved.',
      WorkerBookingStatus.unknown =>
        'Pull down or tap refresh to load the latest status.',
    };
  }

  static String _actionsHelp({
    required bool canCancel,
    required bool canAccept,
    required bool canReject,
    required bool canStart,
    required bool canComplete,
  }) {
    if (canAccept || canReject) {
      return 'Review the request and choose one action. These steps cannot '
          'be undone from the app.';
    }
    if (canStart) {
      return 'Start the work when you begin. You can mark it completed later.';
    }
    if (canComplete) {
      return 'Mark the work completed once it is finished. This closes the '
          'booking.';
    }
    if (canCancel) {
      return 'Cancel only if you no longer need this worker. They will stop '
          'seeing this request.';
    }
    return '';
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 18, color: colors.onSurfaceVariant),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(value, style: text.bodyMedium),
            ],
          ),
        ),
      ],
    );
  }
}

class _BookingAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _BookingAppBar({this.onRefresh});

  final VoidCallback? onRefresh;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: const Text('Booking Details'),
      actions: <Widget>[
        if (onRefresh != null)
          IconButton(
            key: const Key('booking_refresh_button'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: onRefresh,
          ),
      ],
    );
  }
}

class _RejectBookingDialog extends StatefulWidget {
  const _RejectBookingDialog();

  @override
  State<_RejectBookingDialog> createState() => _RejectBookingDialogState();
}

class _RejectBookingDialogState extends State<_RejectBookingDialog> {
  final TextEditingController _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final String reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = 'Enter a reason for rejecting this request.');
      return;
    }
    if (reason.length > 500) {
      setState(() => _error = 'Use 500 characters or fewer for the reason.');
      return;
    }
    Navigator.of(context).pop(reason);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reject request?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text('Tell the customer why you cannot take this work.'),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('booking_reject_reason'),
            controller: _reason,
            autofocus: true,
            maxLines: 3,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: 'Reason',
              hintText: 'e.g. Already booked on this date',
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Keep request'),
        ),
        TextButton(
          key: const Key('booking_reject_confirm'),
          onPressed: _submit,
          child: const Text('Reject request'),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 116,
            child: Text(
              label,
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(value, style: text.bodyMedium)),
        ],
      ),
    );
  }
}

class _Phase3AmountRow extends StatelessWidget {
  const _Phase3AmountRow({
    required this.label,
    required this.paise,
    this.valueKey,
  });

  final String label;
  final int paise;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          PriceText(
            paise,
            key: valueKey,
            style: text.titleSmall?.copyWith(color: colors.onSurface),
          ),
        ],
      ),
    );
  }
}

class _Phase3ObligationRow extends StatelessWidget {
  const _Phase3ObligationRow({required this.obligation});

  final BookingObligationModel obligation;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Padding(
      key: Key('booking_obligation_${obligation.purpose.toLowerCase()}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Text(
                  '${obligation.purposeLabel} · ${obligation.statusLabel}',
                  style: text.titleSmall,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              PriceText(obligation.requiredPaise, style: text.titleSmall),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Captured ${Money.formatPaise(obligation.capturedPaise)} · '
            'Refunded ${Money.formatPaise(obligation.netRefundedPaise)}',
            style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _Phase3RefundRow extends StatelessWidget {
  const _Phase3RefundRow({required this.refund});

  final BookingRefundModel refund;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(child: Text(refund.statusLabel, style: text.titleSmall)),
              const SizedBox(width: AppSpacing.sm),
              PriceText(refund.amountPaise, style: text.titleSmall),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            refund.reasonLabel,
            style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            refund.statusDetail,
            key: Key('booking_refund_detail_${refund.id}'),
            style: text.bodySmall,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Recorded ${formatIstDateTime(refund.createdAt)}',
            style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _Phase3AttemptRow extends StatelessWidget {
  const _Phase3AttemptRow({required this.attempt});

  final BookingAttemptModel attempt;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final String purposeLabel = attempt.purpose == 'ADVANCE'
        ? 'Advance'
        : attempt.purpose == 'BALANCE'
        ? 'Balance'
        : attempt.purpose;
    return Padding(
      key: Key('booking_attempt_${attempt.id}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Text(
                  '$purposeLabel · ${attempt.statusLabel}',
                  style: text.titleSmall,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              PriceText(attempt.amountPaise, style: text.titleSmall),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            attempt.provider == 'fake'
                ? 'Test gateway (fake) · ${formatIstDateTime(attempt.createdAt)}'
                : '${attempt.providerLabel} · ${formatIstDateTime(attempt.createdAt)}',
            style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
          if (attempt.provider != 'fake') ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            Text(
              attempt.statusDetail,
              key: Key('booking_attempt_detail_${attempt.id}'),
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _Phase3DisputeCard extends StatelessWidget {
  const _Phase3DisputeCard({required this.dispute});

  final BookingDisputeModel dispute;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final String categoryLabel = DisputeCategory.fromWire(dispute.category)
        .label;
    final String? resolution = dispute.resolution?.trim();
    return Card(
      key: const Key('booking_dispute_card'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Text('Dispute / support', style: text.titleMedium),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  dispute.statusLabel,
                  key: const Key('booking_dispute_status'),
                  style: text.labelLarge?.copyWith(color: colors.error),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            _DetailRow(label: 'Category', value: categoryLabel),
            _DetailRow(label: 'Issue', value: dispute.details),
            _DetailRow(
              label: 'Opened',
              value: formatIstDateTime(dispute.createdAt),
            ),
            if (resolution != null && resolution.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Text('Resolution', style: text.labelLarge),
              const SizedBox(height: AppSpacing.xs),
              Text(
                resolution,
                key: const Key('booking_dispute_resolution'),
                style: text.bodyMedium,
              ),
            ],
            if (dispute.resolvedAt != null) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Resolved ${formatIstDateTime(dispute.resolvedAt!)}',
                style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Phase3TimelineRow extends StatelessWidget {
  const _Phase3TimelineRow({required this.entry});

  final BookingTimelineEntry entry;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final String fromLabel = entry.fromStatus == null
        ? 'Created'
        : WorkerBookingStatus.fromDb(entry.fromStatus).label;
    final String reason = entry.reason?.trim() ?? '';
    final String code = entry.reasonCode?.trim() ?? '';
    return Padding(
      key: Key('booking_timeline_entry_${entry.id}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.history,
              size: 16,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '$fromLabel → ${entry.toStatusLabel}',
                  style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '${entry.actorLabel} · ${formatIstDateTime(entry.createdAt)}',
                  style: text.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (code.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    code.replaceAll('_', ' '),
                    style: text.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                if (reason.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.xs),
                  Text(reason, style: text.bodySmall),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EngineReasonDialog extends StatefulWidget {
  const _EngineReasonDialog({
    required this.title,
    required this.message,
    required this.fieldLabel,
    required this.hintText,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.required,
    required this.minLength,
    required this.fieldKey,
    required this.confirmKey,
  });

  final String title;
  final String message;
  final String fieldLabel;
  final String hintText;
  final String confirmLabel;
  final String cancelLabel;
  final bool required;
  final int minLength;
  final Key fieldKey;
  final Key confirmKey;

  @override
  State<_EngineReasonDialog> createState() => _EngineReasonDialogState();
}

class _EngineReasonDialogState extends State<_EngineReasonDialog> {
  final TextEditingController _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final String reason = _reason.text.trim();
    if (widget.required && reason.isEmpty) {
      setState(() => _error = 'Enter a reason to continue.');
      return;
    }
    if (reason.isNotEmpty && reason.length < widget.minLength) {
      setState(() => _error = 'Enter at least ${widget.minLength} characters.');
      return;
    }
    if (reason.length > 1000) {
      setState(() => _error = 'Use 1000 characters or fewer.');
      return;
    }
    Navigator.of(context).pop(reason);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(widget.message),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: widget.fieldKey,
            controller: _reason,
            autofocus: true,
            maxLines: 3,
            maxLength: 1000,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: widget.fieldLabel,
              hintText: widget.hintText,
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        TextButton(
          key: widget.confirmKey,
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _DisputeDialog extends StatefulWidget {
  const _DisputeDialog();

  @override
  State<_DisputeDialog> createState() => _DisputeDialogState();
}

class _DisputeDialogState extends State<_DisputeDialog> {
  final TextEditingController _details = TextEditingController();
  DisputeCategory _category = DisputeCategory.quality;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  void _submit() {
    final String details = _details.text.trim();
    if (details.length < 5) {
      setState(() => _error = 'Describe the issue (at least 5 characters).');
      return;
    }
    if (details.length > 1000) {
      setState(() => _error = 'Use 1000 characters or fewer.');
      return;
    }
    Navigator.of(context).pop((category: _category, details: details));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Open a dispute?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'Support will review this booking. Payment and work actions '
              'are paused until the dispute is resolved.',
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<DisputeCategory>(
              key: const Key('booking_dispute_category'),
              initialValue: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Category'),
              items: <DropdownMenuItem<DisputeCategory>>[
                for (final DisputeCategory category in DisputeCategory.values)
                  DropdownMenuItem<DisputeCategory>(
                    value: category,
                    child: Text(category.label),
                  ),
              ],
              onChanged: (DisputeCategory? value) {
                if (value == null) return;
                setState(() => _category = value);
              },
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('booking_dispute_details'),
              controller: _details,
              autofocus: true,
              maxLines: 4,
              maxLength: 1000,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                labelText: 'What happened?',
                hintText: 'Describe the issue for support',
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Keep booking'),
        ),
        TextButton(
          key: const Key('booking_dispute_confirm'),
          onPressed: _submit,
          child: const Text('Open dispute'),
        ),
      ],
    );
  }
}

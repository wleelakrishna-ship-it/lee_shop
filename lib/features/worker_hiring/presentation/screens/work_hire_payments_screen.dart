import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/format/money.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/loading_view.dart';
import '../../data/models/work_booking_engine_models.dart';
import '../../data/models/work_booking_list_item.dart';
import '../../data/models/work_booking_model.dart';
import '../../data/repositories/worker_hiring_repository.dart';
import '../../domain/booking_engine_action.dart';
import '../../domain/worker_payment_method.dart';
import '../providers/worker_hiring_providers.dart';
import '../widgets/booking_status_badge.dart';

/// Customer and worker payment tracking for Work Hire bookings.
///
/// Shows the server-authoritative booking totals, latest payment attempt
/// (fake test gateway or Razorpay test mode) and refund status. Any eligible
/// next payment opens checkout; other cards open booking details. All money
/// values are integer paise format via [Money.formatPaise].
class WorkHirePaymentsScreen extends ConsumerWidget {
  const WorkHirePaymentsScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    _invalidatePaymentTracking(ref);
    try {
      await Future.wait<void>(<Future<void>>[
        ref.read(myBookingsProvider.future).then((_) {}),
        ref.read(myWorkRequestsProvider.future).then((_) {}),
      ]);
    } catch (_) {
      // The provider renders the mapped error state with retry.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WorkerHiringRepository? repo = ref.watch(
      workerHiringRepositoryProvider,
    );
    final Widget body;
    if (repo == null) {
      body = const EmptyState(
        key: Key('work_hire_payments_unavailable'),
        icon: Icons.cloud_off_outlined,
        title: 'Work Hire unavailable',
        message: 'Supabase is not configured for this build.',
      );
    } else if (repo.currentUserId == null) {
      body = EmptyState(
        key: const Key('work_hire_payments_sign_in'),
        icon: Icons.login_outlined,
        title: 'Sign in to continue',
        message: 'Sign in to track Work Hire payments and refunds.',
        action: AppButton(
          label: 'Sign in',
          icon: Icons.login,
          expand: false,
          onPressed: () => context.go(AppRoutes.login),
        ),
      );
    } else {
      final AsyncValue<List<WorkBookingListItem>> state = ref.watch(
        workPaymentTrackingProvider,
      );
      body = state.when(
        loading: () => const LoadingView(message: 'Loading payments...'),
        error: (Object error, StackTrace stackTrace) => ErrorView(
          key: const Key('work_hire_payments_error'),
          title: 'Could not load payments',
          message: mapError(error, stackTrace: stackTrace).userMessage,
          onRetry: () => _invalidatePaymentTracking(ref),
        ),
        data: (List<WorkBookingListItem> items) => _PaymentsBody(
          items: items,
          viewerUserId: repo.currentUserId,
          onRefresh: () => _refresh(ref),
        ),
      );
    }

    return Scaffold(
      key: const Key('work_hire_payments_screen'),
      appBar: AppBar(
        title: const Text('Payments & Receipts'),
        actions: <Widget>[
          IconButton(
            key: const Key('work_hire_payments_refresh'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: repo == null ? null : () => _refresh(ref),
          ),
        ],
      ),
      body: body,
    );
  }
}

void _invalidatePaymentTracking(WidgetRef ref) {
  ref.invalidate(myBookingsProvider);
  ref.invalidate(myWorkRequestsProvider);
  ref.invalidate(workPaymentTrackingProvider);
}

class _PaymentsBody extends StatelessWidget {
  const _PaymentsBody({
    required this.items,
    required this.viewerUserId,
    required this.onRefresh,
  });

  final List<WorkBookingListItem> items;
  final String? viewerUserId;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        key: const Key('work_hire_payments_list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        children: <Widget>[
          Card(
            key: const Key('work_hire_payments_test_mode_notice'),
            color: colors.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.science_outlined,
                    color: colors.onSecondaryContainer,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Test mode payments',
                          style: text.titleSmall?.copyWith(
                            color: colors.onSecondaryContainer,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Razorpay test checkout only. The server verifies '
                          'every payment and decides capture; the SDK callback '
                          'alone is never proof. Payouts are disabled.',
                          style: text.bodySmall?.copyWith(
                            color: colors.onSecondaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (items.isEmpty)
            EmptyState(
              key: const Key('work_hire_payments_empty'),
              icon: Icons.receipt_long_outlined,
              title: 'No payments to track',
              message:
                  'Advance, balance, Razorpay test payments and refunds for '
                  'your Work Hire bookings will appear here.',
              action: AppButton(
                key: const Key('work_hire_payments_find_workers'),
                label: 'Find Workers',
                icon: Icons.search,
                expand: false,
                onPressed: () => context.push(AppRoutes.workHireFindWorkers),
              ),
            )
          else ...<Widget>[
            Text('Your booking payments', style: text.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Tap a booking to view details or continue an eligible payment.',
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.md),
            for (final WorkBookingListItem item in items) ...<Widget>[
              _PaymentTrackingCard(
                key: Key('work_hire_payment_card_${item.booking.id}'),
                item: item,
                isCustomer: item.booking.isCustomer(viewerUserId),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
          ],
        ],
      ),
    );
  }
}

class _PaymentTrackingCard extends StatelessWidget {
  const _PaymentTrackingCard({
    super.key,
    required this.item,
    required this.isCustomer,
  });

  final WorkBookingListItem item;
  final bool isCustomer;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final WorkBookingModel booking = item.booking;
    final bool isPhase3 = booking.isPhase3;
    final BookingNextAction? paymentAction = isPhase3
        ? booking.pendingPaymentAction
        : null;
    final String roleLabel = isCustomer
        ? 'You hired ${booking.workerName}'
        : 'You are working for ${booking.customerName}';
    final String title = booking.serviceTitle.trim().isNotEmpty
        ? booking.serviceTitle.trim()
        : (isCustomer ? booking.workerName : booking.customerName);
    final String moneyLine = _moneyLine(booking);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            onTap: () =>
                context.push(AppRoutes.workHireBookingDetailPath(booking.id)),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                paymentAction == null ? AppSpacing.md : AppSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleMedium,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              roleLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      BookingStatusBadge(status: booking.status),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _InfoLine(icon: Icons.payments_outlined, text: moneyLine),
                  if (isPhase3) ...<Widget>[
                    const SizedBox(height: AppSpacing.xs),
                    ..._phase3PaymentLines(context, booking),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      Text(
                        'View booking',
                        style: text.labelLarge?.copyWith(color: colors.primary),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: colors.primary,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (paymentAction != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.md,
              ),
              child: Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  key: Key('work_hire_payment_pay_${booking.id}'),
                  onPressed: () => context.push(
                    AppRoutes.workHireAdvanceCheckoutPath(
                      booking.id,
                      purpose: paymentAction == BookingNextAction.payBalance
                          ? 'balance'
                          : 'advance',
                    ),
                  ),
                  icon: const Icon(Icons.lock_outline, size: 18),
                  label: Text(
                    paymentAction == BookingNextAction.payBalance
                        ? 'Pay balance'
                        : 'Pay advance',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _moneyLine(WorkBookingModel booking) {
    if (!booking.isPhase3) {
      final payment = item.payment;
      if (payment == null) return 'Payment details unavailable';
      return '${Money.formatPaise(payment.amountPaise)} · '
          '${_methodLabel(payment.paymentMethod)} · ${payment.status.label}';
    }
    final String balance = booking.balanceAmountPaise > 0
        ? ' · ${Money.formatPaise(booking.balanceAmountPaise)} balance'
        : '';
    return '${Money.formatPaise(booking.totalAmountPaise)} total · '
        '${Money.formatPaise(booking.advanceAmountPaise)} advance$balance';
  }

  List<Widget> _phase3PaymentLines(
    BuildContext context,
    WorkBookingModel booking,
  ) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final BookingAttemptModel? attempt = booking.latestAttempt;
    final BookingRefundModel? refund = booking.latestRefund;
    final TextStyle? detailStyle = text.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return <Widget>[
      if (attempt == null)
        _InfoLine(
          key: Key('work_hire_payment_attempt_${booking.id}'),
          icon: Icons.hourglass_empty_outlined,
          text: 'No payment attempts yet.',
        )
      else ...<Widget>[
        _InfoLine(
          key: Key('work_hire_payment_attempt_${booking.id}'),
          icon: Icons.receipt_long_outlined,
          text:
              'Latest payment: ${attempt.purposeLabel} '
              '${Money.formatPaise(attempt.amountPaise)} · '
              '${attempt.statusLabel} (${attempt.providerLabel})',
        ),
        Padding(
          padding: const EdgeInsets.only(left: 24, top: 2),
          child: Text(attempt.statusDetail, style: detailStyle),
        ),
      ],
      if (refund != null) ...<Widget>[
        const SizedBox(height: AppSpacing.xs),
        _InfoLine(
          key: Key('work_hire_payment_refund_${booking.id}'),
          icon: Icons.currency_exchange_outlined,
          text:
              'Refund: ${Money.formatPaise(refund.amountPaise)} · '
              '${refund.statusLabel}',
        ),
        Padding(
          padding: const EdgeInsets.only(left: 24, top: 2),
          child: Text(refund.statusDetail, style: detailStyle),
        ),
      ],
    ];
  }

  static String _methodLabel(WorkerPaymentMethod method) => switch (method) {
    WorkerPaymentMethod.cash => 'Cash',
    WorkerPaymentMethod.upi => 'UPI',
    WorkerPaymentMethod.unknown => 'Unknown method',
  };
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 18, color: colors.onSurfaceVariant),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

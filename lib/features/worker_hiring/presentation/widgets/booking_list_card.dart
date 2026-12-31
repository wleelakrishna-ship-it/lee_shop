import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/app_spacing.dart';
import '../../../../core/format/money.dart';
import '../../data/models/work_booking_engine_models.dart';
import '../../data/models/work_booking_list_item.dart';
import '../../domain/booking_engine_action.dart';
import '../../domain/booking_time.dart';
import '../../domain/worker_payment_method.dart';
import '../../domain/worker_payment_status.dart';
import 'booking_status_badge.dart';

/// Summary card for one booking in My Bookings / My Work Requests lists.
///
/// The server decides what each participant may see; this widget only renders
/// the loaded booking and payment snapshot.
class BookingListCard extends StatelessWidget {
  const BookingListCard({
    super.key,
    required this.item,
    required this.showCustomerName,
    required this.onTap,
  });

  final WorkBookingListItem item;

  /// Customer-facing lists highlight the worker; worker-facing lists
  /// highlight the customer who sent the request.
  final bool showCustomerName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final booking = item.booking;
    final payment = item.payment;
    final String title = showCustomerName
        ? booking.customerName
        : booking.workerName;
    final String subtitle = showCustomerName
        ? 'Requested by ${booking.customerName}'
        : booking.workerPrimarySkill;
    final String date = DateFormat('d MMM yyyy').format(booking.workDate);
    final String duration =
        '${booking.numberOfDays} '
        '${booking.numberOfDays == 1 ? 'day' : 'days'}';
    final bool isPhase3 = booking.isPhase3;
    final BookingAttemptModel? latestAttempt = booking.latestAttempt;
    final BookingRefundModel? latestRefund = booking.latestRefund;
    final String phase3SlotText =
        isPhase3 && booking.startsAt != null && booking.endsAt != null
        ? formatIstRange(booking.startsAt!, booking.endsAt!)
        : '$date · $duration';
    final String phase3Locality = booking.locality.trim().isNotEmpty
        ? booking.locality.trim()
        : booking.workLocation;
    final String phase3Duration = booking.durationMinutes != null
        ? ' · ${booking.durationMinutes} min'
        : '';
    final String phase3NextActions = booking.nextActions
        .map((BookingNextAction action) => action.label)
        .join(' · ');
    final String phase3Price =
        '${Money.formatPaise(booking.totalAmountPaise)} total · '
        '${Money.formatPaise(booking.advanceAmountPaise)} advance'
        '${booking.balanceAmountPaise > 0 ? ' · ${Money.formatPaise(booking.balanceAmountPaise)} balance' : ''}';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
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
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodyMedium?.copyWith(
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
              if (isPhase3) ...<Widget>[
                if (booking.serviceTitle.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: _BookingInfoLine(
                      icon: Icons.miscellaneous_services_outlined,
                      text: booking.serviceTitle.trim(),
                    ),
                  ),
                _BookingInfoLine(
                  icon: Icons.event_outlined,
                  text: '$phase3SlotText$phase3Duration',
                ),
              ] else
                _BookingInfoLine(
                  icon: Icons.event_outlined,
                  text: '$date · $duration',
                ),
              const SizedBox(height: AppSpacing.xs),
              _BookingInfoLine(
                icon: Icons.location_on_outlined,
                text: isPhase3 ? phase3Locality : booking.workLocation,
              ),
              const SizedBox(height: AppSpacing.md),
              if (isPhase3) ...<Widget>[
                _BookingInfoLine(
                  icon: Icons.payments_outlined,
                  text: phase3Price,
                ),
                if (latestAttempt != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.xs),
                  _BookingInfoLine(
                    key: Key('booking_card_payment_${booking.id}'),
                    icon: Icons.receipt_long_outlined,
                    text:
                        'Latest payment: '
                        '${Money.formatPaise(latestAttempt.amountPaise)} '
                        '(${latestAttempt.purposeLabel}) — '
                        '${latestAttempt.statusLabel}',
                  ),
                ],
                if (latestRefund != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.xs),
                  _BookingInfoLine(
                    key: Key('booking_card_refund_${booking.id}'),
                    icon: Icons.currency_exchange_outlined,
                    text:
                        'Refund: '
                        '${Money.formatPaise(latestRefund.amountPaise)} — '
                        '${latestRefund.statusLabel}',
                  ),
                ],
                if (phase3NextActions.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.xs),
                  _BookingInfoLine(
                    icon: Icons.arrow_forward_outlined,
                    text: 'Next: $phase3NextActions',
                  ),
                ],
              ] else if (payment == null)
                Text(
                  'Payment details unavailable',
                  style: text.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                )
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      payment.status == WorkerPaymentStatus.received
                          ? Icons.check_circle_outline
                          : Icons.payments_outlined,
                      size: 16,
                      color: payment.status == WorkerPaymentStatus.received
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        '${Money.formatPaise(payment.amountPaise)} · '
                        '${_methodLabel(payment.paymentMethod)} · '
                        '${payment.status.label}',
                        style: text.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  Text(
                    'View details',
                    style: text.labelLarge?.copyWith(color: colors.primary),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(Icons.chevron_right, size: 18, color: colors.primary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _methodLabel(WorkerPaymentMethod method) => switch (method) {
    WorkerPaymentMethod.cash => 'Cash',
    WorkerPaymentMethod.upi => 'UPI',
    WorkerPaymentMethod.unknown => 'Unknown method',
  };
}

class _BookingInfoLine extends StatelessWidget {
  const _BookingInfoLine({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 16, color: colors.onSurfaceVariant),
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

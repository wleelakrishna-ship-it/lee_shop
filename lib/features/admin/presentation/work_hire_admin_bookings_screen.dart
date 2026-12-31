import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../worker_hiring/data/models/work_admin_models.dart';
import '../../worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'work_hire_admin_booking_detail_screen.dart';
import 'work_hire_admin_common.dart';

/// Permission-gated Work Hire booking support list (`booking.support`).
class WorkHireAdminBookingsScreen extends ConsumerStatefulWidget {
  const WorkHireAdminBookingsScreen({super.key});

  @override
  ConsumerState<WorkHireAdminBookingsScreen> createState() =>
      _WorkHireAdminBookingsScreenState();
}

class _WorkHireAdminBookingsScreenState
    extends ConsumerState<WorkHireAdminBookingsScreen> {
  final TextEditingController _query = TextEditingController();
  String _status = '';
  String _submittedQuery = '';

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search() {
    setState(() {
      _submittedQuery = _query.text.trim();
    });
  }

  @override
  Widget build(BuildContext context) {
    final AdminBookingsQuery query = (
      status: _status.isEmpty ? null : _status,
      query: _submittedQuery.isEmpty ? null : _submittedQuery,
    );
    final AsyncValue<AdminBookingListResult> state = ref.watch(
      adminBookingsProvider(query),
    );

    return Scaffold(
      key: const Key('admin_bookings_screen'),
      appBar: AppBar(
        title: const Text('Work Hire Bookings'),
        actions: <Widget>[
          IconButton(
            key: const Key('admin_bookings_refresh'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(adminBookingsProvider),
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
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const Key('admin_bookings_query'),
                    controller: _query,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: const InputDecoration(
                      labelText: 'Search booking, customer, worker or service',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                FilledButton(
                  key: const Key('admin_bookings_search'),
                  onPressed: _search,
                  child: const Text('Search'),
                ),
              ],
            ),
          ),
          AdminFilterChips(
            keyPrefix: 'admin_bookings_status',
            selected: _status,
            onSelected: (String value) => setState(() => _status = value),
            options: const <({String value, String label})>[
              (value: '', label: 'All'),
              (value: 'PENDING', label: 'Pending'),
              (value: 'AWAITING_WORKER', label: 'Awaiting worker'),
              (value: 'CONFIRMED', label: 'Confirmed'),
              (value: 'IN_PROGRESS', label: 'In progress'),
              (value: 'WORK_DONE', label: 'Work done'),
              (value: 'BALANCE_DUE', label: 'Balance due'),
              (value: 'COMPLETED', label: 'Completed'),
              (value: 'DISPUTED', label: 'Disputed'),
              (value: 'CANCELLED', label: 'Cancelled'),
            ],
          ),
          Expanded(
            child: state.when(
              loading: () => const LoadingView(message: 'Loading bookings...'),
              error: (Object error, StackTrace stackTrace) => ErrorView(
                key: const Key('admin_bookings_error'),
                title: 'Could not load bookings',
                message: mapError(error, stackTrace: stackTrace).userMessage,
                onRetry: () => ref.invalidate(adminBookingsProvider(query)),
              ),
              data: (AdminBookingListResult result) {
                if (result.items.isEmpty) {
                  return const EmptyState(
                    key: Key('admin_bookings_empty'),
                    icon: Icons.work_off_outlined,
                    title: 'No bookings found',
                    message: 'Try changing the status filter or search.',
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(adminBookingsProvider(query));
                    try {
                      await ref.read(adminBookingsProvider(query).future);
                    } catch (_) {
                      // Error state is rendered by the provider.
                    }
                  },
                  child: ListView.separated(
                    key: const Key('admin_bookings_list'),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    itemCount: result.items.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (BuildContext context, int index) {
                      final AdminBookingListItem booking = result.items[index];
                      return _BookingCard(
                        booking: booking,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => WorkHireAdminBookingDetailScreen(
                              bookingId: booking.id,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _BookingCard extends StatelessWidget {
  const _BookingCard({required this.booking, required this.onTap});

  final AdminBookingListItem booking;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Card(
      key: Key('admin_booking_row_${booking.id}'),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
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
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium,
                    ),
                  ),
                  AdminStatusChip(label: booking.status),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Booking ${booking.id}',
                style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Customer: ${booking.customerName}  •  '
                'Worker: ${booking.workerName}'
                '${booking.workerPrimarySkill.isEmpty ? '' : ' (${booking.workerPrimarySkill})'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${formatAdminPaise(booking.totalPaise)} ${booking.currency}'
                '  •  Work date ${booking.workDate == null ? 'not set' : formatAdminDate(booking.workDate!)}'
                '  •  ${booking.numberOfDays} day(s)',
                style: text.bodySmall,
              ),
              if (booking.disputed ||
                  booking.reconciliationRequired ||
                  booking.refundPending) ...<Widget>[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: <Widget>[
                    if (booking.disputed)
                      AdminStatusChip(
                        label: 'Dispute open',
                        color: colors.error,
                      ),
                    if (booking.reconciliationRequired)
                      const AdminStatusChip(
                        label: 'Reconciliation',
                        color: Colors.orange,
                      ),
                    if (booking.refundPending)
                      const AdminStatusChip(label: 'Refund pending'),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

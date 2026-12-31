import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/loading_view.dart';
import '../../data/models/worker_slot_model.dart';
import '../../data/repositories/worker_hiring_repository.dart';
import '../../domain/worker_slot_input.dart';
import '../providers/worker_hiring_providers.dart';

/// Signed-in worker's future availability schedule.
///
/// Only future, unreserved slots can be deactivated. Reserved slots are shown
/// with their state and cannot be edited; schedule fields are immutable and
/// ownership/state guards live in database triggers and RLS.
class WorkerAvailabilityScreen extends ConsumerStatefulWidget {
  const WorkerAvailabilityScreen({super.key});

  @override
  ConsumerState<WorkerAvailabilityScreen> createState() =>
      _WorkerAvailabilityScreenState();
}

class _WorkerAvailabilityScreenState
    extends ConsumerState<WorkerAvailabilityScreen> {
  String? _actionError;

  static String _dateLabel(DateTime utc) =>
      DateFormat('EEE, d MMM yyyy').format(utc.toLocal());

  static String _timeLabel(DateTime utc) =>
      DateFormat('h:mm a').format(utc.toLocal());

  static String _rangeLabel(DateTime start, DateTime end) =>
      '${_dateLabel(start)} • ${_timeLabel(start)} – ${_timeLabel(end)}';

  static String _inputDate(DateTime date) {
    return DateFormat('d MMM yyyy').format(date);
  }

  Future<void> _addSlot() async {
    final DateTime now = DateTime.now();
    DateTime selectedDate = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 1));
    TimeOfDay startTime = const TimeOfDay(hour: 9, minute: 0);
    TimeOfDay endTime = const TimeOfDay(hour: 10, minute: 0);
    String? formError;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (BuildContext dialogContext, StateSetter setDialogState) {
            Future<void> save() async {
              if (saving) return;
              final DateTime startsAt = DateTime(
                selectedDate.year,
                selectedDate.month,
                selectedDate.day,
                startTime.hour,
                startTime.minute,
              );
              final DateTime endsAt = DateTime(
                selectedDate.year,
                selectedDate.month,
                selectedDate.day,
                endTime.hour,
                endTime.minute,
              );
              final String? futureError = WorkerSlotInput.validateFuture(
                startsAt.toUtc(),
              );
              final String? rangeError = WorkerSlotInput.validateRange(
                startsAt.toUtc(),
                endsAt.toUtc(),
              );
              final String? validation = futureError ?? rangeError;
              if (validation != null) {
                setDialogState(() => formError = validation);
                return;
              }
              setDialogState(() {
                saving = true;
                formError = null;
              });
              final WorkerSlotModel? created = await ref
                  .read(workerSlotControllerProvider.notifier)
                  .create(
                    WorkerSlotInput(
                      startsAt: startsAt.toUtc(),
                      endsAt: endsAt.toUtc(),
                    ),
                  );
              if (!dialogContext.mounted) return;
              if (created != null) {
                Navigator.of(dialogContext).pop();
                return;
              }
              final Object? error = ref
                  .read(workerSlotControllerProvider)
                  .error;
              setDialogState(() {
                saving = false;
                formError = error == null
                    ? 'Something went wrong. Please try again.'
                    : mapError(error).userMessage;
              });
            }

            Future<void> pickDate() async {
              if (saving) return;
              final DateTime today = DateTime(now.year, now.month, now.day);
              final DateTime? picked = await showDatePicker(
                context: dialogContext,
                initialDate: selectedDate,
                firstDate: today,
                lastDate: today.add(const Duration(days: 365)),
                helpText: 'Select slot date',
              );
              if (picked == null || !dialogContext.mounted) return;
              setDialogState(() {
                selectedDate = DateTime(picked.year, picked.month, picked.day);
                formError = null;
              });
            }

            Future<void> pickTime({required bool isStart}) async {
              if (saving) return;
              final TimeOfDay? picked = await showTimePicker(
                context: dialogContext,
                initialTime: isStart ? startTime : endTime,
                helpText: isStart ? 'Select start time' : 'Select end time',
              );
              if (picked == null || !dialogContext.mounted) return;
              setDialogState(() {
                if (isStart) {
                  startTime = picked;
                } else {
                  endTime = picked;
                }
                formError = null;
              });
            }

            return AlertDialog(
              title: const Text('Add availability slot'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      'Customers can request this time once your profile is '
                      'approved. Choose a future time, 15 minutes to 12 hours.',
                      style: Theme.of(dialogContext).textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    OutlinedButton.icon(
                      key: const Key('worker_slot_date'),
                      onPressed: saving ? null : pickDate,
                      icon: const Icon(Icons.calendar_today_outlined),
                      label: Text('Date: ${_inputDate(selectedDate)}'),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('worker_slot_start_time'),
                            onPressed: saving
                                ? null
                                : () => pickTime(isStart: true),
                            icon: const Icon(Icons.schedule_outlined),
                            label: Text(
                              'Start: ${startTime.format(dialogContext)}',
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('worker_slot_end_time'),
                            onPressed: saving
                                ? null
                                : () => pickTime(isStart: false),
                            icon: const Icon(Icons.schedule_outlined),
                            label: Text(
                              'End: ${endTime.format(dialogContext)}',
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (formError != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        formError!,
                        key: const Key('worker_slot_form_error'),
                        style: Theme.of(dialogContext).textTheme.bodyMedium
                            ?.copyWith(
                              color: Theme.of(dialogContext).colorScheme.error,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: saving
                      ? null
                      : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  key: const Key('worker_slot_save'),
                  onPressed: saving ? null : save,
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Add slot'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _deactivate(WorkerSlotModel slot) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Deactivate this slot?'),
        content: Text(
          '${_rangeLabel(slot.startsAt, slot.endsAt)} will no longer be '
          'offered to customers.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('worker_slot_confirm_deactivate'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _actionError = null);
    final WorkerSlotModel? updated = await ref
        .read(workerSlotControllerProvider.notifier)
        .deactivate(slot.id);
    if (!mounted) return;
    if (updated == null) {
      final Object? error = ref.read(workerSlotControllerProvider).error;
      final String message = error == null
          ? 'Something went wrong. Please try again.'
          : mapError(error).userMessage;
      setState(() => _actionError = message);
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Slot deactivated.')));
  }

  @override
  Widget build(BuildContext context) {
    final WorkerHiringRepository? repo = ref.watch(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      return const Scaffold(
        appBar: _AvailabilityAppBar(),
        body: EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Work Hire unavailable',
          message: 'Supabase is not configured for this build.',
        ),
      );
    }
    if (repo.currentUserId == null) {
      return Scaffold(
        appBar: const _AvailabilityAppBar(),
        body: EmptyState(
          icon: Icons.login_outlined,
          title: 'Sign in to continue',
          message: 'Sign in to manage your availability.',
          action: AppButton(
            label: 'Sign in',
            icon: Icons.login,
            expand: false,
            onPressed: () => context.go(AppRoutes.login),
          ),
        ),
      );
    }

    final AsyncValue<List<WorkerSlotModel>> slotsState = ref.watch(
      myWorkerSlotsProvider,
    );
    final DateTime nowUtc = DateTime.now().toUtc();

    return Scaffold(
      appBar: _AvailabilityAppBar(
        onRefresh: () => ref.invalidate(myWorkerSlotsProvider),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('worker_slot_add_button'),
        onPressed: _addSlot,
        icon: const Icon(Icons.add),
        label: const Text('Add slot'),
      ),
      body: slotsState.when(
        loading: () => const LoadingView(message: 'Loading availability...'),
        error: (Object error, StackTrace stackTrace) => ErrorView(
          key: const Key('worker_slots_error'),
          title: 'Could not load availability',
          message: mapError(error, stackTrace: stackTrace).userMessage,
          onRetry: () => ref.invalidate(myWorkerSlotsProvider),
        ),
        data: (List<WorkerSlotModel> slots) {
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(myWorkerSlotsProvider);
              try {
                await ref.read(myWorkerSlotsProvider.future);
              } catch (_) {
                // Error is rendered by the provider's AsyncValue.
              }
            },
            child: ListView(
              key: const Key('worker_slots_list'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                96,
              ),
              children: <Widget>[
                Text(
                  'Add future times customers can request. Reserved slots '
                  'cannot be deactivated.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                if (_actionError != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _actionError!,
                    key: const Key('worker_slots_action_error'),
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: Theme.of(context).colorScheme.error),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                if (slots.isEmpty)
                  EmptyState(
                    key: const Key('worker_slots_empty'),
                    icon: Icons.event_available_outlined,
                    title: 'No availability slots yet',
                    message:
                        'Add a future slot so customers can pick a time to '
                        'book you.',
                    action: AppButton(
                      key: const Key('worker_slots_empty_add'),
                      label: 'Add your first slot',
                      icon: Icons.add,
                      expand: false,
                      onPressed: _addSlot,
                    ),
                  )
                else
                  for (final WorkerSlotModel slot in slots) ...<Widget>[
                    _SlotCard(
                      key: Key('worker_slot_row_${slot.id}'),
                      slot: slot,
                      nowUtc: nowUtc,
                      onDeactivate: () => _deactivate(slot),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _AvailabilityAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  const _AvailabilityAppBar({this.onRefresh});

  final VoidCallback? onRefresh;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: const Text('My Availability'),
      actions: <Widget>[
        if (onRefresh != null)
          IconButton(
            key: const Key('worker_slots_refresh_button'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: onRefresh,
          ),
      ],
    );
  }
}

class _SlotCard extends StatelessWidget {
  const _SlotCard({
    super.key,
    required this.slot,
    required this.nowUtc,
    required this.onDeactivate,
  });

  final WorkerSlotModel slot;
  final DateTime nowUtc;
  final VoidCallback onDeactivate;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool isPast = !slot.startsAt.isAfter(nowUtc);
    final String state = !slot.active
        ? 'Inactive'
        : slot.isReserved
        ? 'Reserved'
        : isPast
        ? 'Past'
        : 'Available';
    final bool canDeactivate = slot.active && !slot.isReserved && !isPast;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    _WorkerAvailabilityScreenState._dateLabel(slot.startsAt),
                    style: text.titleMedium,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Chip(
                  label: Text(state),
                  visualDensity: VisualDensity.compact,
                  backgroundColor: slot.active && !slot.isReserved && !isPast
                      ? colors.primaryContainer
                      : colors.surfaceContainerHighest,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${_WorkerAvailabilityScreenState._timeLabel(slot.startsAt)} – '
              '${_WorkerAvailabilityScreenState._timeLabel(slot.endsAt)}',
              style: text.bodyLarge,
            ),
            if (canDeactivate) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: Key('worker_slot_deactivate_${slot.id}'),
                  onPressed: onDeactivate,
                  child: const Text('Deactivate'),
                ),
              ),
            ] else if (slot.active) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Text(
                slot.isReserved
                    ? 'A customer has reserved this slot.'
                    : 'Past slots cannot be changed.',
                style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

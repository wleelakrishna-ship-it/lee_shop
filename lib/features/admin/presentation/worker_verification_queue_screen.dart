import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/format/money.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../worker_hiring/data/models/worker_profile_model.dart';
import '../../worker_hiring/domain/worker_profile_input.dart';
import '../../worker_hiring/presentation/providers/worker_hiring_providers.dart';
import '../../worker_hiring/presentation/widgets/worker_status_badge.dart';

/// Admin verification queue for `public.worker_profiles`.
///
/// Approves or rejects pending worker profiles and suspends approved workers.
/// All writes go through RLS (`public.is_admin()`) plus the
/// `work_hire_worker_profiles_guard_update` trigger, which stamps review
/// metadata and blocks non-admin status changes.
class WorkerVerificationQueueScreen extends ConsumerStatefulWidget {
  const WorkerVerificationQueueScreen({super.key});

  @override
  ConsumerState<WorkerVerificationQueueScreen> createState() =>
      _WorkerVerificationQueueScreenState();
}

class _WorkerVerificationQueueScreenState
    extends ConsumerState<WorkerVerificationQueueScreen> {
  bool _busy = false;

  Future<void> _openDialog(WorkerProfileModel worker) async {
    if (_busy) return;
    final String? photoUrl = worker.profilePhotoPath == null
        ? null
        : ref
              .read(workerHiringRepositoryProvider)
              ?.getPublicPhotoUrl(worker.profilePhotoPath!);
    final _ModerationResult? result = await showDialog<_ModerationResult>(
      context: context,
      builder: (_) => _ModerationDialog(worker: worker, photoUrl: photoUrl),
    );
    if (result == null || !mounted) return;
    await _moderate(worker, result);
  }

  Future<void> _moderate(
    WorkerProfileModel worker,
    _ModerationResult result,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(workerHiringRepositoryProvider);
      if (repo == null) {
        throw const UnexpectedException(cause: 'Supabase is not configured.');
      }
      await repo.setWorkerStatus(
        workerId: worker.id,
        action: result.action,
        reason: result.reason,
      );
      if (!mounted) return;
      ref.invalidate(pendingApplicationsProvider);
      ref.invalidate(approvedWorkersProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${worker.fullName}: ${_actionPastTense(result.action)}',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapError(error).userMessage)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _actionPastTense(WorkerAdminAction action) => switch (action) {
    WorkerAdminAction.approve => 'approved',
    WorkerAdminAction.reject => 'rejected',
    WorkerAdminAction.suspend => 'suspended',
  };

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Worker verification'),
          actions: <Widget>[
            IconButton(
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh),
              onPressed: () {
                ref.invalidate(pendingApplicationsProvider);
                ref.invalidate(approvedWorkersProvider);
              },
            ),
          ],
          bottom: const TabBar(
            tabs: <Widget>[
              Tab(text: 'Pending'),
              Tab(text: 'Approved'),
            ],
          ),
        ),
        body: _busy
            ? const Stack(
                children: <Widget>[
                  Opacity(opacity: 0.5, child: SizedBox.expand()),
                  Center(child: CircularProgressIndicator()),
                ],
              )
            : TabBarView(
                children: <Widget>[
                  _WorkerList(
                    provider: pendingApplicationsProvider,
                    emptyTitle: 'No pending profiles',
                    emptyMessage:
                        'New worker profiles will appear here for review.',
                    onOpen: _openDialog,
                  ),
                  _WorkerList(
                    provider: approvedWorkersProvider,
                    emptyTitle: 'No approved workers',
                    emptyMessage:
                        'Approved workers appear here and can be suspended.',
                    onOpen: _openDialog,
                  ),
                ],
              ),
      ),
    );
  }
}

class _WorkerList extends ConsumerWidget {
  const _WorkerList({
    required this.provider,
    required this.emptyTitle,
    required this.emptyMessage,
    required this.onOpen,
  });

  final FutureProvider<List<WorkerProfileModel>> provider;
  final String emptyTitle;
  final String emptyMessage;
  final ValueChanged<WorkerProfileModel> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<WorkerProfileModel>> state = ref.watch(provider);
    return state.when(
      loading: () => const LoadingView(),
      error: (Object error, _) => ErrorView(
        message: mapError(error).userMessage,
        onRetry: () => ref.invalidate(provider),
      ),
      data: (List<WorkerProfileModel> workers) {
        if (workers.isEmpty) {
          return EmptyState(
            icon: Icons.how_to_reg_outlined,
            title: emptyTitle,
            message: emptyMessage,
          );
        }
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(provider);
            await ref.read(provider.future);
          },
          child: ListView.separated(
            padding: const EdgeInsets.all(AppSpacing.md),
            itemCount: workers.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
            itemBuilder: (BuildContext context, int index) {
              final WorkerProfileModel worker = workers[index];
              return Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(AppSpacing.md),
                  onTap: () => onOpen(worker),
                  title: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          worker.fullName,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      WorkerStatusBadge(status: worker.status),
                    ],
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          worker.workLocation,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${worker.primarySkill} - '
                          '${Money.formatPaise(worker.expectedDailySalaryPaise)}/day'
                          '${worker.isAvailable ? '' : ' - Unavailable'}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _ModerationResult {
  const _ModerationResult(this.action, {this.reason});

  final WorkerAdminAction action;
  final String? reason;
}

class _ModerationDialog extends StatefulWidget {
  const _ModerationDialog({required this.worker, this.photoUrl});

  final WorkerProfileModel worker;
  final String? photoUrl;

  @override
  State<_ModerationDialog> createState() => _ModerationDialogState();
}

class _ModerationDialogState extends State<_ModerationDialog> {
  final TextEditingController _reason = TextEditingController();
  WorkerAdminAction? _pendingAction;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _request(WorkerAdminAction action) {
    if (action == WorkerAdminAction.approve) {
      Navigator.of(context)
          .pop(const _ModerationResult(WorkerAdminAction.approve));
      return;
    }
    setState(() {
      _pendingAction = action;
      _error = null;
    });
  }

  void _confirmWithReason() {
    final String reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = 'Add a short reason for the worker.');
      return;
    }
    if (reason.length > 500) {
      setState(() => _error = 'Use 500 characters or fewer.');
      return;
    }
    Navigator.of(context)
        .pop(_ModerationResult(_pendingAction!, reason: reason));
  }

  @override
  Widget build(BuildContext context) {
    final WorkerProfileModel worker = widget.worker;
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool isApproved = worker.status.isPublic;
    final WorkerAdminAction? pending = _pendingAction;
    final String lastReason = worker.statusReason?.trim() ?? '';
    final int? experience = worker.yearsExperience;

    return AlertDialog(
      title: Text(worker.fullName),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  WorkerStatusBadge(status: worker.status),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Added ${_formatDate(worker.createdAt)}',
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall,
                    ),
                  ),
                ],
              ),
              if (widget.photoUrl != null) ...<Widget>[
                const SizedBox(height: AppSpacing.md),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    height: 140,
                    width: double.infinity,
                    child: Image.network(
                      widget.photoUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        color: colors.surfaceContainerHighest,
                        child: const Center(
                          child: Icon(Icons.broken_image_outlined, size: 36),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              _Line(label: 'Mobile', value: worker.mobileNumber),
              _Line(label: 'Primary skill', value: worker.primarySkill),
              if (worker.workingType != null)
                _Line(label: 'Working type', value: worker.workingType!),
              if (worker.additionalSkills.isNotEmpty)
                _Line(
                  label: 'Other skills',
                  value: worker.additionalSkills.join(', '),
                ),
              _Line(
                label: 'Daily salary',
                value:
                    '${Money.formatPaise(worker.expectedDailySalaryPaise)} / day',
              ),
              _Line(label: 'Location', value: worker.workLocation),
              _Line(
                label: 'Experience',
                value: experience == null
                    ? 'Not specified'
                    : '$experience years',
              ),
              _Line(
                label: 'Available',
                value: worker.isAvailable ? 'Yes' : 'No',
              ),
              _Line(label: 'Description', value: worker.description),
              if (lastReason.isNotEmpty)
                _Line(label: 'Last reason', value: lastReason),
              const SizedBox(height: AppSpacing.lg),
              if (pending != null) ...<Widget>[
                Text(
                  pending == WorkerAdminAction.reject
                      ? 'Reason for rejection (shown to the worker)'
                      : 'Reason for suspension (shown to the worker)',
                  style: text.labelLarge,
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  key: const Key('moderation_reason'),
                  controller: _reason,
                  maxLines: 2,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    hintText: 'e.g. Please add a clearer profile photo',
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Text(_error!, style: TextStyle(color: colors.error)),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    TextButton(
                      onPressed: () => setState(() {
                        _pendingAction = null;
                        _error = null;
                      }),
                      child: const Text('Back'),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    FilledButton(
                      key: const Key('moderation_confirm'),
                      onPressed: _confirmWithReason,
                      child: Text(
                        pending == WorkerAdminAction.reject
                            ? 'Confirm rejection'
                            : 'Confirm suspension',
                      ),
                    ),
                  ],
                ),
              ] else ...<Widget>[
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  alignment: WrapAlignment.end,
                  children: isApproved
                      ? <Widget>[
                          OutlinedButton.icon(
                            key: const Key('moderation_suspend'),
                            onPressed: () =>
                                _request(WorkerAdminAction.suspend),
                            icon: const Icon(Icons.block_outlined),
                            label: const Text('Suspend'),
                          ),
                        ]
                      : <Widget>[
                          OutlinedButton.icon(
                            key: const Key('moderation_reject'),
                            onPressed: () => _request(WorkerAdminAction.reject),
                            icon: const Icon(Icons.close),
                            label: const Text('Reject'),
                          ),
                          FilledButton.icon(
                            key: const Key('moderation_approve'),
                            onPressed: () =>
                                _request(WorkerAdminAction.approve),
                            icon: const Icon(Icons.verified_outlined),
                            label: const Text('Approve'),
                          ),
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

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: text.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Text(value, style: text.bodyMedium)),
        ],
      ),
    );
  }
}

String _formatDate(DateTime utc) {
  final DateTime local = utc.toLocal();
  final String day = local.day.toString().padLeft(2, '0');
  final String month = local.month.toString().padLeft(2, '0');
  final String hour = local.hour.toString().padLeft(2, '0');
  final String minute = local.minute.toString().padLeft(2, '0');
  return '$day/$month/${local.year} $hour:$minute';
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../worker_hiring/data/models/work_admin_models.dart';
import '../../worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'work_hire_admin_common.dart';

/// Append-only, redacted Work Hire admin audit log (`audit.read`).
class WorkHireAdminAuditLogScreen extends ConsumerStatefulWidget {
  const WorkHireAdminAuditLogScreen({super.key});

  @override
  ConsumerState<WorkHireAdminAuditLogScreen> createState() =>
      _WorkHireAdminAuditLogScreenState();
}

class _WorkHireAdminAuditLogScreenState
    extends ConsumerState<WorkHireAdminAuditLogScreen> {
  final List<AdminAuditLogEntry> _older = <AdminAuditLogEntry>[];
  int? _firstPageTopId;
  int? _nextBeforeId;
  bool _hasMore = false;
  bool _loadingMore = false;
  String? _moreError;

  void _syncFirstPage(AdminAuditLogResult firstPage) {
    final int? topId = firstPage.items.isEmpty
        ? null
        : firstPage.items.first.id;
    if (topId != _firstPageTopId) {
      _firstPageTopId = topId;
      _older.clear();
      _nextBeforeId = firstPage.nextBeforeId;
      _hasMore = firstPage.hasMore;
      _moreError = null;
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final int? beforeId = _nextBeforeId;
    if (beforeId == null) return;
    final repo = ref.read(workerHiringRepositoryProvider);
    if (repo == null) {
      setState(() => _moreError = 'Supabase is not configured.');
      return;
    }
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final AdminAuditLogResult page = await repo.adminListAuditLog(
        beforeId: beforeId,
      );
      if (!mounted) return;
      setState(() {
        _older.addAll(page.items);
        _nextBeforeId = page.nextBeforeId;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _moreError = mapError(error).userMessage;
      });
    }
  }

  void _refresh() {
    setState(() {
      _firstPageTopId = null;
      _older.clear();
      _nextBeforeId = null;
      _hasMore = false;
      _moreError = null;
    });
    ref.invalidate(adminAuditLogProvider);
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<AdminAuditLogResult> state = ref.watch(
      adminAuditLogProvider,
    );
    return Scaffold(
      key: const Key('admin_audit_log_screen'),
      appBar: AppBar(
        title: const Text('Audit log'),
        actions: <Widget>[
          IconButton(
            key: const Key('admin_audit_log_refresh'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
        ],
      ),
      body: state.when(
        loading: () => const LoadingView(message: 'Loading audit log...'),
        error: (Object error, StackTrace stackTrace) => ErrorView(
          key: const Key('admin_audit_log_error'),
          title: 'Could not load the audit log',
          message: mapError(error, stackTrace: stackTrace).userMessage,
          onRetry: _refresh,
        ),
        data: (AdminAuditLogResult firstPage) {
          _syncFirstPage(firstPage);
          final List<AdminAuditLogEntry> entries = <AdminAuditLogEntry>[
            ...firstPage.items,
            ..._older,
          ];
          if (entries.isEmpty) {
            return const EmptyState(
              key: Key('admin_audit_log_empty'),
              icon: Icons.receipt_long_outlined,
              title: 'No audit entries yet',
              message: 'Work Hire admin actions will be recorded here.',
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              _refresh();
              try {
                await ref.read(adminAuditLogProvider.future);
              } catch (_) {
                // Error state is rendered by the provider.
              }
            },
            child: ListView.separated(
              key: const Key('admin_audit_log_list'),
              padding: const EdgeInsets.all(AppSpacing.md),
              itemCount: entries.length + (_hasMore ? 1 : 0),
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (_, int index) {
                if (index >= entries.length) {
                  return Column(
                    key: const Key('admin_audit_log_more_controls'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (_moreError != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: Text(
                            _moreError!,
                            key: const Key('admin_audit_log_more_error'),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      OutlinedButton(
                        key: const Key('admin_audit_log_load_more'),
                        onPressed: _loadingMore ? null : _loadMore,
                        child: _loadingMore
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Load older entries'),
                      ),
                    ],
                  );
                }
                return _auditCard(entries[index]);
              },
            ),
          );
        },
      ),
    );
  }

  Widget _auditCard(AdminAuditLogEntry entry) {
    final TextTheme text = Theme.of(context).textTheme;
    final List<MapEntry<String, dynamic>> metadata =
        entry.metadata.entries.toList()..sort(
          (MapEntry<String, dynamic> a, MapEntry<String, dynamic> b) =>
              a.key.compareTo(b.key),
        );
    return Card(
      key: Key('admin_audit_row_${entry.id}'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(child: Text(entry.action, style: text.titleSmall)),
                Text('#${entry.id}', style: text.bodySmall),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${entry.actorName ?? 'Unknown actor'}'
              '${entry.actorId == null ? '' : ' (${entry.actorId})'}',
              style: text.bodySmall,
            ),
            Text(
              'Target ${entry.targetType} ${entry.targetId}',
              style: text.bodySmall,
            ),
            if (entry.reason != null && entry.reason!.isNotEmpty)
              Text('Reason: ${entry.reason}', style: text.bodySmall),
            Text(
              'Correlation ${entry.correlationId} • '
              '${formatAdminDateTime(entry.createdAt)}',
              style: text.bodySmall,
            ),
            if (metadata.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: <Widget>[
                  for (final MapEntry<String, dynamic> pair in metadata)
                    Text('${pair.key}=${pair.value}', style: text.bodySmall),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

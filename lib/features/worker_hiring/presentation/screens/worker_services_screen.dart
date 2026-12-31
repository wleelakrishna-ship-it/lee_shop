import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/format/money.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/loading_view.dart';
import '../../../../core/widgets/price_text.dart';
import '../../data/models/worker_service_model.dart';
import '../../data/repositories/worker_hiring_repository.dart';
import '../../domain/worker_service_input.dart';
import '../providers/worker_hiring_providers.dart';

String _formatDuration(int minutes) {
  if (minutes <= 0) return '0 min';
  final int hours = minutes ~/ 60;
  final int mins = minutes % 60;
  if (hours == 0) return '$mins min';
  final String hourPart = hours == 1 ? '1 hr' : '$hours hrs';
  return mins == 0 ? hourPart : '$hourPart $mins min';
}

/// Signed-in worker's fixed-price service editor.
///
/// Ownership, category activity and timestamps are enforced by database
/// triggers and RLS on `public.worker_services`; edits only affect future
/// quotes, never existing booking snapshots.
class WorkerServicesScreen extends ConsumerWidget {
  const WorkerServicesScreen({super.key});

  Future<void> _openEditor(
    BuildContext context, {
    WorkerServiceModel? service,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) =>
          _WorkerServiceEditorDialog(service: service),
    );
  }

  Future<void> _toggleActive(
    BuildContext context,
    WidgetRef ref,
    WorkerServiceModel service,
  ) async {
    final WorkerServiceInput input = WorkerServiceInput(
      title: service.title,
      scopeDescription: service.scopeDescription,
      pricePaise: service.pricePaise,
      durationMinutes: service.durationMinutes,
      categoryId: service.categoryId,
      active: !service.active,
    );
    final WorkerServiceModel? saved = await ref
        .read(workerServiceControllerProvider.notifier)
        .save(serviceId: service.id, input: input);
    if (!context.mounted) return;
    if (saved == null) {
      final Object? error = ref.read(workerServiceControllerProvider).error;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              error == null
                  ? 'Something went wrong. Please try again.'
                  : mapError(error).userMessage,
            ),
          ),
        );
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            saved.active ? 'Service activated.' : 'Service deactivated.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WorkerHiringRepository? repo = ref.watch(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      return const Scaffold(
        appBar: _ServicesAppBar(),
        body: EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Work Hire unavailable',
          message: 'Supabase is not configured for this build.',
        ),
      );
    }
    if (repo.currentUserId == null) {
      return Scaffold(
        appBar: const _ServicesAppBar(),
        body: EmptyState(
          icon: Icons.login_outlined,
          title: 'Sign in to continue',
          message: 'Sign in to manage your worker services.',
          action: AppButton(
            label: 'Sign in',
            icon: Icons.login,
            expand: false,
            onPressed: () => context.go(AppRoutes.login),
          ),
        ),
      );
    }

    final AsyncValue<List<WorkerServiceModel>> servicesState = ref.watch(
      myWorkerServicesProvider,
    );

    void add() => _openEditor(context);

    return Scaffold(
      appBar: _ServicesAppBar(
        onRefresh: () => ref.invalidate(myWorkerServicesProvider),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('worker_service_add_button'),
        onPressed: add,
        icon: const Icon(Icons.add),
        label: const Text('Add service'),
      ),
      body: servicesState.when(
        loading: () => const LoadingView(message: 'Loading your services...'),
        error: (Object error, StackTrace stackTrace) => ErrorView(
          key: const Key('worker_services_error'),
          title: 'Could not load services',
          message: mapError(error, stackTrace: stackTrace).userMessage,
          onRetry: () => ref.invalidate(myWorkerServicesProvider),
        ),
        data: (List<WorkerServiceModel> services) {
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(myWorkerServicesProvider);
              try {
                await ref.read(myWorkerServicesProvider.future);
              } catch (_) {
                // Error is rendered by the provider's AsyncValue.
              }
            },
            child: ListView(
              key: const Key('worker_services_list'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                96,
              ),
              children: <Widget>[
                Text(
                  'Fixed-price services appear on your public profile. '
                  'Changes affect future bookings only.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (services.isEmpty)
                  EmptyState(
                    key: const Key('worker_services_empty'),
                    icon: Icons.miscellaneous_services_outlined,
                    title: 'No services yet',
                    message:
                        'Add a fixed-price service so customers know what '
                        'you offer.',
                    action: AppButton(
                      key: const Key('worker_services_empty_add'),
                      label: 'Add your first service',
                      icon: Icons.add,
                      expand: false,
                      onPressed: add,
                    ),
                  )
                else
                  for (final WorkerServiceModel service
                      in services) ...<Widget>[
                    _ServiceCard(
                      key: Key('worker_service_row_${service.id}'),
                      service: service,
                      onEdit: () => _openEditor(context, service: service),
                      onToggle: () => _toggleActive(context, ref, service),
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

class _WorkerServiceEditorDialog extends ConsumerStatefulWidget {
  const _WorkerServiceEditorDialog({required this.service});

  final WorkerServiceModel? service;

  @override
  ConsumerState<_WorkerServiceEditorDialog> createState() =>
      _WorkerServiceEditorDialogState();
}

class _WorkerServiceEditorDialogState
    extends ConsumerState<_WorkerServiceEditorDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _scope;
  late final TextEditingController _price;
  late final TextEditingController _durationHours;
  late final TextEditingController _durationMinutes;
  late String _categoryId;
  late bool _active;
  bool _saving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    final WorkerServiceModel? service = widget.service;
    final int? duration = service?.durationMinutes;
    _title = TextEditingController(text: service?.title ?? '');
    _scope = TextEditingController(text: service?.scopeDescription ?? '');
    _price = TextEditingController(
      text: service == null ? '' : _paiseToInput(service.pricePaise),
    );
    _durationHours = TextEditingController(
      text: duration == null || duration <= 0 ? '' : '${duration ~/ 60}',
    );
    _durationMinutes = TextEditingController(
      text: duration == null || duration <= 0 ? '' : '${duration % 60}',
    );
    // Category is no longer editable here, but keep any existing value so
    // editing or toggling a service does not clear it.
    _categoryId = service?.categoryId ?? '';
    _active = service?.active ?? true;
  }

  @override
  void dispose() {
    _title.dispose();
    _scope.dispose();
    _price.dispose();
    _durationHours.dispose();
    _durationMinutes.dispose();
    super.dispose();
  }

  static String _paiseToInput(int paise) {
    if (paise % 100 == 0) return '${paise ~/ 100}';
    return (paise / 100).toStringAsFixed(2);
  }

  int _durationInMinutes() {
    final int hours = int.tryParse(_durationHours.text.trim()) ?? 0;
    final int minutes = int.tryParse(_durationMinutes.text.trim()) ?? 0;
    return hours * 60 + minutes;
  }

  String? _validateDuration() {
    final String hoursText = _durationHours.text.trim();
    final String minutesText = _durationMinutes.text.trim();
    if (hoursText.isEmpty && minutesText.isEmpty) {
      return 'Enter a duration between 15 minutes and 24 hours.';
    }
    final int? hours = hoursText.isEmpty ? 0 : int.tryParse(hoursText);
    final int? minutes = minutesText.isEmpty ? 0 : int.tryParse(minutesText);
    if (hours == null || minutes == null) {
      return 'Enter whole numbers for hours and minutes.';
    }
    if (minutes > 59) {
      return 'Minutes must be between 0 and 59.';
    }
    return WorkerServiceInput.validateDurationMinutes(hours * 60 + minutes);
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final int? pricePaise = Money.parseRupeesToPaise(_price.text);
    final WorkerServiceInput input = WorkerServiceInput(
      title: _title.text.trim(),
      scopeDescription: _scope.text.trim(),
      pricePaise: pricePaise ?? 0,
      durationMinutes: _durationInMinutes(),
      categoryId: _categoryId.isEmpty ? null : _categoryId,
      active: _active,
    );
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final WorkerServiceModel? saved = await ref
        .read(workerServiceControllerProvider.notifier)
        .save(serviceId: widget.service?.id, input: input);
    if (!mounted) return;
    if (saved != null) {
      Navigator.of(context).pop();
      return;
    }
    final Object? error = ref.read(workerServiceControllerProvider).error;
    setState(() {
      _saving = false;
      _saveError = error == null
          ? 'Something went wrong. Please try again.'
          : mapError(error).userMessage;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(widget.service == null ? 'Add service' : 'Edit service'),
        content: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppTextField(
                  key: const Key('worker_service_title'),
                  controller: _title,
                  label: 'Service title',
                  hint: 'e.g. Wiring check and repair',
                  validator: WorkerServiceInput.validateTitle,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  key: const Key('worker_service_scope'),
                  controller: _scope,
                  label: 'Scope of work',
                  hint: 'What is included in this fixed price',
                  maxLines: 3,
                  validator: WorkerServiceInput.validateScope,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  key: const Key('worker_service_price'),
                  controller: _price,
                  label: 'Fixed price (₹)',
                  hint: 'e.g. 500',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: (String? value) {
                    final int? paise = Money.parseRupeesToPaise(value ?? '');
                    if (paise == null) {
                      return 'Enter a valid price in rupees.';
                    }
                    return WorkerServiceInput.validatePricePaise(paise);
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                FormField<void>(
                  key: const Key('worker_service_duration'),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  validator: (_) => _validateDuration(),
                  builder: (FormFieldState<void> field) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Duration (hours / minutes)',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Expanded(
                              child: AppTextField(
                                key: const Key('worker_service_duration_hours'),
                                controller: _durationHours,
                                label: 'Hours',
                                hint: 'e.g. 1',
                                keyboardType: TextInputType.number,
                                onChanged: (_) => field.didChange(null),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: AppTextField(
                                key: const Key(
                                  'worker_service_duration_minutes',
                                ),
                                controller: _durationMinutes,
                                label: 'Minutes',
                                hint: 'e.g. 30',
                                keyboardType: TextInputType.number,
                                onChanged: (_) => field.didChange(null),
                              ),
                            ),
                          ],
                        ),
                        if (field.hasError) ...<Widget>[
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            field.errorText!,
                            key: const Key('worker_service_duration_error'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  key: const Key('worker_service_active_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active'),
                  subtitle: const Text(
                    'Inactive services stay hidden from your profile.',
                  ),
                  value: _active,
                  onChanged: _saving
                      ? null
                      : (bool value) {
                          setState(() {
                            _active = value;
                            _saveError = null;
                          });
                        },
                ),
                if (_saveError != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _saveError!,
                    key: const Key('worker_service_form_error'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('worker_service_save'),
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _ServicesAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _ServicesAppBar({this.onRefresh});

  final VoidCallback? onRefresh;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: const Text('My Services'),
      actions: <Widget>[
        if (onRefresh != null)
          IconButton(
            key: const Key('worker_services_refresh_button'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: onRefresh,
          ),
      ],
    );
  }
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    super.key,
    required this.service,
    required this.onEdit,
    required this.onToggle,
  });

  final WorkerServiceModel service;
  final VoidCallback onEdit;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final String category = service.categoryName?.trim() ?? '';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(child: Text(service.title, style: text.titleMedium)),
                const SizedBox(width: AppSpacing.sm),
                Chip(
                  label: Text(service.active ? 'Active' : 'Inactive'),
                  visualDensity: VisualDensity.compact,
                  backgroundColor: service.active
                      ? colors.primaryContainer
                      : colors.surfaceContainerHighest,
                ),
              ],
            ),
            if (category.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Text(
                category,
                style: text.labelMedium?.copyWith(color: colors.primary),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Text(service.scopeDescription, style: text.bodyMedium),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                PriceText(
                  service.pricePaise,
                  style: text.titleMedium?.copyWith(color: colors.primary),
                ),
                Text(
                  _formatDuration(service.durationMinutes),
                  style: text.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                TextButton(
                  key: Key('worker_service_toggle_${service.id}'),
                  onPressed: onToggle,
                  child: Text(service.active ? 'Deactivate' : 'Activate'),
                ),
                const SizedBox(width: AppSpacing.xs),
                OutlinedButton.icon(
                  key: Key('worker_service_edit_${service.id}'),
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

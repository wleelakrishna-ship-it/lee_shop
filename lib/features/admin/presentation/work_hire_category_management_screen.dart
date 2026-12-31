import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/error_view.dart';
import '../../../core/widgets/loading_view.dart';
import '../../worker_hiring/data/models/work_category_model.dart';
import '../../worker_hiring/data/repositories/worker_hiring_repository.dart';
import '../../worker_hiring/domain/work_category_input.dart';
import '../../worker_hiring/presentation/providers/worker_hiring_providers.dart';

/// Admin-only Work Hire service category catalogue.
///
/// The new `public.work_categories` table is separate from shop categories.
/// `public.is_admin()` in RLS and the guard trigger enforce writes server-side;
/// rows are retired by setting `active` false rather than deleting them.
class WorkHireCategoryManagementScreen extends ConsumerWidget {
  const WorkHireCategoryManagementScreen({super.key});

  Future<void> _openEditor(
    BuildContext context, {
    WorkCategoryModel? category,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) =>
          _WorkCategoryEditorDialog(category: category),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final WorkerHiringRepository? repo = ref.watch(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      return const Scaffold(
        appBar: _CategoriesAppBar(),
        body: EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Work Hire unavailable',
          message: 'Supabase is not configured for this build.',
        ),
      );
    }
    if (repo.currentUserId == null) {
      return Scaffold(
        appBar: const _CategoriesAppBar(),
        body: EmptyState(
          icon: Icons.login_outlined,
          title: 'Sign in to continue',
          message: 'Sign in as an administrator to manage categories.',
          action: AppButton(
            label: 'Sign in',
            icon: Icons.login,
            expand: false,
            onPressed: () => context.go(AppRoutes.login),
          ),
        ),
      );
    }

    final AsyncValue<List<WorkCategoryModel>> categoriesState = ref.watch(
      adminWorkCategoriesProvider,
    );

    return Scaffold(
      appBar: _CategoriesAppBar(
        onRefresh: () => ref.invalidate(adminWorkCategoriesProvider),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('work_category_add_button'),
        onPressed: () => _openEditor(context),
        icon: const Icon(Icons.add),
        label: const Text('Add category'),
      ),
      body: categoriesState.when(
        loading: () => const LoadingView(message: 'Loading categories...'),
        error: (Object error, StackTrace stackTrace) => ErrorView(
          key: const Key('work_categories_error'),
          title: 'Could not load categories',
          message: mapError(error, stackTrace: stackTrace).userMessage,
          onRetry: () => ref.invalidate(adminWorkCategoriesProvider),
        ),
        data: (List<WorkCategoryModel> categories) {
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(adminWorkCategoriesProvider);
              try {
                await ref.read(adminWorkCategoriesProvider.future);
              } catch (_) {
                // Error is rendered by the provider's AsyncValue.
              }
            },
            child: ListView(
              key: const Key('work_categories_list'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.lg,
                96,
              ),
              children: <Widget>[
                Text(
                  'Work Hire service categories. Deactivate a category instead '
                  'of deleting it; existing services stay linked.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (categories.isEmpty)
                  EmptyState(
                    key: const Key('work_categories_empty'),
                    icon: Icons.category_outlined,
                    title: 'No Work Hire categories',
                    message: 'Add a category so workers can classify services.',
                    action: AppButton(
                      key: const Key('work_categories_empty_add'),
                      label: 'Add category',
                      icon: Icons.add,
                      expand: false,
                      onPressed: () => _openEditor(context),
                    ),
                  )
                else
                  for (final WorkCategoryModel category
                      in categories) ...<Widget>[
                    Card(
                      key: Key('work_category_row_${category.id}'),
                      child: ListTile(
                        title: Text(category.displayName),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '${category.slug} • order ${category.ordering}',
                            ),
                            if (category.description != null &&
                                category.description!.trim().isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpacing.xs,
                                ),
                                child: Text(category.description!),
                              ),
                          ],
                        ),
                        isThreeLine:
                            category.description != null &&
                            category.description!.trim().isNotEmpty,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Chip(
                              label: Text(
                                category.active ? 'Active' : 'Inactive',
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                            IconButton(
                              key: Key('work_category_edit_${category.id}'),
                              tooltip: 'Edit category',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () =>
                                  _openEditor(context, category: category),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _WorkCategoryEditorDialog extends ConsumerStatefulWidget {
  const _WorkCategoryEditorDialog({required this.category});

  final WorkCategoryModel? category;

  @override
  ConsumerState<_WorkCategoryEditorDialog> createState() =>
      _WorkCategoryEditorDialogState();
}

class _WorkCategoryEditorDialogState
    extends ConsumerState<_WorkCategoryEditorDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _slug;
  late final TextEditingController _description;
  late final TextEditingController _ordering;
  late bool _active;
  bool _saving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    final WorkCategoryModel? category = widget.category;
    _name = TextEditingController(text: category?.displayName ?? '');
    _slug = TextEditingController(text: category?.slug ?? '');
    _description = TextEditingController(text: category?.description ?? '');
    _ordering = TextEditingController(
      text: (category?.ordering ?? 100).toString(),
    );
    _active = category?.active ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _slug.dispose();
    _description.dispose();
    _ordering.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final int? order = int.tryParse(_ordering.text.trim());
    final String trimmedDescription = _description.text.trim();
    final WorkCategoryInput input = WorkCategoryInput(
      slug: _slug.text.trim().toLowerCase(),
      displayName: _name.text.trim(),
      description: trimmedDescription.isEmpty ? null : trimmedDescription,
      active: _active,
      ordering: order ?? 0,
    );
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final WorkCategoryModel? saved = widget.category == null
        ? await ref
              .read(workCategoryAdminControllerProvider.notifier)
              .create(input)
        : await ref
              .read(workCategoryAdminControllerProvider.notifier)
              .update(widget.category!.id, input);
    if (!mounted) return;
    if (saved != null) {
      Navigator.of(context).pop();
      return;
    }
    final Object? error = ref.read(workCategoryAdminControllerProvider).error;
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
        title: Text(
          widget.category == null ? 'New Work Hire category' : 'Edit category',
        ),
        content: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppTextField(
                  key: const Key('work_category_name'),
                  controller: _name,
                  label: 'Display name',
                  hint: 'e.g. Electrician',
                  validator: WorkCategoryInput.validateDisplayName,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  key: const Key('work_category_slug'),
                  controller: _slug,
                  label: 'Slug',
                  hint: 'e.g. electrician',
                  validator: WorkCategoryInput.validateSlug,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  key: const Key('work_category_description'),
                  controller: _description,
                  label: 'Description (optional)',
                  maxLines: 2,
                  validator: WorkCategoryInput.validateDescription,
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  key: const Key('work_category_ordering'),
                  controller: _ordering,
                  label: 'Ordering',
                  hint: 'Lower numbers appear first',
                  keyboardType: TextInputType.number,
                  validator: (String? value) {
                    return WorkCategoryInput.validateOrdering(
                      int.tryParse(value?.trim() ?? ''),
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                SwitchListTile(
                  key: const Key('work_category_active_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Active'),
                  subtitle: const Text(
                    'Inactive categories are hidden from workers.',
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
                    key: const Key('work_category_form_error'),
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
            key: const Key('work_category_save'),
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

class _CategoriesAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _CategoriesAppBar({this.onRefresh});

  final VoidCallback? onRefresh;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: const Text('Work Hire Categories'),
      actions: <Widget>[
        if (onRefresh != null)
          IconButton(
            key: const Key('work_categories_refresh_button'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: onRefresh,
          ),
      ],
    );
  }
}

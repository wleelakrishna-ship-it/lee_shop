import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/format/money.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/error_view.dart';
import '../../../../core/widgets/loading_view.dart';
import '../../../../core/widgets/price_text.dart';
import '../../data/models/public_worker_profile_model.dart';
import '../../data/models/worker_profile_model.dart';
import '../../data/models/worker_service_model.dart';
import '../../data/models/worker_slot_model.dart';
import '../../data/repositories/worker_hiring_repository.dart';
import '../providers/worker_hiring_providers.dart';
import '../widgets/worker_profile_photo.dart';
import '../widgets/worker_verified_badge.dart';

/// Safe public worker profile loaded from `public.worker_public_profiles`.
///
/// Also shows active services from `worker_public_services` and future
/// unreserved slots from `worker_public_slots`. Never receives or displays the
/// worker's mobile number, review metadata or customer data. Choosing a
/// service/slot highlights it and carries the preference into the existing
/// hire form (booking-review linking lands in the next phase).
class WorkerPublicProfileScreen extends ConsumerStatefulWidget {
  const WorkerPublicProfileScreen({super.key, required this.workerId});

  final String workerId;

  @override
  ConsumerState<WorkerPublicProfileScreen> createState() =>
      _WorkerPublicProfileScreenState();
}

class _WorkerPublicProfileScreenState
    extends ConsumerState<WorkerPublicProfileScreen> {
  String? _selectedServiceId;
  String? _selectedSlotId;

  @override
  void didUpdateWidget(covariant WorkerPublicProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workerId != widget.workerId) {
      _selectedServiceId = null;
      _selectedSlotId = null;
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(publicWorkerProfileProvider(widget.workerId));
    ref.invalidate(publicWorkerServicesProvider(widget.workerId));
    ref.invalidate(publicWorkerSlotsProvider(widget.workerId));
    try {
      await ref.read(publicWorkerProfileProvider(widget.workerId).future);
    } catch (_) {
      // The error state is rendered from the provider's AsyncValue.
    }
  }

  @override
  Widget build(BuildContext context) {
    final WorkerHiringRepository? repo = ref.watch(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      return const Scaffold(
        appBar: _ProfileAppBar(),
        body: EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Work Hire unavailable',
          message: 'Supabase is not configured for this build.',
        ),
      );
    }
    if (repo.currentUserId == null) {
      return Scaffold(
        appBar: const _ProfileAppBar(),
        body: EmptyState(
          icon: Icons.login_outlined,
          title: 'Sign in to continue',
          message: 'Sign in to view this worker profile.',
          action: AppButton(
            label: 'Sign in',
            icon: Icons.login,
            expand: false,
            onPressed: () => context.go(AppRoutes.login),
          ),
        ),
      );
    }

    final AsyncValue<PublicWorkerProfileModel?> profileState = ref.watch(
      publicWorkerProfileProvider(widget.workerId),
    );
    final AsyncValue<WorkerProfileModel?> myProfile = ref.watch(
      myWorkerProfileProvider,
    );
    final AsyncValue<List<WorkerServiceModel>> servicesState = ref.watch(
      publicWorkerServicesProvider(widget.workerId),
    );
    final AsyncValue<List<WorkerSlotModel>> slotsState = ref.watch(
      publicWorkerSlotsProvider(widget.workerId),
    );

    return Scaffold(
      appBar: _ProfileAppBar(onRefresh: _refresh),
      body: profileState.when(
        loading: () => const LoadingView(message: 'Loading worker profile...'),
        error: (Object error, StackTrace stackTrace) => ErrorView(
          key: const Key('worker_profile_error'),
          title: 'Could not load profile',
          message: mapError(error, stackTrace: stackTrace).userMessage,
          onRetry: () =>
              ref.invalidate(publicWorkerProfileProvider(widget.workerId)),
        ),
        data: (PublicWorkerProfileModel? worker) {
          if (worker == null) {
            return EmptyState(
              key: const Key('worker_profile_unavailable'),
              icon: Icons.person_off_outlined,
              title: 'Worker unavailable',
              message:
                  'This worker is not listed right now. They may be '
                  'unavailable or awaiting verification.',
              action: AppButton(
                label: 'Back to Find Workers',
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
          final List<WorkerServiceModel> services =
              servicesState.value ?? const <WorkerServiceModel>[];
          final List<WorkerSlotModel> slots =
              slotsState.value ?? const <WorkerSlotModel>[];
          final bool isOwnProfile = myProfile.value?.id == worker.id;
          final bool canHire = worker.isPubliclyAvailable && !isOwnProfile;

          // Drop stale selections if a refresh removed the service or slot.
          final String? selectedServiceId =
              services.any((WorkerServiceModel s) => s.id == _selectedServiceId)
              ? _selectedServiceId
              : null;
          final String? selectedSlotId =
              slots.any((WorkerSlotModel s) => s.id == _selectedSlotId)
              ? _selectedSlotId
              : null;
          WorkerSlotModel? selectedSlot;
          for (final WorkerSlotModel slot in slots) {
            if (slot.id == selectedSlotId) {
              selectedSlot = slot;
              break;
            }
          }
          final String? selectedServiceTitle = () {
            for (final WorkerServiceModel service in services) {
              if (service.id == selectedServiceId) return service.title;
            }
            return null;
          }();
          WorkerServiceModel? selectedService;
          for (final WorkerServiceModel service in services) {
            if (service.id == selectedServiceId) {
              selectedService = service;
              break;
            }
          }
          final bool slotMatchesService =
              selectedService != null &&
              selectedSlot != null &&
              selectedSlot.endsAt.difference(selectedSlot.startsAt) ==
                  Duration(minutes: selectedService.durationMinutes);
          final bool canReview =
              canHire &&
              selectedServiceId != null &&
              selectedSlotId != null &&
              slotMatchesService;
          final String? reviewHint = !canHire
              ? null
              : selectedServiceId == null || selectedSlotId == null
              ? 'Select a service and a time slot to review and reserve.'
              : !slotMatchesService
              ? 'The selected slot does not match the service duration.'
              : null;

          return _ProfileBody(
            worker: worker,
            photoUrl: _photoUrlFor(repo, worker),
            isOwnProfile: isOwnProfile,
            canHire: canHire,
            services: services,
            slots: slots,
            servicesLoading: servicesState.isLoading,
            slotsLoading: slotsState.isLoading,
            servicesError: servicesState.error,
            slotsError: slotsState.error,
            selectedServiceId: selectedServiceId,
            selectedSlotId: selectedSlotId,
            selectedServiceTitle: selectedServiceTitle,
            selectedSlot: selectedSlot,
            reviewHint: reviewHint,
            onRetryServices: () =>
                ref.invalidate(publicWorkerServicesProvider(widget.workerId)),
            onRetrySlots: () =>
                ref.invalidate(publicWorkerSlotsProvider(widget.workerId)),
            onSelectService: (String id) {
              if (!canHire) return;
              setState(() {
                _selectedServiceId = _selectedServiceId == id ? null : id;
              });
            },
            onSelectSlot: (String id) {
              if (!canHire) return;
              setState(() {
                _selectedSlotId = _selectedSlotId == id ? null : id;
              });
            },
            onRefresh: _refresh,
            onHire: () {
              context.push(
                AppRoutes.workHireHireWorkerPath(
                  worker.id,
                  serviceId: selectedServiceId,
                  slotId: selectedSlotId,
                  slotStartsAt: selectedSlot?.startsAt,
                  slotEndsAt: selectedSlot?.endsAt,
                ),
              );
            },
            onReview: canReview
                ? () {
                    context.push(
                      AppRoutes.workHireBookingReviewPath(
                        worker.id,
                        serviceId: selectedServiceId,
                        slotId: selectedSlotId,
                      ),
                    );
                  }
                : null,
          );
        },
      ),
    );
  }

  static String? _photoUrlFor(
    WorkerHiringRepository repo,
    PublicWorkerProfileModel worker,
  ) {
    final String? path = worker.profilePhotoPath;
    if (path == null || path.trim().isEmpty) return null;
    return repo.getPublicPhotoUrl(path);
  }
}

class _ProfileAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _ProfileAppBar({this.onRefresh});

  final Future<void> Function()? onRefresh;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: const Text('Worker Profile'),
      actions: <Widget>[
        if (onRefresh != null)
          IconButton(
            key: const Key('worker_profile_refresh_button'),
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: onRefresh,
          ),
      ],
    );
  }
}

class _ProfileBody extends StatelessWidget {
  const _ProfileBody({
    required this.worker,
    required this.photoUrl,
    required this.isOwnProfile,
    required this.canHire,
    required this.services,
    required this.slots,
    required this.servicesLoading,
    required this.slotsLoading,
    required this.servicesError,
    required this.slotsError,
    required this.selectedServiceId,
    required this.selectedSlotId,
    required this.selectedServiceTitle,
    required this.selectedSlot,
    required this.reviewHint,
    required this.onRetryServices,
    required this.onRetrySlots,
    required this.onSelectService,
    required this.onSelectSlot,
    required this.onRefresh,
    required this.onHire,
    required this.onReview,
  });

  final PublicWorkerProfileModel worker;
  final String? photoUrl;
  final bool isOwnProfile;
  final bool canHire;
  final List<WorkerServiceModel> services;
  final List<WorkerSlotModel> slots;
  final bool servicesLoading;
  final bool slotsLoading;
  final Object? servicesError;
  final Object? slotsError;
  final String? selectedServiceId;
  final String? selectedSlotId;
  final String? selectedServiceTitle;
  final WorkerSlotModel? selectedSlot;
  final String? reviewHint;
  final VoidCallback onRetryServices;
  final VoidCallback onRetrySlots;
  final ValueChanged<String> onSelectService;
  final ValueChanged<String> onSelectSlot;
  final Future<void> Function() onRefresh;
  final VoidCallback onHire;
  final VoidCallback? onReview;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final int? years = worker.yearsExperience;
    final String experience = years == null
        ? 'Not specified'
        : '$years ${years == 1 ? 'year' : 'years'}';
    final String additional = worker.additionalSkills.isEmpty
        ? 'None listed'
        : worker.additionalSkills.join(', ');

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        key: const Key('worker_profile_body'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.xl,
        ),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                children: <Widget>[
                  WorkerProfilePhoto(photoUrl: photoUrl, size: 112),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    worker.fullName,
                    textAlign: TextAlign.center,
                    style: text.titleLarge,
                  ),
                  if (worker.isVerified) ...<Widget>[
                    const SizedBox(height: AppSpacing.sm),
                    const WorkerVerifiedBadge(),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    worker.primarySkill,
                    textAlign: TextAlign.center,
                    style: text.titleMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      PriceText(
                        worker.expectedDailySalaryPaise,
                        style: text.titleLarge?.copyWith(color: colors.primary),
                      ),
                      Text(
                        ' / day',
                        style: text.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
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
                  Text('Details', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  _DetailRow(
                    label: 'Primary skill',
                    value: worker.primarySkill,
                  ),
                  if (worker.workingType != null)
                    _DetailRow(
                      label: 'Working type',
                      value: worker.workingType!,
                    ),
                  if (worker.additionalSkills.isNotEmpty)
                    _DetailRow(label: 'Additional skills', value: additional),
                  _DetailRow(
                    label: 'Daily salary',
                    value:
                        '${Money.formatPaise(worker.expectedDailySalaryPaise)} / day',
                  ),
                  _DetailRow(
                    label: 'Work location',
                    value: worker.workLocation,
                  ),
                  _DetailRow(label: 'Experience', value: experience),
                  _DetailRow(
                    label: 'Availability',
                    value: worker.isAvailable
                        ? 'Available for work'
                        : 'Currently unavailable',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          _ServicesCard(
            services: services,
            isLoading: servicesLoading,
            error: servicesError,
            canSelect: canHire,
            selectedServiceId: selectedServiceId,
            onSelect: onSelectService,
            onRetry: onRetryServices,
          ),
          const SizedBox(height: AppSpacing.md),
          _SlotsCard(
            slots: slots,
            isLoading: slotsLoading,
            error: slotsError,
            canSelect: canHire,
            selectedSlotId: selectedSlotId,
            onSelect: onSelectSlot,
            onRetry: onRetrySlots,
          ),
          const SizedBox(height: AppSpacing.md),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('About', style: text.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  Text(worker.description, style: text.bodyMedium),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (selectedServiceTitle != null || selectedSlot != null) ...<Widget>[
            Card(
              key: const Key('worker_profile_selection_summary'),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Your selection', style: text.titleSmall),
                    if (selectedServiceTitle != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Selected service: $selectedServiceTitle',
                        key: const Key('worker_profile_selected_service'),
                        style: text.bodyMedium,
                      ),
                    ],
                    if (selectedSlot != null) ...<Widget>[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Selected slot: ${_formatSlot(selectedSlot!)}',
                        key: const Key('worker_profile_selected_slot'),
                        style: text.bodyMedium,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (canHire) ...<Widget>[
            AppButton(
              key: const Key('worker_review_reserve_button'),
              label: 'Review & reserve',
              icon: Icons.fact_check_outlined,
              onPressed: onReview,
            ),
            if (reviewHint != null) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Text(
                reviewHint!,
                key: const Key('worker_review_reserve_hint'),
                textAlign: TextAlign.center,
                style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
          ],
          AppButton(
            key: const Key('worker_hire_button'),
            label: isOwnProfile
                ? 'This is your worker profile'
                : canHire
                ? 'Hire this worker'
                : 'Currently unavailable',
            icon: Icons.handshake_outlined,
            onPressed: canHire ? onHire : null,
          ),
          if (isOwnProfile) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Manage your details from Register as Worker.',
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton(
              key: const Key('worker_manage_services_button'),
              label: 'Manage services',
              icon: Icons.miscellaneous_services_outlined,
              variant: AppButtonVariant.outlined,
              onPressed: () => context.push(AppRoutes.workHireServices),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              key: const Key('worker_manage_availability_button'),
              label: 'Manage availability',
              icon: Icons.event_available_outlined,
              variant: AppButtonVariant.outlined,
              onPressed: () => context.push(AppRoutes.workHireAvailability),
            ),
          ] else if (!worker.isPubliclyAvailable) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'This worker is not accepting new hire requests right now.',
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  static String _formatSlot(WorkerSlotModel slot) {
    final DateTime start = slot.startsAt.toLocal();
    final DateTime end = slot.endsAt.toLocal();
    final String date = DateFormat('EEE, d MMM yyyy').format(start);
    final String startTime = DateFormat('h:mm a').format(start);
    final String endTime = DateFormat('h:mm a').format(end);
    return '$date • $startTime – $endTime';
  }
}

class _ServicesCard extends StatelessWidget {
  const _ServicesCard({
    required this.services,
    required this.isLoading,
    required this.error,
    required this.canSelect,
    required this.selectedServiceId,
    required this.onSelect,
    required this.onRetry,
  });

  final List<WorkerServiceModel> services;
  final bool isLoading;
  final Object? error;
  final bool canSelect;
  final String? selectedServiceId;
  final ValueChanged<String> onSelect;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Card(
      key: const Key('worker_profile_services_card'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Services', style: text.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            if (isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: LinearProgressIndicator(),
              )
            else if (error != null) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Text(
                mapError(error!).userMessage,
                key: const Key('worker_profile_services_error'),
                style: text.bodyMedium?.copyWith(color: colors.error),
              ),
              TextButton(onPressed: onRetry, child: const Text('Try again')),
            ] else if (services.isEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'No fixed-price services listed yet.',
                style: text.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ] else ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Text(
                canSelect
                    ? 'Choose a service to include with your hire request.'
                    : 'Fixed-price services offered by this worker.',
                style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final WorkerServiceModel service in services) ...<Widget>[
                _ServiceOption(
                  service: service,
                  selected: selectedServiceId == service.id,
                  selectable: canSelect,
                  onTap: () => onSelect(service.id),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _ServiceOption extends StatelessWidget {
  const _ServiceOption({
    required this.service,
    required this.selected,
    required this.selectable,
    required this.onTap,
  });

  final WorkerServiceModel service;
  final bool selected;
  final bool selectable;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final String category = service.categoryName?.trim() ?? '';

    return Card(
      key: Key('worker_service_option_${service.id}'),
      elevation: 0,
      color: selected ? colors.primaryContainer : colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? colors.primary : colors.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: selectable ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: Text(service.title, style: text.titleSmall)),
                  if (selected) ...<Widget>[
                    const SizedBox(width: AppSpacing.xs),
                    Icon(
                      Icons.check_circle,
                      color: colors.primary,
                      semanticLabel: 'Selected service',
                    ),
                  ],
                ],
              ),
              if (category.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  category,
                  style: text.labelMedium?.copyWith(color: colors.primary),
                ),
              ],
              const SizedBox(height: AppSpacing.xs),
              Text(service.scopeDescription, style: text.bodyMedium),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  PriceText(
                    service.pricePaise,
                    style: text.titleSmall?.copyWith(color: colors.primary),
                  ),
                  Text(
                    '${service.durationMinutes} min',
                    style: text.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SlotsCard extends StatelessWidget {
  const _SlotsCard({
    required this.slots,
    required this.isLoading,
    required this.error,
    required this.canSelect,
    required this.selectedSlotId,
    required this.onSelect,
    required this.onRetry,
  });

  final List<WorkerSlotModel> slots;
  final bool isLoading;
  final Object? error;
  final bool canSelect;
  final String? selectedSlotId;
  final ValueChanged<String> onSelect;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Card(
      key: const Key('worker_profile_slots_card'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Available time slots', style: text.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            if (isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: LinearProgressIndicator(),
              )
            else if (error != null) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Text(
                mapError(error!).userMessage,
                key: const Key('worker_profile_slots_error'),
                style: text.bodyMedium?.copyWith(color: colors.error),
              ),
              TextButton(onPressed: onRetry, child: const Text('Try again')),
            ] else if (slots.isEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'No availability slots listed yet.',
                style: text.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ] else ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Text(
                canSelect
                    ? 'Choose a future slot to prefill your hire request.'
                    : 'Future slots currently offered by this worker.',
                style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: <Widget>[
                  for (final WorkerSlotModel slot in slots)
                    ChoiceChip(
                      key: Key('worker_slot_option_${slot.id}'),
                      selected: selectedSlotId == slot.id,
                      onSelected: canSelect ? (_) => onSelect(slot.id) : null,
                      avatar: Icon(
                        selectedSlotId == slot.id
                            ? Icons.check_circle
                            : Icons.schedule_outlined,
                        size: 18,
                      ),
                      label: Text(_formatSlot(slot)),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _formatSlot(WorkerSlotModel slot) {
    final DateTime start = slot.startsAt.toLocal();
    final DateTime end = slot.endsAt.toLocal();
    final String date = DateFormat('EEE, d MMM').format(start);
    final String startTime = DateFormat('h:mm a').format(start);
    final String endTime = DateFormat('h:mm a').format(end);
    return '$date • $startTime – $endTime';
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

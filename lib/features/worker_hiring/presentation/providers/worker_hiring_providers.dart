import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/app_exception.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/providers/supabase_provider.dart';
import '../../data/models/public_worker_profile_model.dart';
import '../../data/models/public_worker_search_result.dart';
import '../../data/models/work_admin_models.dart';
import '../../data/models/work_booking_list_item.dart';
import '../../data/models/work_booking_model.dart';
import '../../data/models/work_category_model.dart';
import '../../data/models/work_payment_engine_models.dart';
import '../../data/models/work_payment_model.dart';
import '../../data/models/work_quote_model.dart';
import '../../data/models/worker_profile_model.dart';
import '../../data/models/worker_service_model.dart';
import '../../data/models/worker_slot_model.dart';
import '../../data/payment_gateway.dart';
import '../../data/repositories/supabase_worker_hiring_repository.dart';
import '../../data/repositories/worker_hiring_repository.dart';
import '../../domain/booking_engine_action.dart';
import '../../domain/work_booking_engine_input.dart';
import '../../domain/work_booking_input.dart';
import '../../domain/work_category_input.dart';
import '../../domain/worker_booking_action.dart';
import '../../domain/worker_profile_input.dart';
import '../../domain/worker_search_query.dart';
import '../../domain/worker_service_input.dart';
import '../../domain/worker_slot_input.dart';
import '../../domain/worker_verification_status.dart';

final Provider<WorkerHiringRepository?> workerHiringRepositoryProvider =
    Provider<WorkerHiringRepository?>((ref) {
      final SupabaseClient? client = ref.watch(supabaseClientProvider);
      if (client == null) return null;
      return SupabaseWorkerHiringRepository(client: client);
    });

/// The signed-in user's own worker profile, or null if not registered yet.
final FutureProvider<WorkerProfileModel?> myWorkerProfileProvider =
    FutureProvider<WorkerProfileModel?>((ref) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) return null;
      return repo.getMyWorkerProfile();
    });

/// Admin queue: profiles waiting for verification.
final FutureProvider<List<WorkerProfileModel>> pendingApplicationsProvider =
    FutureProvider<List<WorkerProfileModel>>((ref) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) return const <WorkerProfileModel>[];
      return repo.listProfiles(
        statuses: const <WorkerVerificationStatus>{
          WorkerVerificationStatus.pending,
        },
      );
    });

/// Admin queue: approved (published) workers, for suspension.
final FutureProvider<List<WorkerProfileModel>> approvedWorkersProvider =
    FutureProvider<List<WorkerProfileModel>>((ref) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) return const <WorkerProfileModel>[];
      return repo.listProfiles(
        statuses: const <WorkerVerificationStatus>{
          WorkerVerificationStatus.approved,
        },
      );
    });

/// Orchestrates profile save and availability updates for the signed-in
/// worker.
///
/// Guards against duplicate taps: while a request is in flight further calls
/// return `false` without hitting the network.
class WorkerProfileController
    extends Notifier<AsyncValue<WorkerProfileModel?>> {
  @override
  AsyncValue<WorkerProfileModel?> build() => const AsyncValue.data(null);

  Future<bool> saveProfile(WorkerProfileInput input) {
    return _run((WorkerHiringRepository repo) => repo.saveProfile(input));
  }

  Future<bool> setAvailability({required bool isAvailable}) {
    return _run(
      (WorkerHiringRepository repo) =>
          repo.setAvailability(isAvailable: isAvailable),
    );
  }

  Future<bool> _run(
    Future<WorkerProfileModel> Function(WorkerHiringRepository repo) action,
  ) async {
    if (state.isLoading) return false;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<WorkerProfileModel?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return false;
    }
    state = const AsyncValue<WorkerProfileModel?>.loading();
    try {
      final WorkerProfileModel profile = await action(repo);
      state = AsyncValue<WorkerProfileModel?>.data(profile);
      ref.invalidate(myWorkerProfileProvider);
      return true;
    } catch (error, stackTrace) {
      state = AsyncValue<WorkerProfileModel?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return false;
    }
  }
}

final NotifierProvider<WorkerProfileController, AsyncValue<WorkerProfileModel?>>
workerProfileControllerProvider =
    NotifierProvider<WorkerProfileController, AsyncValue<WorkerProfileModel?>>(
      WorkerProfileController.new,
    );

/// Number of public worker profiles fetched per search page.
const int kWorkerSearchPageSize = 10;

/// Loads one safe public worker profile from `worker_public_profiles`.
final publicWorkerProfileProvider =
    FutureProvider.family<PublicWorkerProfileModel?, String>((
      ref,
      workerId,
    ) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) return null;
      return repo.getPublicWorker(workerId);
    });

/// Loads one booking visible to the signed-in participant.
final workBookingProvider = FutureProvider.family<WorkBookingModel?, String>((
  ref,
  bookingId,
) async {
  final WorkerHiringRepository? repo = ref.watch(
    workerHiringRepositoryProvider,
  );
  if (repo == null) return null;
  return repo.getBooking(bookingId);
});

/// Loads the payment record for a booking visible to the signed-in participant.
final workPaymentProvider = FutureProvider.family<WorkPaymentModel?, String>((
  ref,
  bookingId,
) async {
  final WorkerHiringRepository? repo = ref.watch(
    workerHiringRepositoryProvider,
  );
  if (repo == null) return null;
  return repo.getPayment(bookingId);
});

/// My Bookings: customer-side hire requests, newest first.
final myBookingsProvider = FutureProvider<List<WorkBookingListItem>>((
  ref,
) async {
  final WorkerHiringRepository? repo = ref.watch(
    workerHiringRepositoryProvider,
  );
  if (repo == null) return const <WorkBookingListItem>[];
  return repo.listMyBookings();
}, retry: (_, _) => null);

/// My Work Requests: worker-side incoming requests, newest first.
final myWorkRequestsProvider = FutureProvider<List<WorkBookingListItem>>((
  ref,
) async {
  final WorkerHiringRepository? repo = ref.watch(
    workerHiringRepositoryProvider,
  );
  if (repo == null) return const <WorkBookingListItem>[];
  return repo.listMyWorkRequests();
}, retry: (_, _) => null);

/// Combined customer and worker payment-tracking list, newest first.
///
/// Watches the two role-scoped booking list providers (no Supabase query in
/// widgets) so any action that invalidates them also refreshes this view.
final FutureProvider<List<WorkBookingListItem>> workPaymentTrackingProvider =
    FutureProvider<List<WorkBookingListItem>>((ref) async {
      final List<WorkBookingListItem> bookings = await ref.watch(
        myBookingsProvider.future,
      );
      final List<WorkBookingListItem> requests = await ref.watch(
        myWorkRequestsProvider.future,
      );
      final Map<String, WorkBookingListItem> merged =
          <String, WorkBookingListItem>{};
      for (final WorkBookingListItem item in <WorkBookingListItem>[
        ...bookings,
        ...requests,
      ]) {
        merged.putIfAbsent(item.booking.id, () => item);
      }
      final List<WorkBookingListItem> items = merged.values.toList()
        ..sort(
          (WorkBookingListItem a, WorkBookingListItem b) =>
              b.booking.createdAt.compareTo(a.booking.createdAt),
        );
      return List<WorkBookingListItem>.unmodifiable(items);
    }, retry: (_, _) => null);

/// Orchestrates booking creation and guarded lifecycle actions.
///
/// While a request is in flight further calls return null without hitting
/// the network, guarding against duplicate taps.
class WorkerBookingController extends Notifier<AsyncValue<WorkBookingModel?>> {
  @override
  AsyncValue<WorkBookingModel?> build() => const AsyncValue.data(null);

  Future<WorkBookingModel?> createBooking(WorkBookingInput input) {
    return _run((WorkerHiringRepository repo) => repo.createBooking(input));
  }

  Future<WorkBookingModel?> applyAction({
    required String bookingId,
    required WorkerBookingAction action,
    String? reason,
  }) {
    return _run(
      (WorkerHiringRepository repo) => repo.updateBookingStatus(
        bookingId: bookingId,
        action: action,
        reason: reason,
      ),
      invalidateBookingId: bookingId,
    );
  }

  Future<WorkBookingModel?> _run(
    Future<WorkBookingModel> Function(WorkerHiringRepository repo) action, {
    String? invalidateBookingId,
  }) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<WorkBookingModel?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<WorkBookingModel?>.loading();
    try {
      final WorkBookingModel booking = await action(repo);
      state = AsyncValue<WorkBookingModel?>.data(booking);
      _invalidateBookingLists();
      if (invalidateBookingId != null) {
        ref.invalidate(workBookingProvider(invalidateBookingId));
      }
      return booking;
    } catch (error, stackTrace) {
      state = AsyncValue<WorkBookingModel?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }

  void _invalidateBookingLists() {
    ref.invalidate(myBookingsProvider);
    ref.invalidate(myWorkRequestsProvider);
  }
}

final NotifierProvider<WorkerBookingController, AsyncValue<WorkBookingModel?>>
workerBookingControllerProvider =
    NotifierProvider<WorkerBookingController, AsyncValue<WorkBookingModel?>>(
      WorkerBookingController.new,
    );

/// Orchestrates marking a pending payment as received for the worker.
///
/// While a request is in flight further calls return null without hitting
/// the network, guarding against duplicate taps.
class WorkerPaymentController extends Notifier<AsyncValue<WorkPaymentModel?>> {
  @override
  AsyncValue<WorkPaymentModel?> build() => const AsyncValue.data(null);

  Future<WorkPaymentModel?> markReceived({
    required String bookingId,
    String? confirmationDetails,
  }) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<WorkPaymentModel?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<WorkPaymentModel?>.loading();
    try {
      final WorkPaymentModel payment = await repo.markPaymentReceived(
        bookingId: bookingId,
        confirmationDetails: confirmationDetails,
      );
      state = AsyncValue<WorkPaymentModel?>.data(payment);
      ref.invalidate(workPaymentProvider(bookingId));
      ref.invalidate(myBookingsProvider);
      ref.invalidate(myWorkRequestsProvider);
      return payment;
    } catch (error, stackTrace) {
      state = AsyncValue<WorkPaymentModel?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }
}

final NotifierProvider<WorkerPaymentController, AsyncValue<WorkPaymentModel?>>
workerPaymentControllerProvider =
    NotifierProvider<WorkerPaymentController, AsyncValue<WorkPaymentModel?>>(
      WorkerPaymentController.new,
    );

/// Active Work Hire service categories used by workers and filters.
final FutureProvider<List<WorkCategoryModel>> workCategoriesProvider =
    FutureProvider<List<WorkCategoryModel>>((ref) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) return const <WorkCategoryModel>[];
      return repo.listWorkCategories();
    });

/// Admin category catalogue including inactive rows.
final FutureProvider<List<WorkCategoryModel>> adminWorkCategoriesProvider =
    FutureProvider<List<WorkCategoryModel>>((ref) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) return const <WorkCategoryModel>[];
      return repo.listWorkCategories(activeOnly: false);
    });

/// Signed-in worker's own fixed-price services (active and inactive).
final FutureProvider<List<WorkerServiceModel>> myWorkerServicesProvider =
    FutureProvider<List<WorkerServiceModel>>((ref) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) return const <WorkerServiceModel>[];
      return repo.listMyWorkerServices();
    });

/// Signed-in worker's own availability slots.
final FutureProvider<List<WorkerSlotModel>> myWorkerSlotsProvider =
    FutureProvider<List<WorkerSlotModel>>((ref) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) return const <WorkerSlotModel>[];
      return repo.listMyWorkerSlots();
    });

/// Safe active services for a publicly listed worker.
final publicWorkerServicesProvider =
    FutureProvider.family<List<WorkerServiceModel>, String>((
      ref,
      workerId,
    ) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) return const <WorkerServiceModel>[];
      return repo.listPublicWorkerServices(workerId);
    });

/// Safe future unreserved slots for a publicly listed worker.
final publicWorkerSlotsProvider =
    FutureProvider.family<List<WorkerSlotModel>, String>((ref, workerId) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) return const <WorkerSlotModel>[];
      return repo.listPublicWorkerSlots(workerId);
    });

/// Orchestrates worker service create/update with duplicate-tap guards.
class WorkerServiceController
    extends Notifier<AsyncValue<WorkerServiceModel?>> {
  @override
  AsyncValue<WorkerServiceModel?> build() => const AsyncValue.data(null);

  Future<WorkerServiceModel?> save({
    String? serviceId,
    required WorkerServiceInput input,
  }) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<WorkerServiceModel?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<WorkerServiceModel?>.loading();
    try {
      final WorkerServiceModel saved = serviceId == null
          ? await repo.createMyWorkerService(input)
          : await repo.updateMyWorkerService(serviceId, input);
      state = AsyncValue<WorkerServiceModel?>.data(saved);
      ref.invalidate(myWorkerServicesProvider);
      ref.invalidate(publicWorkerServicesProvider);
      return saved;
    } catch (error, stackTrace) {
      state = AsyncValue<WorkerServiceModel?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }
}

final NotifierProvider<WorkerServiceController, AsyncValue<WorkerServiceModel?>>
workerServiceControllerProvider =
    NotifierProvider<WorkerServiceController, AsyncValue<WorkerServiceModel?>>(
      WorkerServiceController.new,
    );

/// Orchestrates worker slot creation/deactivation with duplicate-tap guards.
class WorkerSlotController extends Notifier<AsyncValue<WorkerSlotModel?>> {
  @override
  AsyncValue<WorkerSlotModel?> build() => const AsyncValue.data(null);

  Future<WorkerSlotModel?> create(WorkerSlotInput input) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<WorkerSlotModel?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<WorkerSlotModel?>.loading();
    try {
      final WorkerSlotModel saved = await repo.createMyWorkerSlot(input);
      state = AsyncValue<WorkerSlotModel?>.data(saved);
      ref.invalidate(myWorkerSlotsProvider);
      ref.invalidate(publicWorkerSlotsProvider);
      return saved;
    } catch (error, stackTrace) {
      state = AsyncValue<WorkerSlotModel?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }

  Future<WorkerSlotModel?> deactivate(String slotId) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<WorkerSlotModel?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<WorkerSlotModel?>.loading();
    try {
      final WorkerSlotModel saved = await repo.deactivateMyWorkerSlot(slotId);
      state = AsyncValue<WorkerSlotModel?>.data(saved);
      ref.invalidate(myWorkerSlotsProvider);
      ref.invalidate(publicWorkerSlotsProvider);
      return saved;
    } catch (error, stackTrace) {
      state = AsyncValue<WorkerSlotModel?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }
}

final NotifierProvider<WorkerSlotController, AsyncValue<WorkerSlotModel?>>
workerSlotControllerProvider =
    NotifierProvider<WorkerSlotController, AsyncValue<WorkerSlotModel?>>(
      WorkerSlotController.new,
    );

/// Admin category create/update with duplicate-tap guards.
class WorkCategoryAdminController
    extends Notifier<AsyncValue<WorkCategoryModel?>> {
  @override
  AsyncValue<WorkCategoryModel?> build() => const AsyncValue.data(null);

  Future<WorkCategoryModel?> create(WorkCategoryInput input) =>
      _run((WorkerHiringRepository repo) => repo.createWorkCategory(input));

  Future<WorkCategoryModel?> update(
    String categoryId,
    WorkCategoryInput input,
  ) => _run(
    (WorkerHiringRepository repo) => repo.updateWorkCategory(categoryId, input),
  );

  Future<WorkCategoryModel?> _run(
    Future<WorkCategoryModel> Function(WorkerHiringRepository repo) action,
  ) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<WorkCategoryModel?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<WorkCategoryModel?>.loading();
    try {
      final WorkCategoryModel saved = await action(repo);
      state = AsyncValue<WorkCategoryModel?>.data(saved);
      ref.invalidate(workCategoriesProvider);
      ref.invalidate(adminWorkCategoriesProvider);
      return saved;
    } catch (error, stackTrace) {
      state = AsyncValue<WorkCategoryModel?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }
}

final NotifierProvider<
  WorkCategoryAdminController,
  AsyncValue<WorkCategoryModel?>
>
workCategoryAdminControllerProvider =
    NotifierProvider<
      WorkCategoryAdminController,
      AsyncValue<WorkCategoryModel?>
    >(WorkCategoryAdminController.new);

enum WorkerSearchStatus { initial, loading, loaded, error }

/// UI state for Find Workers: applied filters, loaded pages and errors.
class WorkerSearchState {
  const WorkerSearchState({
    this.query = const WorkerSearchQuery(),
    this.workers = const <PublicWorkerProfileModel>[],
    this.page = 0,
    this.hasMore = false,
    this.status = WorkerSearchStatus.initial,
    this.isLoadingMore = false,
    this.errorMessage,
    this.loadMoreError,
  });

  static const Object _unset = Object();

  final WorkerSearchQuery query;
  final List<PublicWorkerProfileModel> workers;

  /// Zero-based index of the last successfully loaded page.
  final int page;
  final bool hasMore;
  final WorkerSearchStatus status;
  final bool isLoadingMore;
  final String? errorMessage;
  final String? loadMoreError;

  bool get isInitialLoading =>
      status == WorkerSearchStatus.initial ||
      status == WorkerSearchStatus.loading;

  WorkerSearchState copyWith({
    WorkerSearchQuery? query,
    List<PublicWorkerProfileModel>? workers,
    int? page,
    bool? hasMore,
    WorkerSearchStatus? status,
    bool? isLoadingMore,
    Object? errorMessage = _unset,
    Object? loadMoreError = _unset,
  }) {
    return WorkerSearchState(
      query: query ?? this.query,
      workers: workers ?? this.workers,
      page: page ?? this.page,
      hasMore: hasMore ?? this.hasMore,
      status: status ?? this.status,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
      loadMoreError: identical(loadMoreError, _unset)
          ? this.loadMoreError
          : loadMoreError as String?,
    );
  }
}

/// Paginated public worker search with stale-response protection.
class WorkerSearchController extends Notifier<WorkerSearchState> {
  int _requestToken = 0;

  @override
  WorkerSearchState build() => const WorkerSearchState();

  Future<void> ensureLoaded() async {
    if (state.status != WorkerSearchStatus.initial) return;
    await search(const WorkerSearchQuery());
  }

  Future<void> search(WorkerSearchQuery query) async {
    if (state.status == WorkerSearchStatus.loading && state.query == query) {
      return;
    }
    final int token = ++_requestToken;
    state = WorkerSearchState(query: query, status: WorkerSearchStatus.loading);

    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      if (token != _requestToken) return;
      state = state.copyWith(
        status: WorkerSearchStatus.error,
        errorMessage: 'Supabase is not configured for this build.',
      );
      return;
    }

    try {
      final PublicWorkerSearchResult result = await repo.searchPublicWorkers(
        skill: query.skill,
        locationQuery: query.locationQuery,
        minSalaryPaise: query.minSalaryPaise,
        maxSalaryPaise: query.maxSalaryPaise,
        page: 0,
        pageSize: kWorkerSearchPageSize,
      );
      if (token != _requestToken) return;
      state = state.copyWith(
        workers: result.workers,
        page: 0,
        hasMore: result.hasMore,
        status: WorkerSearchStatus.loaded,
        isLoadingMore: false,
        errorMessage: null,
        loadMoreError: null,
      );
    } catch (error, stackTrace) {
      if (token != _requestToken) return;
      state = state.copyWith(
        status: WorkerSearchStatus.error,
        errorMessage: mapError(error, stackTrace: stackTrace).userMessage,
      );
    }
  }

  Future<void> refresh() async {
    final WorkerSearchQuery query = state.status == WorkerSearchStatus.initial
        ? const WorkerSearchQuery()
        : state.query;
    await search(query);
  }

  Future<void> loadMore() async {
    final WorkerSearchState current = state;
    if (current.status != WorkerSearchStatus.loaded ||
        current.isLoadingMore ||
        !current.hasMore) {
      return;
    }
    final int token = _requestToken;
    final int nextPage = current.page + 1;
    state = current.copyWith(isLoadingMore: true, loadMoreError: null);

    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      if (token != _requestToken) return;
      state = state.copyWith(
        isLoadingMore: false,
        loadMoreError: 'Supabase is not configured for this build.',
      );
      return;
    }

    try {
      final PublicWorkerSearchResult result = await repo.searchPublicWorkers(
        skill: current.query.skill,
        locationQuery: current.query.locationQuery,
        minSalaryPaise: current.query.minSalaryPaise,
        maxSalaryPaise: current.query.maxSalaryPaise,
        page: nextPage,
        pageSize: kWorkerSearchPageSize,
      );
      if (token != _requestToken) return;
      final Set<String> existingIds = state.workers
          .map((PublicWorkerProfileModel worker) => worker.id)
          .toSet();
      final List<PublicWorkerProfileModel> appended = result.workers
          .where(
            (PublicWorkerProfileModel worker) =>
                !existingIds.contains(worker.id),
          )
          .toList(growable: false);
      state = state.copyWith(
        workers: <PublicWorkerProfileModel>[...state.workers, ...appended],
        page: nextPage,
        hasMore: result.hasMore,
        isLoadingMore: false,
        loadMoreError: null,
      );
    } catch (error, stackTrace) {
      if (token != _requestToken) return;
      state = state.copyWith(
        isLoadingMore: false,
        loadMoreError: mapError(error, stackTrace: stackTrace).userMessage,
      );
    }
  }
}

final NotifierProvider<WorkerSearchController, WorkerSearchState>
workerSearchControllerProvider =
    NotifierProvider<WorkerSearchController, WorkerSearchState>(
      WorkerSearchController.new,
    );

// -----------------------------------------------------------------------------
// Phase 3 booking engine providers and controllers
// -----------------------------------------------------------------------------

/// Optional Razorpay plugin seam, overridden in tests to avoid platform
/// channels. Null selects the real `razorpay_flutter` plugin.
final Provider<RazorpayCheckoutSdk?> razorpayCheckoutSdkProvider =
    Provider<RazorpayCheckoutSdk?>((ref) => null);

/// Razorpay test-mode checkout adapter used when a Supabase runtime exists.
///
/// Disposes the adapter (and its plugin listeners) with the provider lifecycle.
final Provider<RazorpayCheckoutGateway> razorpayCheckoutGatewayProvider =
    Provider<RazorpayCheckoutGateway>((ref) {
      final RazorpayCheckoutGateway gateway = RazorpayCheckoutGateway(
        sdk: ref.watch(razorpayCheckoutSdkProvider),
      );
      ref.onDispose(gateway.dispose);
      return gateway;
    });

/// Payment gateway used by the checkout screen.
///
/// A configured Supabase runtime selects the Razorpay test-mode adapter; tests
/// and unconfigured builds keep the deterministic TEST-ONLY
/// [FakeCheckoutGateway]. The backend owns capture/refund decisions either way.
final Provider<WorkPaymentGateway> workPaymentGatewayProvider =
    Provider<WorkPaymentGateway>((ref) {
      if (!ref.watch(supabaseConfiguredProvider)) {
        return FakeCheckoutGateway();
      }
      return ref.watch(razorpayCheckoutGatewayProvider);
    });

typedef WorkQuoteKey = ({String workerId, String serviceId, String slotId});

/// Server-computed quote for a worker/service/slot selection.
final workQuoteProvider = FutureProvider.autoDispose
    .family<WorkQuoteModel, WorkQuoteKey>((ref, WorkQuoteKey key) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) {
        throw const UnexpectedException(cause: 'Supabase is not configured.');
      }
      return repo.previewWorkQuote(
        workerId: key.workerId,
        serviceId: key.serviceId,
        slotId: key.slotId,
      );
    });

/// Orchestrates the atomic quote + reserve submission with duplicate-tap
/// protection.
class WorkReserveController extends Notifier<AsyncValue<WorkBookingModel?>> {
  @override
  AsyncValue<WorkBookingModel?> build() => const AsyncValue.data(null);

  Future<WorkBookingModel?> reserve(WorkBookingReserveInput input) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<WorkBookingModel?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<WorkBookingModel?>.loading();
    try {
      final WorkBookingModel booking = await repo.createPhase3Booking(input);
      state = AsyncValue<WorkBookingModel?>.data(booking);
      ref.invalidate(myBookingsProvider);
      ref.invalidate(myWorkRequestsProvider);
      ref.invalidate(publicWorkerSlotsProvider(input.workerId));
      ref.invalidate(workBookingProvider(booking.id));
      return booking;
    } catch (error, stackTrace) {
      state = AsyncValue<WorkBookingModel?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }

  void clearError() {
    if (state.hasError) state = const AsyncValue<WorkBookingModel?>.data(null);
  }
}

final NotifierProvider<WorkReserveController, AsyncValue<WorkBookingModel?>>
workReserveControllerProvider =
    NotifierProvider<WorkReserveController, AsyncValue<WorkBookingModel?>>(
      WorkReserveController.new,
    );

/// Orchestrates Phase 3 lifecycle actions (accept/reject/cancel/start/
/// mark done/confirm work/open dispute) with duplicate-tap protection.
class WorkBookingEngineController
    extends Notifier<AsyncValue<WorkBookingModel?>> {
  @override
  AsyncValue<WorkBookingModel?> build() => const AsyncValue.data(null);

  Future<WorkBookingModel?> applyAction({
    required String bookingId,
    required BookingEngineAction action,
    String? reason,
    String? requestKey,
    int? expectedVersion,
    DisputeCategory? disputeCategory,
  }) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<WorkBookingModel?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<WorkBookingModel?>.loading();
    try {
      final WorkBookingModel booking = await repo.performPhase3BookingAction(
        bookingId: bookingId,
        action: action,
        reason: reason,
        requestKey: requestKey,
        expectedVersion: expectedVersion,
        disputeCategory: disputeCategory,
      );
      state = AsyncValue<WorkBookingModel?>.data(booking);
      ref.invalidate(workBookingProvider(bookingId));
      ref.invalidate(myBookingsProvider);
      ref.invalidate(myWorkRequestsProvider);
      ref.invalidate(publicWorkerSlotsProvider(booking.workerProfileId));
      return booking;
    } catch (error, stackTrace) {
      state = AsyncValue<WorkBookingModel?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }

  void clearError() {
    if (state.hasError) state = const AsyncValue<WorkBookingModel?>.data(null);
  }
}

final NotifierProvider<
  WorkBookingEngineController,
  AsyncValue<WorkBookingModel?>
>
workBookingEngineControllerProvider =
    NotifierProvider<
      WorkBookingEngineController,
      AsyncValue<WorkBookingModel?>
    >(WorkBookingEngineController.new);

/// Creates or reuses the local test payment attempt for checkout.
class WorkPaymentOrderController
    extends Notifier<AsyncValue<PaymentOrderModel?>> {
  @override
  AsyncValue<PaymentOrderModel?> build() => const AsyncValue.data(null);

  Future<PaymentOrderModel?> createOrder({
    required String bookingId,
    required PaymentPurpose purpose,
    required String requestKey,
  }) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<PaymentOrderModel?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<PaymentOrderModel?>.loading();
    try {
      final PaymentOrderModel order = await repo.createPaymentOrder(
        bookingId: bookingId,
        purpose: purpose,
        requestKey: requestKey,
      );
      state = AsyncValue<PaymentOrderModel?>.data(order);
      ref.invalidate(workBookingProvider(bookingId));
      return order;
    } catch (error, stackTrace) {
      state = AsyncValue<PaymentOrderModel?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }

  /// Phase 4: creates/reuses a test-mode Razorpay order through the
  /// `work-hire-payments` Edge Function. Provider secrets stay server-side.
  Future<PaymentOrderModel?> createGatewayOrder({
    required String bookingId,
    required PaymentPurpose purpose,
    required String requestKey,
  }) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<PaymentOrderModel?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<PaymentOrderModel?>.loading();
    try {
      final PaymentOrderModel order = await repo.createGatewayOrder(
        bookingId: bookingId,
        purpose: purpose,
        requestKey: requestKey,
      );
      state = AsyncValue<PaymentOrderModel?>.data(order);
      ref.invalidate(workBookingProvider(bookingId));
      return order;
    } catch (error, stackTrace) {
      state = AsyncValue<PaymentOrderModel?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }

  void reset() {
    state = const AsyncValue<PaymentOrderModel?>.data(null);
  }
}

final NotifierProvider<
  WorkPaymentOrderController,
  AsyncValue<PaymentOrderModel?>
>
workPaymentOrderControllerProvider =
    NotifierProvider<
      WorkPaymentOrderController,
      AsyncValue<PaymentOrderModel?>
    >(WorkPaymentOrderController.new);

/// Submits the TEST-ONLY gateway callback outcome to the server for
/// authoritative verification (the client callback is never trusted alone).
class WorkPaymentEngineController
    extends Notifier<AsyncValue<PaymentConfirmationResult?>> {
  @override
  AsyncValue<PaymentConfirmationResult?> build() => const AsyncValue.data(null);

  Future<PaymentConfirmationResult?> confirm({
    required String bookingId,
    required String attemptId,
    required FakePaymentOutcome outcome,
    required String requestKey,
  }) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<PaymentConfirmationResult?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<PaymentConfirmationResult?>.loading();
    try {
      final PaymentConfirmationResult result = await repo.confirmFakePayment(
        bookingId: bookingId,
        attemptId: attemptId,
        outcome: outcome,
        requestKey: requestKey,
      );
      state = AsyncValue<PaymentConfirmationResult?>.data(result);
      ref.invalidate(workBookingProvider(bookingId));
      ref.invalidate(myBookingsProvider);
      ref.invalidate(myWorkRequestsProvider);
      ref.invalidate(publicWorkerSlotsProvider(result.booking.workerProfileId));
      return result;
    } catch (error, stackTrace) {
      state = AsyncValue<PaymentConfirmationResult?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }

  /// Phase 4: submits Razorpay checkout fields for server-side signature and
  /// capture verification. The SDK callback alone is never trusted.
  Future<PaymentConfirmationResult?> verify({
    required String bookingId,
    required String attemptId,
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
    required String requestKey,
  }) async {
    return _run(
      (WorkerHiringRepository repo) => repo.verifyGatewayPayment(
        bookingId: bookingId,
        attemptId: attemptId,
        razorpayOrderId: razorpayOrderId,
        razorpayPaymentId: razorpayPaymentId,
        razorpaySignature: razorpaySignature,
        requestKey: requestKey,
      ),
    );
  }

  /// Phase 4: asks the backend to reconcile an attempt with the provider
  /// (lost/failed/external-wallet/unknown callback or app resume).
  Future<PaymentConfirmationResult?> reconcile({
    required String bookingId,
    required String attemptId,
    required String requestKey,
  }) async {
    return _run(
      (WorkerHiringRepository repo) => repo.reconcileGatewayPayment(
        bookingId: bookingId,
        attemptId: attemptId,
        requestKey: requestKey,
      ),
    );
  }

  Future<PaymentConfirmationResult?> _run(
    Future<PaymentConfirmationResult> Function(WorkerHiringRepository repo)
    action,
  ) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<PaymentConfirmationResult?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<PaymentConfirmationResult?>.loading();
    try {
      final PaymentConfirmationResult result = await action(repo);
      state = AsyncValue<PaymentConfirmationResult?>.data(result);
      ref.invalidate(workBookingProvider(result.booking.id));
      ref.invalidate(myBookingsProvider);
      ref.invalidate(myWorkRequestsProvider);
      ref.invalidate(publicWorkerSlotsProvider(result.booking.workerProfileId));
      return result;
    } catch (error, stackTrace) {
      state = AsyncValue<PaymentConfirmationResult?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }

  void reset() {
    state = const AsyncValue<PaymentConfirmationResult?>.data(null);
  }
}

final NotifierProvider<
  WorkPaymentEngineController,
  AsyncValue<PaymentConfirmationResult?>
>
workPaymentEngineControllerProvider =
    NotifierProvider<
      WorkPaymentEngineController,
      AsyncValue<PaymentConfirmationResult?>
    >(WorkPaymentEngineController.new);

/// Sweeps due holds/acceptance deadlines. Callable from booking screens and a
/// future periodic refresh.
class WorkBookingExpiryController extends Notifier<AsyncValue<int>> {
  @override
  AsyncValue<int> build() => const AsyncValue.data(0);

  Future<int?> expireDue() async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) return 0;
    state = const AsyncValue<int>.loading();
    try {
      final int expired = await repo.expireDueBookings();
      state = AsyncValue<int>.data(expired);
      if (expired > 0) {
        ref.invalidate(workBookingProvider);
        ref.invalidate(myBookingsProvider);
        ref.invalidate(myWorkRequestsProvider);
      }
      return expired;
    } catch (error, stackTrace) {
      state = AsyncValue<int>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return 0;
    }
  }
}

final NotifierProvider<WorkBookingExpiryController, AsyncValue<int>>
workBookingExpiryControllerProvider =
    NotifierProvider<WorkBookingExpiryController, AsyncValue<int>>(
      WorkBookingExpiryController.new,
    );

/// Admin-only placeholder for resolving a dispute as CANCEL or COMPLETE.
class WorkDisputeAdminController
    extends Notifier<AsyncValue<WorkBookingModel?>> {
  @override
  AsyncValue<WorkBookingModel?> build() => const AsyncValue.data(null);

  Future<WorkBookingModel?> resolve({
    required String disputeId,
    required DisputeResolutionOutcome outcome,
    required String resolution,
  }) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<WorkBookingModel?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<WorkBookingModel?>.loading();
    try {
      final WorkBookingModel booking = await repo.resolveDispute(
        disputeId: disputeId,
        outcome: outcome,
        resolution: resolution,
      );
      state = AsyncValue<WorkBookingModel?>.data(booking);
      ref.invalidate(workBookingProvider);
      ref.invalidate(myBookingsProvider);
      ref.invalidate(myWorkRequestsProvider);
      return booking;
    } catch (error, stackTrace) {
      state = AsyncValue<WorkBookingModel?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }

  void clearError() {
    if (state.hasError) state = const AsyncValue<WorkBookingModel?>.data(null);
  }
}

final NotifierProvider<
  WorkDisputeAdminController,
  AsyncValue<WorkBookingModel?>
>
workDisputeAdminControllerProvider =
    NotifierProvider<WorkDisputeAdminController, AsyncValue<WorkBookingModel?>>(
      WorkDisputeAdminController.new,
    );

// -----------------------------------------------------------------------------
// Phase 5 admin support, payments, refunds, disputes, payouts and audit
// -----------------------------------------------------------------------------

/// Server-resolved admin identity and least-privilege permissions.
final FutureProvider<AdminContext> adminContextProvider =
    FutureProvider<AdminContext>((ref) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) return AdminContext.signedOut;
      return repo.getAdminContext();
    }, retry: (_, _) => null);

typedef AdminBookingsQuery = ({String? status, String? query});

/// Permission-gated booking support list (`booking.support`).
final adminBookingsProvider = FutureProvider.autoDispose
    .family<AdminBookingListResult, AdminBookingsQuery>((ref, query) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) {
        throw const UnexpectedException(cause: 'Supabase is not configured.');
      }
      return repo.adminListBookings(status: query.status, query: query.query);
    });

/// Booking support detail with server-scoped private fields.
final adminBookingDetailProvider = FutureProvider.autoDispose
    .family<AdminBookingDetail, String>((ref, bookingId) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) {
        throw const UnexpectedException(cause: 'Supabase is not configured.');
      }
      return repo.adminGetBookingDetail(bookingId);
    });

/// Payments list (`payment.reconcile`), keyed by status filter or `''` for all.
final adminPaymentsProvider = FutureProvider.autoDispose
    .family<AdminPaymentListResult, String>((ref, status) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) {
        throw const UnexpectedException(cause: 'Supabase is not configured.');
      }
      return repo.adminListPayments(status: status.isEmpty ? null : status);
    });

/// Reconciliation cases (`payment.reconcile`), keyed by status.
final adminReconciliationCasesProvider = FutureProvider.autoDispose
    .family<AdminReconciliationCaseListResult, String>((ref, status) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) {
        throw const UnexpectedException(cause: 'Supabase is not configured.');
      }
      return repo.adminListReconciliationCases(status: status);
    });

/// Refund obligations list (`refund.request`, `refund.approve` or
/// `payment.reconcile`), keyed by status filter or `''` for all.
final adminRefundsProvider = FutureProvider.autoDispose
    .family<AdminRefundListResult, String>((ref, status) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) {
        throw const UnexpectedException(cause: 'Supabase is not configured.');
      }
      return repo.adminListRefunds(status: status.isEmpty ? null : status);
    });

/// Dispute support queue (`booking.support`), keyed by status filter.
final adminDisputesProvider = FutureProvider.autoDispose
    .family<AdminDisputeListResult, String>((ref, status) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) {
        throw const UnexpectedException(cause: 'Supabase is not configured.');
      }
      return repo.adminListDisputes(status: status.isEmpty ? null : status);
    });

/// Read-only payout readiness projection (`payment.reconcile`).
final FutureProvider<AdminPayoutReadiness> adminPayoutReadinessProvider =
    FutureProvider<AdminPayoutReadiness>((ref) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) {
        throw const UnexpectedException(cause: 'Supabase is not configured.');
      }
      return repo.adminListPayoutReadiness();
    });

/// First page of the redacted audit log (`audit.read`).
final FutureProvider<AdminAuditLogResult> adminAuditLogProvider =
    FutureProvider<AdminAuditLogResult>((ref) async {
      final WorkerHiringRepository? repo = ref.watch(
        workerHiringRepositoryProvider,
      );
      if (repo == null) {
        throw const UnexpectedException(cause: 'Supabase is not configured.');
      }
      return repo.adminListAuditLog();
    });

/// Runs permission-gated admin mutations with duplicate-tap protection and
/// safe error mapping. Server-side RPCs remain authoritative and audit every
/// accepted change.
class WorkHireAdminActionController extends Notifier<AsyncValue<Object?>> {
  @override
  AsyncValue<Object?> build() => const AsyncValue.data(null);

  Future<T?> _run<T>(
    Future<T> Function(WorkerHiringRepository repo) action,
  ) async {
    if (state.isLoading) return null;
    final WorkerHiringRepository? repo = ref.read(
      workerHiringRepositoryProvider,
    );
    if (repo == null) {
      state = AsyncValue<Object?>.error(
        const UnexpectedException(cause: 'Supabase is not configured.'),
        StackTrace.current,
      );
      return null;
    }
    state = const AsyncValue<Object?>.loading();
    try {
      final T result = await action(repo);
      state = AsyncValue<Object?>.data(result);
      return result;
    } catch (error, stackTrace) {
      state = AsyncValue<Object?>.error(
        mapError(error, stackTrace: stackTrace),
        stackTrace,
      );
      return null;
    }
  }

  Future<RefundRequestResult?> requestRefund({
    required String bookingId,
    required int amountPaise,
    required String reason,
    required String requestKey,
  }) async {
    final RefundRequestResult? result = await _run(
      (WorkerHiringRepository repo) => repo.requestAdminRefund(
        bookingId: bookingId,
        amountPaise: amountPaise,
        reason: reason,
        requestKey: requestKey,
      ),
    );
    if (result != null) {
      ref.invalidate(adminBookingDetailProvider(bookingId));
      ref.invalidate(adminBookingsProvider);
      ref.invalidate(adminRefundsProvider);
    }
    return result;
  }

  Future<AdminRefundApprovalResult?> approveRefund({
    required String refundId,
    String? note,
    String? correlationId,
  }) async {
    final AdminRefundApprovalResult? result = await _run(
      (WorkerHiringRepository repo) => repo.adminApproveRefund(
        refundId: refundId,
        note: note,
        correlationId: correlationId,
      ),
    );
    if (result != null) {
      ref.invalidate(adminRefundsProvider);
      ref.invalidate(adminBookingsProvider);
      if (result.bookingId.isNotEmpty) {
        ref.invalidate(adminBookingDetailProvider(result.bookingId));
      }
    }
    return result;
  }

  Future<AdminReconciliationCase?> resolveReconciliationCase({
    required String caseId,
    required String note,
    String? correlationId,
  }) async {
    final AdminReconciliationCase? result = await _run(
      (WorkerHiringRepository repo) => repo.adminResolveReconciliationCase(
        caseId: caseId,
        note: note,
        correlationId: correlationId,
      ),
    );
    if (result != null) {
      ref.invalidate(adminReconciliationCasesProvider);
      ref.invalidate(adminPaymentsProvider);
      ref.invalidate(adminBookingDetailProvider(result.bookingId));
    }
    return result;
  }

  Future<AdminDisputeItem?> assignDispute({
    required String disputeId,
    String? assigneeId,
    String? correlationId,
  }) async {
    final AdminDisputeItem? result = await _run(
      (WorkerHiringRepository repo) => repo.adminAssignDispute(
        disputeId: disputeId,
        assigneeId: assigneeId,
        correlationId: correlationId,
      ),
    );
    if (result != null) {
      ref.invalidate(adminDisputesProvider);
      if (result.bookingId.isNotEmpty) {
        ref.invalidate(adminBookingDetailProvider(result.bookingId));
      }
    }
    return result;
  }

  Future<WorkBookingModel?> resolveDispute({
    required String disputeId,
    required DisputeResolutionOutcome outcome,
    required String resolution,
  }) async {
    final WorkBookingModel? result = await _run(
      (WorkerHiringRepository repo) => repo.resolveDispute(
        disputeId: disputeId,
        outcome: outcome,
        resolution: resolution,
      ),
    );
    if (result != null) {
      ref.invalidate(adminDisputesProvider);
      ref.invalidate(adminBookingsProvider);
      ref.invalidate(adminBookingDetailProvider(result.id));
    }
    return result;
  }
}

final NotifierProvider<WorkHireAdminActionController, AsyncValue<Object?>>
workHireAdminActionControllerProvider =
    NotifierProvider<WorkHireAdminActionController, AsyncValue<Object?>>(
      WorkHireAdminActionController.new,
    );

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/app_exception.dart';
import '../../../../core/errors/error_mapper.dart';
import '../../../../core/providers/supabase_provider.dart';
import '../../data/models/worker_profile_model.dart';
import '../../data/repositories/supabase_worker_hiring_repository.dart';
import '../../data/repositories/worker_hiring_repository.dart';
import '../../domain/worker_profile_input.dart';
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

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/models/enums.dart';
import '../../../auth/data/models/profile_model.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../../auth/data/repositories/profile_repository.dart';
import '../../../auth/data/repositories/address_repository.dart';
import '../../../auth/data/repositories/supabase_address_repository.dart';
import '../../../auth/data/repositories/supabase_auth_repository.dart';
import '../../../auth/data/repositories/supabase_profile_repository.dart';
import '../../../../core/providers/supabase_provider.dart';

/// Provides the address repository.
final Provider<AddressRepository?> addressRepositoryProvider =
    Provider<AddressRepository?>((ref) {
      final SupabaseClient? client = ref.watch(supabaseClientProvider);
      if (client == null) return null;
      return SupabaseAddressRepository(client: client);
    });

/// Provides the profile repository.
final Provider<ProfileRepository?> profileRepositoryProvider =
    Provider<ProfileRepository?>((ref) {
      final SupabaseClient? client = ref.watch(supabaseClientProvider);
      if (client == null) return null;
      return SupabaseProfileRepository(client: client);
    });

/// Provides the auth repository.
final Provider<AuthRepository?>
authRepositoryProvider = Provider<AuthRepository?>((ref) {
  final SupabaseClient? client = ref.watch(supabaseClientProvider);
  final ProfileRepository? profileRepo = ref.watch(profileRepositoryProvider);
  if (client == null || profileRepo == null) return null;
  return SupabaseAuthRepository(client: client, profileRepository: profileRepo);
});

/// Notifier for auth state (current profile).
class AuthNotifier extends Notifier<AsyncValue<ProfileModel?>> {
  AuthRepository? get _authRepository => ref.read(authRepositoryProvider);
  ProfileRepository? get _profileRepository =>
      ref.read(profileRepositoryProvider);

  @override
  AsyncValue<ProfileModel?> build() {
    final String? userId = _authRepository?.currentUserId;
    if (userId == null) {
      return const AsyncValue.data(null);
    }
    // Load profile asynchronously.
    _loadProfile(userId);
    return const AsyncValue.loading();
  }

  Future<void> _loadProfile(String userId) async {
    try {
      final ProfileModel? profile = await _profileRepository?.getProfile(
        userId,
      );
      state = AsyncValue.data(profile);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    final authRepo = _authRepository;
    if (authRepo == null) {
      state = AsyncValue.error(
        Exception(
          'Supabase is not configured. Create env/dev.json with your SUPABASE_URL and SUPABASE_ANON_KEY.',
        ),
        StackTrace.current,
      );
      return;
    }
    state = const AsyncValue.loading();
    try {
      final ProfileModel profile = await authRepo.signUp(
        email: email,
        password: password,
        fullName: fullName,
      );
      state = AsyncValue.data(profile);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> signIn({required String email, required String password}) async {
    final authRepo = _authRepository;
    if (authRepo == null) {
      state = AsyncValue.error(
        Exception(
          'Supabase is not configured. Create env/dev.json with your SUPABASE_URL and SUPABASE_ANON_KEY.',
        ),
        StackTrace.current,
      );
      return;
    }
    state = const AsyncValue.loading();
    try {
      final ProfileModel profile = await authRepo.signIn(
        email: email,
        password: password,
      );
      state = AsyncValue.data(profile);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> signOut() async {
    await _authRepository?.signOut();
    state = const AsyncValue.data(null);
  }

  Future<void> resetPassword({required String email}) async {
    final authRepo = _authRepository;
    if (authRepo == null) {
      throw Exception('Supabase is not configured.');
    }
    await authRepo.resetPassword(email: email);
  }

  Future<void> deactivateAccount() async {
    final authRepo = _authRepository;
    final profileRepo = _profileRepository;
    final userId = _authRepository?.currentUserId;
    if (authRepo == null || profileRepo == null || userId == null) {
      throw Exception('Supabase is not configured or user is not signed in.');
    }
    // Soft-delete the profile (mark inactive) instead of hard deleting from auth
    await profileRepo.deactivateProfile(userId);
    // Sign out the user
    await authRepo.signOut();
    state = const AsyncValue.data(null);
  }

  bool get isAdmin => state.value?.role == UserRole.admin;
}

final NotifierProvider<AuthNotifier, AsyncValue<ProfileModel?>>
authNotifierProvider =
    NotifierProvider<AuthNotifier, AsyncValue<ProfileModel?>>(AuthNotifier.new);

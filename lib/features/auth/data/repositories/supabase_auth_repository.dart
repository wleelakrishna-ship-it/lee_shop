// ignore_for_file: prefer_initializing_formals

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/app_exception.dart';
import '../../../../core/models/enums.dart';
import '../models/profile_model.dart';
import 'auth_repository.dart';
import 'profile_repository.dart';

/// Supabase implementation of [AuthRepository].
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository({
    required SupabaseClient client,
    required ProfileRepository profileRepository,
  }) : _client = client,
       _profileRepository = profileRepository;

  final SupabaseClient _client;
  final ProfileRepository _profileRepository;

  @override
  String? get currentUserId => _client.auth.currentUser?.id;

  @override
  Stream<String?> get authStateChanges =>
      _client.auth.onAuthStateChange.map((event) => event.session?.user.id);

  @override
  Future<ProfileModel> signUp({
    required String email,
    required String password,
    required String fullName,
  }) async {
    try {
      final AuthResponse response = await _client.auth.signUp(
        email: email,
        password: password,
        data: {'full_name': fullName},
      );

      final User? user = response.user;
      if (user == null) {
        throw const AuthFailureException('Sign up failed. Please try again.');
      }

      // If email confirmation is enabled, no session is returned yet.
      if (response.session == null) {
        throw const AuthFailureException(
          'Account created. Check your email to confirm it, then sign in.',
        );
      }

      ProfileModel? profile = await _profileRepository.getProfile(user.id);
      profile ??= await _profileRepository.createProfile(
        id: user.id,
        fullName: fullName,
        role: UserRole.customer,
      );
      return profile;
    } on AuthException catch (e) {
      throw AuthFailureException(_friendlyAuthMessage(e.message), cause: e);
    }
  }

  @override
  Future<ProfileModel> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final AuthResponse response = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );

      final User? user = response.user;
      if (user == null) {
        throw const AuthFailureException('Sign in failed. Please try again.');
      }

      // Load profile; if it fails, still allow sign-in with a default profile.
      ProfileModel? profile;
      try {
        profile = await _profileRepository.getProfile(user.id);
      } catch (_) {
        profile = null;
      }
      profile ??= await _profileRepository.createProfile(
        id: user.id,
        fullName: user.userMetadata?['full_name'] as String? ?? '',
        role: UserRole.customer,
      );
      return profile;
    } on AuthException catch (e) {
      throw AuthFailureException(_friendlyAuthMessage(e.message), cause: e);
    }
  }

  @override
  Future<void> signOut() async {
    await _client.auth.signOut();
  }

  @override
  Future<void> resetPassword({required String email}) async {
    try {
      // No redirectTo — Supabase uses the project's Site URL from
      // Authentication → URL Configuration → Site URL.
      await _client.auth.resetPasswordForEmail(email.trim());
    } on AuthException catch (e) {
      throw AuthFailureException(_friendlyAuthMessage(e.message), cause: e);
    }
  }

  String _friendlyAuthMessage(String message) {
    final String lower = message.toLowerCase();
    if (lower.contains('invalid login')) {
      return 'Incorrect email or password.';
    }
    if (lower.contains('email not confirmed')) {
      return 'Please confirm your email before signing in.';
    }
    if (lower.contains('already registered') ||
        lower.contains('already exists')) {
      return 'An account with this email already exists. Try signing in.';
    }
    if (lower.contains('email_address_invalid') ||
        lower.contains('is invalid')) {
      return 'Please enter a valid email address (e.g. you@gmail.com).';
    }
    if (lower.contains('password')) {
      return 'Password is too weak. Use at least 6 characters.';
    }
    return message;
  }
}

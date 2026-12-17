import '../models/profile_model.dart';

/// Contract for authentication operations.
abstract class AuthRepository {
  /// Current authenticated user id, or null.
  String? get currentUserId;

  /// Stream of auth state changes (user id or null).
  Stream<String?> get authStateChanges;

  /// Sign up with email and password. Returns the created profile.
  Future<ProfileModel> signUp({
    required String email,
    required String password,
    required String fullName,
  });

  /// Sign in with email and password.
  Future<ProfileModel> signIn({
    required String email,
    required String password,
  });

  /// Sign out the current user.
  Future<void> signOut();

  /// Send a password reset email to the given address.
  Future<void> resetPassword({required String email});
}

import '../../../../core/models/enums.dart';
import '../models/profile_model.dart';

/// Contract for profile data access.
abstract class ProfileRepository {
  /// Fetches the profile for the given user id.
  Future<ProfileModel?> getProfile(String userId);

  /// Creates a new profile (fallback when trigger doesn't fire).
  Future<ProfileModel> createProfile({
    required String id,
    required String fullName,
    required UserRole role,
  });

  /// Updates the profile fields.
  Future<ProfileModel> updateProfile(ProfileModel profile);

  /// Returns whether the current user is an admin.
  Future<bool> isAdmin();

  /// Returns all profiles with the admin role.
  Future<List<ProfileModel>> getAdminProfiles();

  /// Deactivates (soft-deletes) the profile for the given user id.
  Future<void> deactivateProfile(String userId);
}

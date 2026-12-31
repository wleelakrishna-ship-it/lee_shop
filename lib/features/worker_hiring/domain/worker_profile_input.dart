import 'worker_skills.dart';
import 'worker_verification_status.dart';

/// Stored description used when the worker leaves the optional description
/// empty. The database requires at least 5 characters.
const String kEmptyWorkerDescriptionPlaceholder = 'No description provided.';

/// Validated, client-side worker profile data.
///
/// This is only what the worker types. Ownership, verification status and
/// review metadata are decided by the database triggers and RLS policies, so
/// they are never included in [toRow].
class WorkerProfileInput {
  const WorkerProfileInput({
    required this.fullName,
    required this.mobileNumber,
    required this.primarySkill,
    required this.description,
    required this.expectedDailySalaryPaise,
    required this.workLocation,
    this.additionalSkills = const <String>[],
    this.workingType,
    this.profilePhotoPath,
    this.yearsExperience,
    this.isAvailable = true,
  });

  final String fullName;

  /// 10-digit Indian mobile number (digits only, starting with 6-9).
  final String mobileNumber;
  final String primarySkill;
  final List<String> additionalSkills;
  final String description;

  /// Selected working type: `Part Time` or `Full Time`.
  final String? workingType;

  /// Integer paise; never store or compare rupees as a double.
  final int expectedDailySalaryPaise;
  final String workLocation;

  /// Storage path inside the `work-hire-photos` bucket (`<uid>/<file>`).
  final String? profilePhotoPath;
  final int? yearsExperience;
  final bool isAvailable;

  /// Column map for `public.worker_profiles` insert/update.
  ///
  /// Deliberately excludes `user_id`, `verification_status`, `status_reason`
  /// and review columns so the client can never dictate them.
  Map<String, dynamic> toRow() {
    final String trimmedDescription = description.trim();
    final String? type = workingType?.trim();
    return <String, dynamic>{
      'full_name': fullName,
      'mobile_number': mobileNumber,
      'primary_skill': primarySkill,
      'additional_skills': <String>[
        ...withoutWorkingTypeMarkers(additionalSkills),
        if (type != null && type.isNotEmpty) encodeWorkerWorkingType(type),
      ],
      'description': trimmedDescription.isEmpty
          ? kEmptyWorkerDescriptionPlaceholder
          : trimmedDescription,
      'expected_daily_salary_paise': expectedDailySalaryPaise,
      'work_location': workLocation,
      'profile_photo_path': profilePhotoPath,
      'years_experience': yearsExperience,
      'is_available': isAvailable,
    };
  }
}

/// Administrative verification actions applied to a worker profile.
enum WorkerAdminAction {
  approve('APPROVED'),
  reject('REJECTED'),
  suspend('SUSPENDED');

  const WorkerAdminAction(this.targetStatusValue);

  final String targetStatusValue;

  WorkerVerificationStatus get targetStatus =>
      WorkerVerificationStatus.fromDb(targetStatusValue);
}

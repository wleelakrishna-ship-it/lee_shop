import '../../domain/worker_skills.dart';
import '../../domain/worker_verification_status.dart';

/// A worker's marketplace profile.
///
/// Mirrors `public.worker_profiles` (and the public columns of
/// `public.worker_public_profiles`). Parsing is defensive: missing optional
/// fields never throw and an unrecognised status becomes
/// [WorkerVerificationStatus.unknown].
class WorkerProfileModel {
  const WorkerProfileModel({
    required this.id,
    required this.userId,
    required this.fullName,
    required this.mobileNumber,
    required this.primarySkill,
    this.additionalSkills = const <String>[],
    this.workingType,
    required this.description,
    required this.expectedDailySalaryPaise,
    required this.workLocation,
    this.profilePhotoPath,
    this.yearsExperience,
    required this.isAvailable,
    required this.status,
    this.statusReason,
    this.reviewedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  static const Object _unset = Object();

  final String id;
  final String userId;
  final String fullName;

  /// Private contact number; never exposed through the public listing view.
  final String mobileNumber;
  final String primarySkill;
  final List<String> additionalSkills;

  /// Working type selected by the worker (`Part Time` or `Full Time`).
  final String? workingType;
  final String description;

  /// Integer paise.
  final int expectedDailySalaryPaise;
  final String workLocation;

  /// Storage path inside the `work-hire-photos` bucket.
  final String? profilePhotoPath;
  final int? yearsExperience;
  final bool isAvailable;
  final WorkerVerificationStatus status;

  /// Worker-visible rejection/suspension reason (never internal notes).
  final String? statusReason;
  final DateTime? reviewedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Whether the worker may edit this profile.
  bool get canEdit => status.canEdit;

  /// Whether this profile is visible in the public listing view.
  bool get isVisiblePublicly => status.isPublic && isAvailable;

  factory WorkerProfileModel.fromJson(Map<String, dynamic> json) {
    final List<String> rawAdditionalSkills = _stringList(
      json['additional_skills'],
    );
    final String? storedWorkingType = (json['working_type'] as String?)?.trim();
    return WorkerProfileModel(
      id: json['id'] as String? ?? '',
      userId: json['user_id'] as String? ?? '',
      fullName: json['full_name'] as String? ?? '',
      mobileNumber: json['mobile_number'] as String? ?? '',
      primarySkill: json['primary_skill'] as String? ?? '',
      additionalSkills: withoutWorkingTypeMarkers(rawAdditionalSkills),
      workingType: storedWorkingType != null && storedWorkingType.isNotEmpty
          ? storedWorkingType
          : decodeWorkerWorkingType(rawAdditionalSkills),
      description: json['description'] as String? ?? '',
      expectedDailySalaryPaise:
          (json['expected_daily_salary_paise'] as num?)?.toInt() ?? 0,
      workLocation: json['work_location'] as String? ?? '',
      profilePhotoPath: json['profile_photo_path'] as String?,
      yearsExperience: (json['years_experience'] as num?)?.toInt(),
      isAvailable: json['is_available'] as bool? ?? false,
      status: WorkerVerificationStatus.fromDb(
        json['verification_status'] as String?,
      ),
      statusReason: json['status_reason'] as String?,
      reviewedAt: _parseDate(json['reviewed_at']),
      createdAt: _parseDate(json['created_at']) ?? DateTime.now(),
      updatedAt: _parseDate(json['updated_at']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'user_id': userId,
    'full_name': fullName,
    'mobile_number': mobileNumber,
    'primary_skill': primarySkill,
    'additional_skills': <String>[
      ...withoutWorkingTypeMarkers(additionalSkills),
      if (workingType != null && workingType!.trim().isNotEmpty)
        encodeWorkerWorkingType(workingType!.trim()),
    ],
    'working_type': workingType,
    'description': description,
    'expected_daily_salary_paise': expectedDailySalaryPaise,
    'work_location': workLocation,
    'profile_photo_path': profilePhotoPath,
    'years_experience': yearsExperience,
    'is_available': isAvailable,
    'verification_status': status.dbValue,
    'status_reason': statusReason,
    'reviewed_at': reviewedAt?.toIso8601String(),
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  WorkerProfileModel copyWith({
    String? fullName,
    String? mobileNumber,
    String? primarySkill,
    List<String>? additionalSkills,
    Object? workingType = _unset,
    String? description,
    int? expectedDailySalaryPaise,
    String? workLocation,
    Object? profilePhotoPath = _unset,
    Object? yearsExperience = _unset,
    bool? isAvailable,
    WorkerVerificationStatus? status,
    Object? statusReason = _unset,
    Object? reviewedAt = _unset,
    DateTime? updatedAt,
  }) {
    return WorkerProfileModel(
      id: id,
      userId: userId,
      fullName: fullName ?? this.fullName,
      mobileNumber: mobileNumber ?? this.mobileNumber,
      primarySkill: primarySkill ?? this.primarySkill,
      additionalSkills: additionalSkills ?? this.additionalSkills,
      workingType: identical(workingType, _unset)
          ? this.workingType
          : workingType as String?,
      description: description ?? this.description,
      expectedDailySalaryPaise:
          expectedDailySalaryPaise ?? this.expectedDailySalaryPaise,
      workLocation: workLocation ?? this.workLocation,
      profilePhotoPath: identical(profilePhotoPath, _unset)
          ? this.profilePhotoPath
          : profilePhotoPath as String?,
      yearsExperience: identical(yearsExperience, _unset)
          ? this.yearsExperience
          : yearsExperience as int?,
      isAvailable: isAvailable ?? this.isAvailable,
      status: status ?? this.status,
      statusReason: identical(statusReason, _unset)
          ? this.statusReason
          : statusReason as String?,
      reviewedAt: identical(reviewedAt, _unset)
          ? this.reviewedAt
          : reviewedAt as DateTime?,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  static DateTime? _parseDate(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toUtc();
  }

  static List<String> _stringList(Object? value) {
    if (value is! List) return const <String>[];
    return value.whereType<String>().toList(growable: false);
  }
}

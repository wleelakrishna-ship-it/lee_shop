import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_profile_model.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_profile_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_verification_status.dart';

void main() {
  group('WorkerProfileModel', () {
    test('parses a full worker_profiles row', () {
      final WorkerProfileModel profile = WorkerProfileModel.fromJson(
        <String, dynamic>{
          'id': 'w1',
          'user_id': 'u1',
          'full_name': 'Ravi Kumar',
          'mobile_number': '9876543210',
          'primary_skill': 'Electrician',
          'additional_skills': <String>['Plumber', 'Painter'],
          'description': 'Synthetic description for wiring work.',
          'expected_daily_salary_paise': 80000,
          'work_location': 'Chennai',
          'profile_photo_path': 'u1/123.jpg',
          'years_experience': 5,
          'is_available': true,
          'verification_status': 'APPROVED',
          'status_reason': null,
          'reviewed_at': '2026-01-02T10:00:00Z',
          'created_at': '2026-01-01T09:00:00Z',
          'updated_at': '2026-01-02T10:00:00Z',
        },
      );

      expect(profile.id, 'w1');
      expect(profile.userId, 'u1');
      expect(profile.fullName, 'Ravi Kumar');
      expect(profile.mobileNumber, '9876543210');
      expect(profile.primarySkill, 'Electrician');
      expect(profile.additionalSkills, <String>['Plumber', 'Painter']);
      expect(profile.expectedDailySalaryPaise, 80000);
      expect(profile.workLocation, 'Chennai');
      expect(profile.profilePhotoPath, 'u1/123.jpg');
      expect(profile.yearsExperience, 5);
      expect(profile.isAvailable, isTrue);
      expect(profile.status, WorkerVerificationStatus.approved);
      expect(profile.isVisiblePublicly, isTrue);
      expect(profile.reviewedAt, DateTime.utc(2026, 1, 2, 10));
      expect(profile.canEdit, isTrue);
    });

    test('tolerates missing optional fields and unknown status', () {
      final WorkerProfileModel profile = WorkerProfileModel.fromJson(
        <String, dynamic>{
          'id': 'w2',
          'verification_status': 'SOMETHING_NEW',
          'created_at': 'not-a-date',
        },
      );

      expect(profile.fullName, '');
      expect(profile.mobileNumber, '');
      expect(profile.primarySkill, '');
      expect(profile.additionalSkills, isEmpty);
      expect(profile.expectedDailySalaryPaise, 0);
      expect(profile.workLocation, '');
      expect(profile.profilePhotoPath, isNull);
      expect(profile.yearsExperience, isNull);
      expect(profile.isAvailable, isFalse);
      expect(profile.status, WorkerVerificationStatus.unknown);
      expect(profile.statusReason, isNull);
      expect(profile.isVisiblePublicly, isFalse);
      expect(profile.canEdit, isFalse);
      expect(profile.reviewedAt, isNull);
    });

    test('parses working type marker and strips it from additional skills', () {
      final WorkerProfileModel profile = WorkerProfileModel.fromJson(
        <String, dynamic>{
          'id': 'w1',
          'user_id': 'u1',
          'primary_skill': 'Electrician',
          'additional_skills': <String>['working_type:Full Time'],
        },
      );

      expect(profile.workingType, 'Full Time');
      expect(profile.additionalSkills, isEmpty);
      expect(profile.toJson()['additional_skills'], <String>[
        'working_type:Full Time',
      ]);
    });

    test('round-trips through toJson and copyWith clears nullable fields', () {
      final DateTime now = DateTime.utc(2026, 1, 1);
      final WorkerProfileModel profile = WorkerProfileModel(
        id: 'w3',
        userId: 'u3',
        fullName: 'Meena',
        mobileNumber: '9000000000',
        primarySkill: 'Painter',
        additionalSkills: const <String>['Cleaning'],
        description: 'Interior and exterior painting work.',
        expectedDailySalaryPaise: 90000,
        workLocation: 'Madurai',
        profilePhotoPath: 'u3/photo.jpg',
        yearsExperience: 2,
        isAvailable: true,
        status: WorkerVerificationStatus.rejected,
        statusReason: 'Add a clearer photo',
        createdAt: now,
        updatedAt: now,
      );

      final Map<String, dynamic> json = profile.toJson();
      expect(json['verification_status'], 'REJECTED');
      expect(json['status_reason'], 'Add a clearer photo');
      expect(json['expected_daily_salary_paise'], 90000);

      final WorkerProfileModel parsed = WorkerProfileModel.fromJson(json);
      expect(parsed.status, WorkerVerificationStatus.rejected);
      expect(parsed.statusReason, 'Add a clearer photo');
      expect(parsed.additionalSkills, <String>['Cleaning']);
      expect(parsed.yearsExperience, 2);
      expect(parsed.expectedDailySalaryPaise, 90000);

      final WorkerProfileModel cleared = profile.copyWith(
        status: WorkerVerificationStatus.approved,
        statusReason: null,
        profilePhotoPath: null,
        yearsExperience: null,
      );
      expect(cleared.status, WorkerVerificationStatus.approved);
      expect(cleared.statusReason, isNull);
      expect(cleared.profilePhotoPath, isNull);
      expect(cleared.yearsExperience, isNull);
    });
  });

  group('WorkerProfileInput', () {
    test('builds a worker_profiles row without status or ownership fields', () {
      const WorkerProfileInput input = WorkerProfileInput(
        fullName: 'Ravi Kumar',
        mobileNumber: '9876543210',
        primarySkill: 'Electrician',
        additionalSkills: <String>['Plumber'],
        description: 'Synthetic description for wiring work.',
        expectedDailySalaryPaise: 80000,
        workLocation: 'Chennai',
        profilePhotoPath: 'u1/123.jpg',
        yearsExperience: 5,
        isAvailable: false,
      );

      final Map<String, dynamic> row = input.toRow();
      expect(row['full_name'], 'Ravi Kumar');
      expect(row['mobile_number'], '9876543210');
      expect(row['primary_skill'], 'Electrician');
      expect(row['additional_skills'], <String>['Plumber']);
      expect(row['description'], 'Synthetic description for wiring work.');
      expect(row['expected_daily_salary_paise'], 80000);
      expect(row['work_location'], 'Chennai');
      expect(row['profile_photo_path'], 'u1/123.jpg');
      expect(row['years_experience'], 5);
      expect(row['is_available'], isFalse);
      // The client can never dictate status, ownership or review metadata.
      expect(row.containsKey('verification_status'), isFalse);
      expect(row.containsKey('status_reason'), isFalse);
      expect(row.containsKey('user_id'), isFalse);
      expect(row.containsKey('reviewed_at'), isFalse);
      expect(row.containsKey('reviewed_by'), isFalse);
    });

    test('stores empty description placeholder and working type marker', () {
      const WorkerProfileInput input = WorkerProfileInput(
        fullName: 'Ravi Kumar',
        mobileNumber: '9876543210',
        primarySkill: 'Construction Worker',
        description: '   ',
        workingType: 'Part Time',
        expectedDailySalaryPaise: 80000,
        workLocation: 'Chennai',
      );

      final Map<String, dynamic> row = input.toRow();
      expect(row['description'], kEmptyWorkerDescriptionPlaceholder);
      expect(row['additional_skills'], <String>['working_type:Part Time']);
    });
  });

  group('WorkerAdminAction', () {
    test('maps each moderation action to its target status', () {
      expect(
        WorkerAdminAction.approve.targetStatus,
        WorkerVerificationStatus.approved,
      );
      expect(
        WorkerAdminAction.reject.targetStatus,
        WorkerVerificationStatus.rejected,
      );
      expect(
        WorkerAdminAction.suspend.targetStatus,
        WorkerVerificationStatus.suspended,
      );
    });
  });
}

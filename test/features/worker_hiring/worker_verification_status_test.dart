import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_verification_status.dart';

void main() {
  group('WorkerVerificationStatus.fromDb', () {
    test('maps every known database value', () {
      expect(
        WorkerVerificationStatus.fromDb('PENDING'),
        WorkerVerificationStatus.pending,
      );
      expect(
        WorkerVerificationStatus.fromDb('APPROVED'),
        WorkerVerificationStatus.approved,
      );
      expect(
        WorkerVerificationStatus.fromDb('REJECTED'),
        WorkerVerificationStatus.rejected,
      );
      expect(
        WorkerVerificationStatus.fromDb('SUSPENDED'),
        WorkerVerificationStatus.suspended,
      );
    });

    test('maps unknown or missing values to unknown, not pending', () {
      final WorkerVerificationStatus unknown = WorkerVerificationStatus.fromDb(
        'UNDER_REVIEW',
      );
      expect(unknown, WorkerVerificationStatus.unknown);
      expect(
        WorkerVerificationStatus.fromDb(null),
        WorkerVerificationStatus.unknown,
      );
      // An unknown status must never be treated as public or editable.
      expect(unknown.isPublic, isFalse);
      expect(unknown.canEdit, isFalse);
      expect(unknown.isPendingReview, isFalse);
    });
  });

  group('WorkerVerificationStatus capabilities', () {
    test('only approved profiles are public', () {
      for (final WorkerVerificationStatus status
          in WorkerVerificationStatus.values) {
        expect(
          status.isPublic,
          status == WorkerVerificationStatus.approved,
          reason: 'for ${status.name}',
        );
      }
    });

    test('pending, approved and rejected profiles are editable', () {
      final Set<WorkerVerificationStatus> editable = WorkerVerificationStatus
          .values
          .where((WorkerVerificationStatus s) => s.canEdit)
          .toSet();
      expect(editable, <WorkerVerificationStatus>{
        WorkerVerificationStatus.pending,
        WorkerVerificationStatus.approved,
        WorkerVerificationStatus.rejected,
      });
    });

    test('only pending is waiting for review', () {
      final Set<WorkerVerificationStatus> pending = WorkerVerificationStatus
          .values
          .where((WorkerVerificationStatus s) => s.isPendingReview)
          .toSet();
      expect(pending, <WorkerVerificationStatus>{
        WorkerVerificationStatus.pending,
      });
    });

    test('every status has a label, description and db value', () {
      for (final WorkerVerificationStatus status
          in WorkerVerificationStatus.values) {
        expect(status.label, isNotEmpty);
        expect(status.description, isNotEmpty);
        expect(status.dbValue, isNotEmpty);
      }
    });
  });
}

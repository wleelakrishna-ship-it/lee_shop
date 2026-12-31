import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_booking_model.dart';
import 'package:lee_shop/features/worker_hiring/data/repositories/supabase_worker_hiring_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

PostgrestException _pgError(String? code, [String message = 'server error']) {
  return PostgrestException(message: message, code: code);
}

WorkBookingModel _booking({
  String? engineVersion,
  String status = 'PENDING',
  String contactNumber = '9876543210',
  String? serviceAddress = '12 Main Street',
  bool privateDetailsVisible = true,
}) {
  return WorkBookingModel.fromJson(<String, dynamic>{
    'id': 'booking-1',
    'customer_id': 'customer-1',
    'customer_name': 'Asha',
    'worker_profile_id': 'worker-profile-1',
    'worker_user_id': 'worker-1',
    'worker_name': 'Bala',
    'worker_primary_skill': 'Construction Worker',
    'work_description': 'Fix the gate',
    'work_location': 'Chennai',
    'work_date': '2026-12-31',
    'number_of_days': 1,
    'contact_number': contactNumber,
    'payment_method': 'CASH',
    'daily_salary_paise': 50000,
    'estimated_total_paise': 50000,
    'status': status,
    'engine_version': engineVersion,
    'service_address': serviceAddress,
    'private_details_visible': privateDetailsVisible,
  });
}

void main() {
  group('booking detail RPC fallback predicate', () {
    test('falls back when the projection RPC is missing or undeployed', () {
      for (final String code in <String>['PGRST202', '42883', 'PGRST205']) {
        expect(
          SupabaseWorkerHiringRepository.shouldFallbackForBookingDetail(
            _pgError(code),
          ),
          isTrue,
          reason: code,
        );
      }
    });

    test('falls back on the PostgreSQL argument-limit error 54023', () {
      expect(
        SupabaseWorkerHiringRepository.shouldFallbackForBookingDetail(
          _pgError(
            '54023',
            'cannot pass more than 100 arguments to a function',
          ),
        ),
        isTrue,
      );
    });

    test('never swallows business, permission or unknown errors', () {
      for (final String? code in <String?>[
        'WH403',
        'WH404',
        'WH409',
        'WH422',
        'WH429',
        '42501',
        '23505',
        '42703',
        'PGRST301',
        null,
      ]) {
        expect(
          SupabaseWorkerHiringRepository.shouldFallbackForBookingDetail(
            _pgError(code),
          ),
          isFalse,
          reason: code ?? 'null code',
        );
      }
    });
  });

  group('bookingForViewer privacy rule on table reads', () {
    test('redacts exact details from a worker before acceptance', () {
      final WorkBookingModel redacted =
          SupabaseWorkerHiringRepository.bookingForViewer(
            _booking(engineVersion: 'phase3', status: 'AWAITING_WORKER'),
            workerView: true,
          );

      expect(redacted.contactNumber, isEmpty);
      expect(redacted.serviceAddress, isNull);
      expect(redacted.privateDetailsVisible, isFalse);
    });

    test('shows exact details to a worker after acceptance', () {
      final WorkBookingModel visible =
          SupabaseWorkerHiringRepository.bookingForViewer(
            _booking(engineVersion: 'phase3', status: 'CONFIRMED'),
            workerView: true,
          );

      expect(visible.contactNumber, '9876543210');
      expect(visible.serviceAddress, '12 Main Street');
      expect(visible.privateDetailsVisible, isTrue);
    });

    test('keeps the customer view unchanged for a Phase 3 booking', () {
      final WorkBookingModel visible =
          SupabaseWorkerHiringRepository.bookingForViewer(
            _booking(engineVersion: 'phase3', status: 'AWAITING_WORKER'),
            workerView: false,
          );

      expect(visible.contactNumber, '9876543210');
      expect(visible.serviceAddress, '12 Main Street');
      expect(visible.privateDetailsVisible, isTrue);
    });

    test('does not apply Phase 3 redaction to legacy bookings', () {
      final WorkBookingModel visible =
          SupabaseWorkerHiringRepository.bookingForViewer(
            _booking(engineVersion: null, status: 'PENDING'),
            workerView: true,
          );

      expect(visible.isLegacy, isTrue);
      expect(visible.contactNumber, '9876543210');
      expect(visible.serviceAddress, '12 Main Street');
      expect(visible.privateDetailsVisible, isTrue);
    });
  });
}

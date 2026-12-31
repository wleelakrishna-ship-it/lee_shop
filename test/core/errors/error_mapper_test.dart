import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/core/errors/error_mapper.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('passes AppException through unchanged', () {
    const ValidationFailureException original = ValidationFailureException(
      'Check the form.',
    );
    expect(identical(mapError(original), original), isTrue);
  });

  test('surfaces validation messages from our own server rules', () {
    final AppException mapped = mapError(
      PostgrestException(
        message: 'Select at most 5 service categories.',
        code: '22023',
      ),
    );
    expect(mapped, isA<ValidationFailureException>());
    expect(mapped.userMessage, 'Select at most 5 service categories.');
  });

  test('maps permission and missing-row errors', () {
    expect(
      mapError(
        PostgrestException(
          message: 'Only an administrator can review applications.',
          code: '42501',
        ),
      ),
      isA<PermissionDeniedException>(),
    );
    expect(
      mapError(
        PostgrestException(
          message: 'Worker application not found.',
          code: 'P0002',
        ),
      ),
      isA<NotFoundException>(),
    );
  });

  test('hides raw database errors behind a generic message', () {
    final AppException mapped = mapError(
      PostgrestException(
        message: 'relation "secret_table" does not exist',
        code: '42P01',
      ),
    );
    expect(mapped, isA<UnexpectedException>());
    expect(mapped.userMessage, isNot(contains('secret_table')));
  });

  test('maps Phase 5 Work Hire rate limits safely', () {
    final AppException dbLimited = mapError(
      PostgrestException(
        message: 'Too many requests. Please wait a moment and try again.',
        code: 'WH429',
      ),
    );
    expect(dbLimited, isA<RateLimitedException>());
    expect(
      dbLimited.userMessage,
      'Too many requests. Please wait a moment and try again.',
    );

    final AppException edgeLimited = mapError(
      FunctionException(
        status: 429,
        details: <String, dynamic>{
          'error': <String, dynamic>{
            'code': 'RATE_LIMITED',
            'message': 'Please slow down.',
          },
        },
      ),
    );
    expect(edgeLimited, isA<RateLimitedException>());
    expect(edgeLimited.userMessage, 'Please slow down.');

    final AppException statusLimited = mapError(FunctionException(status: 429));
    expect(statusLimited, isA<RateLimitedException>());
    expect(
      statusLimited.userMessage,
      'Too many requests. Please wait a moment and try again.',
    );
  });
}

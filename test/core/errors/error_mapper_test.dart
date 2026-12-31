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
}

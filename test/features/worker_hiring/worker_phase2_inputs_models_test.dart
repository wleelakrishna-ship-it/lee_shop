import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_category_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_service_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_slot_model.dart';
import 'package:lee_shop/features/worker_hiring/domain/work_category_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_service_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_slot_input.dart';

void main() {
  group('WorkCategoryInput', () {
    test('validates slug, display name, description and ordering', () {
      expect(WorkCategoryInput.validateSlug('electrician'), isNull);
      expect(WorkCategoryInput.validateSlug('ac-repair'), isNull);
      expect(WorkCategoryInput.validateSlug('a'), isNotNull);
      expect(WorkCategoryInput.validateSlug('bad slug'), isNotNull);
      expect(WorkCategoryInput.validateSlug('bad--slug'), isNotNull);
      expect(WorkCategoryInput.validateSlug('x' * 61), isNotNull);

      expect(WorkCategoryInput.validateDisplayName('Electrician'), isNull);
      expect(WorkCategoryInput.validateDisplayName('A'), isNotNull);
      expect(WorkCategoryInput.validateDisplayName('x' * 81), isNotNull);

      expect(WorkCategoryInput.validateDescription(null), isNull);
      expect(WorkCategoryInput.validateDescription('x' * 500), isNull);
      expect(WorkCategoryInput.validateDescription('x' * 501), isNotNull);

      expect(WorkCategoryInput.validateOrdering(0), isNull);
      expect(WorkCategoryInput.validateOrdering(10000), isNull);
      expect(WorkCategoryInput.validateOrdering(-1), isNotNull);
      expect(WorkCategoryInput.validateOrdering(10001), isNotNull);
      expect(WorkCategoryInput.validateOrdering(null), isNotNull);
    });

    test('toRow trims fields, normalises slug and nulls empty description', () {
      final WorkCategoryInput input = WorkCategoryInput(
        slug: '  Electrician ',
        displayName: '  Electrician  ',
        description: '   ',
        active: false,
        ordering: 20,
      );

      expect(input.toRow(), <String, dynamic>{
        'slug': 'electrician',
        'display_name': 'Electrician',
        'description': null,
        'active': false,
        'ordering': 20,
      });
    });
  });

  group('WorkerServiceInput', () {
    test('validates title, scope, paise price and duration', () {
      expect(WorkerServiceInput.validateTitle('Wiring check'), isNull);
      expect(WorkerServiceInput.validateTitle('ab'), isNotNull);
      expect(WorkerServiceInput.validateTitle('x' * 101), isNotNull);
      expect(WorkerServiceInput.validateScope('Inspect wiring'), isNull);
      expect(WorkerServiceInput.validateScope('short'), isNotNull);
      expect(WorkerServiceInput.validateScope('x' * 1001), isNotNull);
      expect(WorkerServiceInput.validatePricePaise(100), isNull);
      expect(WorkerServiceInput.validatePricePaise(0), isNotNull);
      expect(WorkerServiceInput.validatePricePaise(null), isNotNull);
      expect(WorkerServiceInput.validatePricePaise(100000001), isNotNull);
      expect(WorkerServiceInput.validateDurationMinutes(15), isNull);
      expect(WorkerServiceInput.validateDurationMinutes(1440), isNull);
      expect(WorkerServiceInput.validateDurationMinutes(14), isNotNull);
      expect(WorkerServiceInput.validateDurationMinutes(1441), isNotNull);
      expect(WorkerServiceInput.validateDurationMinutes(null), isNotNull);
    });

    test('toRow sends integer paise and excludes ownership/timestamps', () {
      final WorkerServiceInput input = WorkerServiceInput(
        title: '  Wiring check ',
        scopeDescription: '  Inspect and fix wiring.  ',
        pricePaise: 50050,
        durationMinutes: 90,
        categoryId: 'c1',
        active: true,
      );

      final Map<String, dynamic> row = input.toRow();
      expect(row, <String, dynamic>{
        'category_id': 'c1',
        'title': 'Wiring check',
        'scope_description': 'Inspect and fix wiring.',
        'price_paise': 50050,
        'duration_minutes': 90,
        'active': true,
      });
      expect(row.containsKey('worker_id'), isFalse);
      expect(row.containsKey('currency'), isFalse);
      expect(row.containsKey('created_at'), isFalse);
      expect(row.containsKey('updated_at'), isFalse);
      expect(row['price_paise'], isA<int>());
    });
  });

  group('WorkerSlotInput', () {
    final DateTime now = DateTime.utc(2026, 12, 24, 10);

    test('requires a future start time', () {
      expect(
        WorkerSlotInput.validateFuture(
          now.add(const Duration(minutes: 1)),
          now: now,
        ),
        isNull,
      );
      expect(WorkerSlotInput.validateFuture(now, now: now), isNotNull);
      expect(
        WorkerSlotInput.validateFuture(
          now.subtract(const Duration(hours: 1)),
          now: now,
        ),
        isNotNull,
      );
      expect(WorkerSlotInput.validateFuture(null, now: now), isNotNull);
    });

    test('enforces end after start and 15 minute to 12 hour bounds', () {
      expect(
        WorkerSlotInput.validateRange(now, now.add(const Duration(hours: 2))),
        isNull,
      );
      expect(
        WorkerSlotInput.validateRange(
          now,
          now.add(const Duration(minutes: 15)),
        ),
        isNull,
      );
      expect(
        WorkerSlotInput.validateRange(now, now.add(const Duration(hours: 12))),
        isNull,
      );
      expect(
        WorkerSlotInput.validateRange(
          now,
          now.subtract(const Duration(minutes: 1)),
        ),
        isNotNull,
      );
      expect(
        WorkerSlotInput.validateRange(
          now,
          now.add(const Duration(minutes: 10)),
        ),
        isNotNull,
      );
      expect(
        WorkerSlotInput.validateRange(
          now,
          now.add(const Duration(hours: 12, minutes: 1)),
        ),
        isNotNull,
      );
      expect(WorkerSlotInput.validateRange(null, now), isNotNull);
      expect(WorkerSlotInput.validateRange(now, null), isNotNull);
    });

    test('toRow stores UTC ISO instants with worker id', () {
      final DateTime localStart = DateTime(2026, 12, 26, 9, 30);
      final DateTime localEnd = DateTime(2026, 12, 26, 11, 0);
      final WorkerSlotInput input = WorkerSlotInput(
        startsAt: localStart,
        endsAt: localEnd,
      );

      expect(input.toRow('w9'), <String, dynamic>{
        'worker_id': 'w9',
        'starts_at': localStart.toUtc().toIso8601String(),
        'ends_at': localEnd.toUtc().toIso8601String(),
      });
      expect(input.toRow('w9')['starts_at'], endsWith('Z'));
    });
  });

  group('WorkCategoryModel', () {
    test('parses rows defensively and supports clearing description', () {
      final WorkCategoryModel parsed = WorkCategoryModel.fromJson(
        <String, dynamic>{
          'id': 'c1',
          'slug': 'electrician',
          'display_name': 'Electrician',
          'description': 'Wiring repairs.',
          'active': true,
          'ordering': 10,
          'created_at': '2026-01-01T09:00:00Z',
          'updated_at': '2026-01-02T09:00:00Z',
        },
      );

      expect(parsed.id, 'c1');
      expect(parsed.slug, 'electrician');
      expect(parsed.displayName, 'Electrician');
      expect(parsed.description, 'Wiring repairs.');
      expect(parsed.ordering, 10);
      expect(parsed.createdAt, DateTime.utc(2026, 1, 1, 9));
      expect(parsed.updatedAt, DateTime.utc(2026, 1, 2, 9));

      final WorkCategoryModel cleared = parsed.copyWith(
        description: null,
        active: false,
      );
      expect(cleared.description, isNull);
      expect(cleared.active, isFalse);
      expect(cleared.displayName, 'Electrician');
      expect(parsed.description, 'Wiring repairs.');

      final WorkCategoryModel kept = parsed.copyWith(ordering: 5);
      expect(kept.description, 'Wiring repairs.');
      expect(kept.ordering, 5);

      final WorkCategoryModel fallback = WorkCategoryModel.fromJson(
        <String, dynamic>{'created_at': 'not-a-date'},
      );
      expect(fallback.id, '');
      expect(fallback.active, isFalse);
      expect(fallback.ordering, 0);
      expect(
        fallback.createdAt,
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
    });
  });

  group('WorkerServiceModel', () {
    test('parses paise and nullable category fields defensively', () {
      final WorkerServiceModel parsed = WorkerServiceModel.fromJson(
        <String, dynamic>{
          'id': 's1',
          'worker_id': 'w1',
          'category_id': 'c1',
          'category_name': 'Electrician',
          'title': 'Wiring check',
          'scope_description': 'Inspect and fix wiring.',
          'price_paise': 50050,
          'currency': 'INR',
          'duration_minutes': 90,
          'active': true,
          'created_at': '2026-01-01T09:00:00Z',
          'updated_at': '2026-01-02T09:00:00Z',
        },
      );

      expect(parsed.id, 's1');
      expect(parsed.workerId, 'w1');
      expect(parsed.categoryId, 'c1');
      expect(parsed.categoryName, 'Electrician');
      expect(parsed.title, 'Wiring check');
      expect(parsed.scopeDescription, 'Inspect and fix wiring.');
      expect(parsed.pricePaise, 50050);
      expect(parsed.pricePaise, isA<int>());
      expect(parsed.currency, 'INR');
      expect(parsed.durationMinutes, 90);
      expect(parsed.active, isTrue);

      final WorkerServiceModel cleared = parsed.copyWith(
        categoryId: null,
        categoryName: null,
        active: false,
      );
      expect(cleared.categoryId, isNull);
      expect(cleared.categoryName, isNull);
      expect(cleared.active, isFalse);
      expect(cleared.pricePaise, 50050);

      final WorkerServiceModel kept = parsed.copyWith(title: 'Fan install');
      expect(kept.title, 'Fan install');
      expect(kept.categoryId, 'c1');
      expect(kept.categoryName, 'Electrician');

      final WorkerServiceModel fallback = WorkerServiceModel.fromJson(
        <String, dynamic>{'price_paise': 250, 'active': null},
      );
      expect(fallback.id, '');
      expect(fallback.title, '');
      expect(fallback.pricePaise, 250);
      expect(fallback.currency, 'INR');
      expect(fallback.durationMinutes, 0);
      expect(fallback.active, isFalse);
    });

    test('fromPublicRow parses safe view rows without active column', () {
      final WorkerServiceModel parsed = WorkerServiceModel.fromPublicRow(
        <String, dynamic>{
          'id': 's1',
          'worker_id': 'w1',
          'category_id': 'c1',
          'category_name': 'Electrician',
          'title': 'Fan install',
          'scope_description': 'Install ceiling fan.',
          'price_paise': 30000,
          'currency': 'INR',
          'duration_minutes': 60,
          'created_at': '2026-01-01T09:00:00Z',
          'updated_at': '2026-01-02T09:00:00Z',
        },
      );

      expect(parsed.id, 's1');
      expect(parsed.workerId, 'w1');
      expect(parsed.categoryName, 'Electrician');
      expect(parsed.title, 'Fan install');
      expect(parsed.pricePaise, 30000);
      expect(parsed.durationMinutes, 60);
      expect(parsed.active, isTrue);
    });
  });

  group('WorkerSlotModel', () {
    test('parses UTC instants and reservation state', () {
      final WorkerSlotModel parsed = WorkerSlotModel.fromJson(<String, dynamic>{
        'id': 'sl1',
        'worker_id': 'w1',
        'starts_at': '2026-12-26T04:00:00+00:00',
        'ends_at': '2026-12-26T06:00:00Z',
        'active': true,
        'reservation_state': 'RESERVED',
        'version': 3,
        'created_at': '2026-12-01T09:00:00Z',
        'updated_at': '2026-12-02T09:00:00Z',
      });

      expect(parsed.id, 'sl1');
      expect(parsed.workerId, 'w1');
      expect(parsed.startsAt, DateTime.utc(2026, 12, 26, 4));
      expect(parsed.endsAt, DateTime.utc(2026, 12, 26, 6));
      expect(parsed.startsAt.isUtc, isTrue);
      expect(parsed.active, isTrue);
      expect(parsed.reservationState, 'RESERVED');
      expect(parsed.isReserved, isTrue);
      expect(parsed.version, 3);
    });

    test('isBookableAt requires active, unreserved and future', () {
      final DateTime now = DateTime.utc(2026, 12, 24, 10);
      final WorkerSlotModel future = WorkerSlotModel.fromJson(<String, dynamic>{
        'id': 'sl1',
        'worker_id': 'w1',
        'starts_at': '2026-12-26T04:00:00Z',
        'ends_at': '2026-12-26T06:00:00Z',
        'active': true,
      });
      expect(future.reservationState, 'UNRESERVED');
      expect(future.isReserved, isFalse);
      expect(future.isBookableAt(now), isTrue);
      expect(
        future.copyWith(reservationState: 'RESERVED').isBookableAt(now),
        isFalse,
      );
      expect(future.copyWith(active: false).isBookableAt(now), isFalse);
      expect(future.isBookableAt(DateTime.utc(2026, 12, 27)), isFalse);
    });

    test('unknown reservation state falls back and copyWith bumps version', () {
      final WorkerSlotModel fallback = WorkerSlotModel.fromJson(
        <String, dynamic>{
          'id': 'sl2',
          'reservation_state': 'SOMETHING_NEW',
          'starts_at': 'bad-date',
        },
      );
      expect(fallback.reservationState, 'UNRESERVED');
      expect(fallback.version, 1);
      expect(fallback.active, isFalse);
      expect(
        fallback.startsAt,
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );

      final WorkerSlotModel updated = fallback.copyWith(
        active: true,
        version: 2,
      );
      expect(updated.active, isTrue);
      expect(updated.version, 2);
      expect(updated.id, 'sl2');
    });
  });
}

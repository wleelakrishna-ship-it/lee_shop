import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/core/errors/error_mapper.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_category_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_service_model.dart';
import 'package:lee_shop/features/worker_hiring/data/models/worker_slot_model.dart';
import 'package:lee_shop/features/worker_hiring/domain/work_category_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_service_input.dart';
import 'package:lee_shop/features/worker_hiring/domain/worker_slot_input.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';

import 'fake_worker_hiring_repository.dart';

ProviderContainer _container(FakeWorkerHiringRepository repo) {
  final ProviderContainer container = ProviderContainer(
    overrides: [workerHiringRepositoryProvider.overrideWithValue(repo)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test(
    'service controller suppresses duplicate taps and maps errors',
    () async {
      final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
        delay: const Duration(milliseconds: 30),
        categories: <WorkCategoryModel>[fakeWorkCategory()],
      );
      final ProviderContainer container = _container(repo);
      final WorkerServiceController controller = container.read(
        workerServiceControllerProvider.notifier,
      );
      const WorkerServiceInput input = WorkerServiceInput(
        title: 'Wiring check',
        scopeDescription: 'Inspect and fix wiring faults in one room.',
        pricePaise: 50000,
        durationMinutes: 90,
        categoryId: 'c1',
      );

      final Future<WorkerServiceModel?> first = controller.save(input: input);
      final WorkerServiceModel? second = await controller.save(input: input);
      final WorkerServiceModel? saved = await first;

      expect(second, isNull);
      expect(saved, isNotNull);
      expect(saved!.pricePaise, 50000);
      expect(repo.saveServiceCalls, 1);
      expect(container.read(workerServiceControllerProvider).value, saved);

      final FakeWorkerHiringRepository failing = FakeWorkerHiringRepository(
        serviceError: const ValidationFailureException('Service was rejected.'),
      );
      final ProviderContainer failingContainer = _container(failing);
      final WorkerServiceController failingController = failingContainer.read(
        workerServiceControllerProvider.notifier,
      );
      final WorkerServiceModel? failed = await failingController.save(
        input: input,
      );
      expect(failed, isNull);
      final Object? error = failingContainer
          .read(workerServiceControllerProvider)
          .error;
      expect(error, isA<ValidationFailureException>());
      expect(mapError(error!).userMessage, 'Service was rejected.');
    },
  );

  test(
    'slot controller creates, deactivates and maps overlap errors',
    () async {
      final DateTime future = DateTime.now().add(const Duration(days: 2));
      final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
        mySlots: <WorkerSlotModel>[
          fakeWorkerSlot(
            id: 'sl1',
            startsAt: future,
            endsAt: future.add(const Duration(hours: 1)),
          ),
        ],
        delay: const Duration(milliseconds: 20),
      );
      final ProviderContainer container = _container(repo);
      final WorkerSlotController controller = container.read(
        workerSlotControllerProvider.notifier,
      );

      final Future<WorkerSlotModel?> deactivating = controller.deactivate(
        'sl1',
      );
      final WorkerSlotModel? duplicate = await controller.deactivate('sl1');
      final WorkerSlotModel? deactivated = await deactivating;
      expect(duplicate, isNull);
      expect(deactivated, isNotNull);
      expect(deactivated!.active, isFalse);
      expect(repo.deactivateSlotCalls, 1);

      final WorkerSlotModel? overlapping = await controller.create(
        WorkerSlotInput(
          startsAt: future.add(const Duration(days: 2)),
          endsAt: future.add(const Duration(days: 2, hours: 1)),
        ),
      );
      expect(overlapping, isNotNull);
      expect(repo.createSlotCalls, 1);

      final DateTime clash = future
          .add(const Duration(days: 2))
          .add(const Duration(minutes: 30));
      final WorkerSlotModel? clashResult = await controller.create(
        WorkerSlotInput(
          startsAt: clash,
          endsAt: clash.add(const Duration(hours: 1)),
        ),
      );
      expect(clashResult, isNull);
      final Object? error = container.read(workerSlotControllerProvider).error;
      expect(error, isA<ValidationFailureException>());
      expect(
        mapError(error!).userMessage,
        'This slot overlaps another active slot.',
      );
    },
  );

  test('admin category controller creates, updates and maps errors', () async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository();
    final ProviderContainer container = _container(repo);
    final WorkCategoryAdminController controller = container.read(
      workCategoryAdminControllerProvider.notifier,
    );
    const WorkCategoryInput createInput = WorkCategoryInput(
      slug: 'painter',
      displayName: 'Painter',
      description: 'Painting walls.',
      active: true,
      ordering: 30,
    );

    final WorkCategoryModel? created = await controller.create(createInput);
    expect(created, isNotNull);
    expect(repo.createCategoryCalls, 1);
    expect(container.read(workCategoryAdminControllerProvider).value, created);

    final WorkCategoryModel? updated = await controller.update(
      created!.id,
      const WorkCategoryInput(
        slug: 'painter',
        displayName: 'Painter',
        active: false,
        ordering: 30,
      ),
    );
    expect(updated, isNotNull);
    expect(updated!.active, isFalse);
    expect(repo.updateCategoryCalls, 1);

    final WorkCategoryModel? duplicate = await controller.create(createInput);
    expect(duplicate, isNull);
    final Object? error = container
        .read(workCategoryAdminControllerProvider)
        .error;
    expect(error, isA<ValidationFailureException>());
    expect(
      mapError(error!).userMessage,
      'A category with this slug already exists.',
    );
  });
}

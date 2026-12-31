import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/errors/app_exception.dart';
import 'package:lee_shop/features/admin/presentation/work_hire_category_management_screen.dart';
import 'package:lee_shop/features/worker_hiring/data/models/work_category_model.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';

import 'fake_worker_hiring_repository.dart';

Future<void> _pumpCategories(
  WidgetTester tester,
  FakeWorkerHiringRepository repo,
) async {
  tester.view.physicalSize = const Size(1400, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [workerHiringRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const WorkHireCategoryManagementScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lists active and inactive categories and creates one', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      categories: <WorkCategoryModel>[
        fakeWorkCategory(
          id: 'c1',
          slug: 'electrician',
          displayName: 'Electrician',
          ordering: 10,
        ),
        fakeWorkCategory(
          id: 'c2',
          slug: 'plumber',
          displayName: 'Plumber',
          description: null,
          active: false,
          ordering: 20,
        ),
      ],
    );
    await _pumpCategories(tester, repo);

    expect(find.text('Electrician'), findsOneWidget);
    expect(find.text('Plumber'), findsOneWidget);
    expect(find.text('electrician • order 10'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Inactive'), findsOneWidget);
    expect(repo.listCategoriesCalls, 1);

    await tester.tap(find.byKey(const Key('work_category_add_button')));
    await tester.pumpAndSettle();
    expect(find.text('New Work Hire category'), findsOneWidget);

    await tester.tap(find.byKey(const Key('work_category_save')));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a category name between 2 and 80 characters.'),
      findsOneWidget,
    );
    expect(
      find.text('Use 2 to 60 lowercase letters, numbers or single hyphens.'),
      findsOneWidget,
    );
    expect(repo.createCategoryCalls, 0);

    await tester.enterText(
      find.byKey(const Key('work_category_name')),
      'Painter',
    );
    await tester.enterText(
      find.byKey(const Key('work_category_slug')),
      'painter',
    );
    await tester.enterText(
      find.byKey(const Key('work_category_description')),
      'Interior and exterior painting.',
    );
    await tester.enterText(
      find.byKey(const Key('work_category_ordering')),
      '30',
    );
    await tester.tap(find.byKey(const Key('work_category_save')));
    await tester.pumpAndSettle();

    expect(repo.createCategoryCalls, 1);
    final input = repo.lastCategoryInput;
    expect(input, isNotNull);
    expect(input!.displayName, 'Painter');
    expect(input.slug, 'painter');
    expect(input.description, 'Interior and exterior painting.');
    expect(input.ordering, 30);
    expect(input.active, isTrue);
    expect(find.text('Painter'), findsOneWidget);
    expect(find.byKey(const Key('work_category_row_c3')), findsOneWidget);
  });

  testWidgets('edit toggles active off instead of deleting', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository repo = FakeWorkerHiringRepository(
      categories: <WorkCategoryModel>[
        fakeWorkCategory(id: 'c1', displayName: 'Electrician'),
      ],
    );
    await _pumpCategories(tester, repo);

    await tester.tap(find.byKey(const Key('work_category_edit_c1')));
    await tester.pumpAndSettle();
    expect(find.text('Edit category'), findsOneWidget);

    await tester.tap(find.byKey(const Key('work_category_active_switch')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('work_category_save')));
    await tester.pumpAndSettle();

    expect(repo.updateCategoryCalls, 1);
    expect(repo.categories.single.active, isFalse);
    expect(repo.categories, hasLength(1));
    expect(find.text('Inactive'), findsOneWidget);
  });

  testWidgets('load error is safe', (WidgetTester tester) async {
    final FakeWorkerHiringRepository failing = FakeWorkerHiringRepository(
      categoryError: const ValidationFailureException(
        'Only an administrator can manage work categories.',
      ),
    );
    await _pumpCategories(tester, failing);
    expect(find.byKey(const Key('work_categories_error')), findsOneWidget);
    expect(
      find.text('Only an administrator can manage work categories.'),
      findsOneWidget,
    );
  });

  testWidgets('signed-out asks to sign in without loading categories', (
    WidgetTester tester,
  ) async {
    final FakeWorkerHiringRepository signedOut = FakeWorkerHiringRepository(
      currentUserId: null,
    );
    await _pumpCategories(tester, signedOut);
    expect(find.text('Sign in to continue'), findsOneWidget);
    expect(find.byKey(const Key('work_category_add_button')), findsNothing);
    expect(signedOut.listCategoriesCalls, 0);
  });
}

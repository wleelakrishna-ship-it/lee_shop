import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lee_shop/app/router/app_routes.dart';
import 'package:lee_shop/app/theme/app_theme.dart';
import 'package:lee_shop/core/config/env.dart';
import 'package:lee_shop/core/format/money.dart';
import 'package:lee_shop/core/models/enums.dart';
import 'package:lee_shop/core/widgets/piece_quantity_selector.dart';
import 'package:lee_shop/core/widgets/weight_quantity_selector.dart';
import 'package:lee_shop/features/auth/data/models/profile_model.dart';
import 'package:lee_shop/features/auth/presentation/login_screen.dart';
import 'package:lee_shop/features/auth/presentation/providers/auth_providers.dart';
import 'package:lee_shop/features/cart/data/models/cart_model.dart';
import 'package:lee_shop/features/cart/data/repositories/cart_repository.dart';
import 'package:lee_shop/features/cart/presentation/cart_screen.dart';
import 'package:lee_shop/features/cart/presentation/providers/cart_providers.dart';
import 'package:lee_shop/features/catalog/data/models/category_model.dart';
import 'package:lee_shop/features/catalog/data/models/inventory_model.dart';
import 'package:lee_shop/features/catalog/data/models/product_image_model.dart';
import 'package:lee_shop/features/catalog/data/models/product_model.dart';
import 'package:lee_shop/features/catalog/data/models/product_variant_model.dart';
import 'package:lee_shop/features/catalog/data/repositories/category_repository.dart';
import 'package:lee_shop/features/catalog/data/repositories/product_repository.dart';
import 'package:lee_shop/features/catalog/presentation/providers/catalog_providers.dart';
import 'package:lee_shop/features/checkout/presentation/checkout_screen.dart';
import 'package:lee_shop/features/home/presentation/category_browse_screen.dart';
import 'package:lee_shop/features/home/presentation/home_screen.dart';
import 'package:lee_shop/features/home/presentation/product_detail_screen.dart';
import 'package:lee_shop/features/home/presentation/product_list_screen.dart';
import 'package:lee_shop/features/home/presentation/widgets/store_bottom_navigation_bar.dart';
import 'package:lee_shop/features/orders/presentation/orders_screen.dart';
import 'package:lee_shop/features/settings/presentation/settings_screen.dart';
import 'package:lee_shop/features/worker_hiring/presentation/providers/worker_hiring_providers.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/find_workers_screen.dart';
import 'package:lee_shop/features/worker_hiring/presentation/screens/marketplace_home_screen.dart';

import '../worker_hiring/fake_worker_hiring_repository.dart';

final DateTime _fixedTime = DateTime.utc(2026, 1, 1);

ProfileModel _profile() {
  return ProfileModel(
    id: 'user-1',
    fullName: 'Test Customer',
    role: UserRole.customer,
    createdAt: _fixedTime,
    updatedAt: _fixedTime,
  );
}

List<CategoryModel> _categories() {
  return <CategoryModel>[
    CategoryModel(
      id: 'cat-veg',
      name: 'Vegetables',
      slug: 'vegetables',
      sortOrder: 1,
      isActive: true,
      createdAt: _fixedTime,
      updatedAt: _fixedTime,
    ),
    CategoryModel(
      id: 'cat-fruit',
      name: 'Fruits',
      slug: 'fruits',
      sortOrder: 2,
      isActive: true,
      createdAt: _fixedTime,
      updatedAt: _fixedTime,
    ),
  ];
}

List<ProductModel> _products() {
  return <ProductModel>[
    ProductModel(
      id: 'prod-tomato',
      categoryId: 'cat-veg',
      name: 'Tomato',
      slug: 'tomato',
      description: 'Fresh tomatoes',
      pricingType: PricingType.weight,
      unit: ProductUnit.kg,
      pricePaise: 4000,
      isActive: true,
      stockQuantity: 10,
      createdAt: _fixedTime,
      updatedAt: _fixedTime,
    ),
    ProductModel(
      id: 'prod-apple',
      categoryId: 'cat-fruit',
      name: 'Apple',
      slug: 'apple',
      pricingType: PricingType.piece,
      unit: ProductUnit.piece,
      pricePaise: 12000,
      isActive: true,
      stockQuantity: 20,
      createdAt: _fixedTime,
      updatedAt: _fixedTime,
    ),
    ProductModel(
      id: 'prod-spinach',
      categoryId: 'cat-veg',
      name: 'Spinach',
      slug: 'spinach',
      pricingType: PricingType.piece,
      unit: ProductUnit.piece,
      pricePaise: 3000,
      isActive: true,
      stockQuantity: 15,
      createdAt: _fixedTime,
      updatedAt: _fixedTime,
    ),
  ];
}

CartItemModel _cartItem({
  required String id,
  required String productId,
  required double quantity,
  required ProductUnit unit,
}) {
  return CartItemModel(
    id: id,
    cartId: 'cart-1',
    productId: productId,
    quantity: quantity,
    unit: unit,
    addedAt: _fixedTime,
  );
}

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(this._initialProfile);

  final ProfileModel? _initialProfile;

  @override
  AsyncValue<ProfileModel?> build() =>
      AsyncValue<ProfileModel?>.data(_initialProfile);

  @override
  Future<void> signOut() async {
    state = const AsyncValue<ProfileModel?>.data(null);
  }
}

class _SigningInAuthNotifier extends AuthNotifier {
  _SigningInAuthNotifier(this._profile);

  final ProfileModel _profile;

  @override
  AsyncValue<ProfileModel?> build() =>
      const AsyncValue<ProfileModel?>.data(null);

  @override
  Future<void> signIn({required String email, required String password}) async {
    state = AsyncValue<ProfileModel?>.data(_profile);
  }

  @override
  Future<void> signOut() async {
    state = const AsyncValue<ProfileModel?>.data(null);
  }
}

class _FakeCategoryRepository implements CategoryRepository {
  _FakeCategoryRepository(this._categories);

  final List<CategoryModel> _categories;
  int getCategoriesCalls = 0;

  @override
  Future<List<CategoryModel>> getCategories({bool activeOnly = true}) async {
    getCategoriesCalls++;
    return _categories
        .where((CategoryModel category) => !activeOnly || category.isActive)
        .toList();
  }

  @override
  Future<CategoryModel?> getCategory(String categoryId) async {
    for (final CategoryModel category in _categories) {
      if (category.id == categoryId) return category;
    }
    return null;
  }

  @override
  Future<List<CategoryModel>> getChildCategories(String parentId) async =>
      const <CategoryModel>[];

  @override
  Future<CategoryModel> createCategory(CategoryModel category) =>
      throw UnimplementedError();

  @override
  Future<CategoryModel> updateCategory(CategoryModel category) =>
      throw UnimplementedError();

  @override
  Future<void> deleteCategory(String categoryId) => throw UnimplementedError();
}

class _FakeProductRepository implements ProductRepository {
  _FakeProductRepository(this._products);

  final List<ProductModel> _products;
  final List<String?> productListCategoryIds = <String?>[];

  @override
  Future<List<ProductModel>> getProducts({
    String? categoryId,
    bool activeOnly = true,
    int limit = 50,
    int offset = 0,
  }) async {
    productListCategoryIds.add(categoryId);
    return _products
        .where(
          (ProductModel product) =>
              (!activeOnly || product.isActive) &&
              (categoryId == null || product.categoryId == categoryId),
        )
        .toList();
  }

  @override
  Future<ProductModel?> getProduct(String productId) async {
    for (final ProductModel product in _products) {
      if (product.id == productId) return product;
    }
    return null;
  }

  @override
  Future<ProductModel> createProduct(ProductModel product) =>
      throw UnimplementedError();

  @override
  Future<ProductModel> updateProduct(ProductModel product) =>
      throw UnimplementedError();

  @override
  Future<void> deleteProduct(String productId) => throw UnimplementedError();

  @override
  Future<List<ProductImageModel>> getProductImages(String productId) async =>
      const <ProductImageModel>[];

  @override
  Future<ProductImageModel> addProductImage(ProductImageModel image) =>
      throw UnimplementedError();

  @override
  Future<void> deleteProductImage(String imageId) => throw UnimplementedError();

  @override
  Future<List<ProductVariantModel>> getProductVariants(
    String productId,
  ) async => const <ProductVariantModel>[];

  @override
  Future<ProductVariantModel> createVariant(ProductVariantModel variant) =>
      throw UnimplementedError();

  @override
  Future<ProductVariantModel> updateVariant(ProductVariantModel variant) =>
      throw UnimplementedError();

  @override
  Future<void> deleteVariant(String variantId) => throw UnimplementedError();

  @override
  Future<InventoryModel?> getInventory(
    String productId, {
    String? variantId,
  }) async => null;

  @override
  Future<InventoryModel> upsertInventory(InventoryModel inventory) =>
      throw UnimplementedError();

  @override
  Future<String> uploadProductImage({
    required String productId,
    required Uint8List bytes,
    required String fileName,
  }) => throw UnimplementedError();

  @override
  String getPublicImageUrl(String storagePath) =>
      'https://example.test/$storagePath';

  @override
  Future<void> deleteProductImageFile(String storagePath) async {}
}

class _FakeCartRepository implements CartRepository {
  _FakeCartRepository({List<CartItemModel>? items})
    : _items = List<CartItemModel>.of(items ?? const <CartItemModel>[]);

  final List<CartItemModel> _items;
  final CartModel _cart = CartModel(
    id: 'cart-1',
    userId: 'user-1',
    createdAt: _fixedTime,
    updatedAt: _fixedTime,
  );

  List<CartItemModel> get items => List<CartItemModel>.unmodifiable(_items);

  @override
  Future<CartModel?> getCart(String userId) async => _cart;

  @override
  Future<CartModel> createCart(String userId) async => _cart;

  @override
  Future<List<CartItemModel>> getCartItems(String cartId) async =>
      List<CartItemModel>.of(_items);

  @override
  Future<CartItemModel> addCartItem(CartItemModel item) async {
    final CartItemModel stored = CartItemModel(
      id: 'item-${_items.length + 1}',
      cartId: item.cartId,
      productId: item.productId,
      variantId: item.variantId,
      quantity: item.quantity,
      unit: item.unit,
      addedAt: item.addedAt,
    );
    _items.add(stored);
    return stored;
  }

  @override
  Future<CartItemModel> updateCartItem(CartItemModel item) async {
    final int index = _items.indexWhere(
      (CartItemModel existing) => existing.id == item.id,
    );
    if (index >= 0) _items[index] = item;
    return item;
  }

  @override
  Future<void> removeCartItem(String cartItemId) async {
    _items.removeWhere((CartItemModel item) => item.id == cartItemId);
  }

  @override
  Future<void> clearCart(String cartId) async {
    _items.clear();
  }
}

class _StoreHarness {
  _StoreHarness({
    required this.router,
    required this.container,
    required this.categoryRepo,
    required this.productRepo,
    required this.cartRepo,
    required this.workerRepo,
  });

  final GoRouter router;
  final ProviderContainer container;
  final _FakeCategoryRepository categoryRepo;
  final _FakeProductRepository productRepo;
  final _FakeCartRepository cartRepo;
  final FakeWorkerHiringRepository workerRepo;
}

Future<_StoreHarness> _pumpStore(
  WidgetTester tester, {
  bool workerHiringEnabled = true,
  List<CartItemModel>? cartItems,
  Size size = const Size(430, 932),
  double textScale = 1.0,
  String initialLocation = AppRoutes.home,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final _FakeCategoryRepository categoryRepo = _FakeCategoryRepository(
    _categories(),
  );
  final _FakeProductRepository productRepo = _FakeProductRepository(
    _products(),
  );
  final _FakeCartRepository cartRepo = _FakeCartRepository(items: cartItems);
  final FakeWorkerHiringRepository workerRepo = FakeWorkerHiringRepository(
    currentUserId: 'user-1',
  );

  final ProviderContainer container = ProviderContainer(
    overrides: [
      authNotifierProvider.overrideWith(() => _FakeAuthNotifier(_profile())),
      categoryRepositoryProvider.overrideWithValue(categoryRepo),
      productRepositoryProvider.overrideWithValue(productRepo),
      cartRepositoryProvider.overrideWithValue(cartRepo),
      workerHiringRepositoryProvider.overrideWithValue(workerRepo),
    ],
  );
  addTearDown(container.dispose);

  final GoRouter router = GoRouter(
    initialLocation: initialLocation,
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.home,
        builder: (_, _) => HomeScreen(workerHiringEnabled: workerHiringEnabled),
      ),
      GoRoute(
        path: AppRoutes.workHire,
        builder: (_, _) => const WorkHireHomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.workHireFindWorkers,
        builder: (_, _) => const FindWorkersScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (_, _) => const Scaffold(body: Text('Login route')),
      ),
      GoRoute(
        path: AppRoutes.settings,
        builder: (_, _) => const SettingsScreen(),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.light,
        routerConfig: router,
        builder: (BuildContext context, Widget? child) {
          if (textScale == 1.0) return child!;
          return MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();

  return _StoreHarness(
    router: router,
    container: container,
    categoryRepo: categoryRepo,
    productRepo: productRepo,
    cartRepo: cartRepo,
    workerRepo: workerRepo,
  );
}

Finder _navDestination(String label) {
  return find.descendant(
    of: find.byKey(const Key('home_bottom_navigation_bar')),
    matching: find.text(label),
  );
}

Future<void> _tapNav(WidgetTester tester, String label) async {
  await tester.tap(_navDestination(label));
  await tester.pumpAndSettle();
}

NavigationBar _navigationBar(WidgetTester tester) {
  return tester.widget<NavigationBar>(
    find.byKey(const Key('home_bottom_navigation_bar')),
  );
}

int _selectedIndex(WidgetTester tester) => _navigationBar(tester).selectedIndex;

Badge _cartBadge(WidgetTester tester) {
  return tester.widget<Badge>(find.byKey(const Key('bottom_nav_cart_badge')));
}

String _cartBadgeCount(WidgetTester tester) {
  return (_cartBadge(tester).label! as Text).data!;
}

bool _homeCanPop(WidgetTester tester) {
  final Finder popScope = find
      .descendant(
        of: find.byType(HomeScreen),
        matching: find.byWidgetPredicate((Widget widget) => widget is PopScope),
      )
      .first;
  final dynamic scope = tester.widget(popScope);
  return scope.canPop as bool;
}

void main() {
  group('Home bottom navigation', () {
    testWidgets('customer sign-in lands on Home with the bottom bar', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final ProviderContainer container = ProviderContainer(
        overrides: [
          authNotifierProvider.overrideWith(
            () => _SigningInAuthNotifier(_profile()),
          ),
          categoryRepositoryProvider.overrideWithValue(
            _FakeCategoryRepository(_categories()),
          ),
          productRepositoryProvider.overrideWithValue(
            _FakeProductRepository(_products()),
          ),
          cartRepositoryProvider.overrideWithValue(_FakeCartRepository()),
          workerHiringRepositoryProvider.overrideWithValue(
            FakeWorkerHiringRepository(currentUserId: 'user-1'),
          ),
        ],
      );
      addTearDown(container.dispose);

      final GoRouter router = GoRouter(
        initialLocation: AppRoutes.login,
        routes: <RouteBase>[
          GoRoute(
            path: AppRoutes.login,
            builder: (_, _) => const LoginScreen(),
          ),
          GoRoute(
            path: AppRoutes.home,
            builder: (_, _) => const HomeScreen(workerHiringEnabled: true),
          ),
          GoRoute(
            path: AppRoutes.register,
            builder: (_, _) => const Scaffold(body: Text('Register route')),
          ),
          GoRoute(
            path: AppRoutes.forgotPassword,
            builder: (_, _) =>
                const Scaffold(body: Text('Forgot password route')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'customer@example.test',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'password123');
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.home,
      );
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(_selectedIndex(tester), 0);
      expect(
        tester
            .widget<NavigationBar>(
              find.byKey(const Key('home_bottom_navigation_bar')),
            )
            .destinations
            .length,
        4,
      );
      expect(find.text('Browse categories'), findsOneWidget);
      expect(find.byKey(const Key('home_work_hire_card')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows four destinations in order with Material 3 styling', (
      WidgetTester tester,
    ) async {
      expect(const HomeScreen().workerHiringEnabled, Env.workerHiringEnabled);

      final _StoreHarness harness = await _pumpStore(tester);

      final Finder barFinder = find.byKey(
        const Key('home_bottom_navigation_bar'),
      );
      expect(barFinder, findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);

      final BuildContext barContext = tester.element(barFinder);
      final ColorScheme colors = Theme.of(barContext).colorScheme;
      final NavigationBar navBar = _navigationBar(tester);
      final List<NavigationDestination> destinations = navBar.destinations
          .cast<NavigationDestination>();

      expect(navBar.selectedIndex, 0);
      expect(destinations.length, 4);
      expect(
        destinations.map((NavigationDestination d) => d.label).toList(),
        <String>['Home', 'Work Hire', 'Cart', 'Categories'],
      );
      expect(
        destinations.map((NavigationDestination d) => d.key).toList(),
        <Key?>[
          const Key('bottom_nav_home'),
          const Key('bottom_nav_work_hire'),
          const Key('bottom_nav_cart'),
          const Key('bottom_nav_categories'),
        ],
      );
      expect(navBar.backgroundColor, colors.surface);
      expect(navBar.indicatorColor, colors.primaryContainer);
      expect(navBar.elevation, 3);
      expect(
        navBar.labelBehavior,
        NavigationDestinationLabelBehavior.alwaysShow,
      );
      expect(
        navBar.animationDuration,
        StoreBottomNavigationBar.selectionAnimationDuration,
      );
      expect(navBar.height, 72);

      // Theme selects destinations in the primary colour.
      final NavigationBarTheme barTheme = tester.widget<NavigationBarTheme>(
        find
            .ancestor(of: barFinder, matching: find.byType(NavigationBarTheme))
            .first,
      );
      expect(
        barTheme.data.iconTheme!.resolve(<WidgetState>{
          WidgetState.selected,
        })!.color,
        colors.primary,
      );
      expect(
        barTheme.data.iconTheme!.resolve(<WidgetState>{})!.color,
        colors.onSurfaceVariant,
      );
      expect(
        tester.widget<Text>(_navDestination('Home')).style?.color,
        colors.primary,
      );
      expect(
        tester.widget<Text>(_navDestination('Cart')).style?.color,
        colors.onSurfaceVariant,
      );

      // Exact icons requested for each destination.
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: find.byKey(const Key('bottom_nav_home')),
                matching: find.byType(Icon),
              ),
            )
            .icon,
        Icons.home_rounded,
      );
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: find.byKey(const Key('bottom_nav_work_hire')),
                matching: find.byType(Icon),
              ),
            )
            .icon,
        Icons.work_outline_rounded,
      );
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: find.byKey(const Key('bottom_nav_cart')),
                matching: find.byType(Icon),
              ),
            )
            .icon,
        Icons.shopping_cart_outlined,
      );
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: find.byKey(const Key('bottom_nav_categories')),
                matching: find.byType(Icon),
              ),
            )
            .icon,
        Icons.grid_view_rounded,
      );

      // No extra destinations inside the bar.
      for (final String forbidden in <String>[
        'My Orders',
        'Orders',
        'Settings',
        'Profile',
      ]) {
        expect(
          find.descendant(of: barFinder, matching: find.text(forbidden)),
          findsNothing,
        );
      }

      // Equal widths across all four destinations.
      final double expectedWidth = 430 / 4;
      for (final String key in <String>[
        'bottom_nav_home',
        'bottom_nav_work_hire',
        'bottom_nav_cart',
        'bottom_nav_categories',
      ]) {
        expect(
          tester.getSize(find.byKey(Key(key))).width,
          moreOrLessEquals(expectedWidth),
        );
      }

      // Existing Home content and no nested AppBar. The Work Hire card is
      // removed from storefront content; navigation stays in the bottom bar.
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(CategoryBrowseScreen), findsOneWidget);
      expect(find.text('Browse categories'), findsOneWidget);
      expect(find.byKey(const Key('home_work_hire_card')), findsNothing);
      expect(find.byKey(const Key('bottom_nav_work_hire')), findsOneWidget);
      expect(find.text('Vegetables'), findsOneWidget);
      expect(find.text('Fruits'), findsOneWidget);
      expect(harness.categoryRepo.getCategoriesCalls, 1);
      expect(_cartBadge(tester).isLabelVisible, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('repeated taps never stack duplicate screens', (
      WidgetTester tester,
    ) async {
      final _StoreHarness harness = await _pumpStore(tester);

      // Repeated Home taps keep a single HomeScreen and root route.
      await tester.tap(_navDestination('Home'));
      await tester.tap(_navDestination('Home'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(harness.router.canPop(), isFalse);
      expect(_selectedIndex(tester), 0);

      // Repeated Categories taps switch in place once.
      await tester.tap(_navDestination('Categories'));
      await tester.tap(_navDestination('Categories'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(CategoryBrowseScreen), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget);
      expect(_selectedIndex(tester), 3);
      expect(harness.categoryRepo.getCategoriesCalls, 1);
      await _tapNav(tester, 'Home');
      expect(_selectedIndex(tester), 0);

      // Double-tapping Cart before navigation settles pushes one CartScreen.
      await tester.tap(_navDestination('Cart'));
      await tester.tap(_navDestination('Cart'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(CartScreen), findsOneWidget);
      expect(find.byType(HomeScreen, skipOffstage: false), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(CartScreen), findsNothing);
      expect(_selectedIndex(tester), 0);

      // Double-tapping Work Hire before navigation settles pushes one route.
      await tester.tap(_navDestination('Work Hire'));
      await tester.tap(_navDestination('Work Hire'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(WorkHireHomeScreen), findsOneWidget);
      expect(find.byType(HomeScreen, skipOffstage: false), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(WorkHireHomeScreen), findsNothing);
      expect(_selectedIndex(tester), 0);
      expect(harness.router.canPop(), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Work Hire opens existing route and returns Home on back', (
      WidgetTester tester,
    ) async {
      final _StoreHarness harness = await _pumpStore(tester);

      // Home content no longer has the Work Hire card.
      expect(find.byKey(const Key('home_work_hire_card')), findsNothing);

      // Bottom destination opens the Work Hire route.
      await _tapNav(tester, 'Work Hire');
      expect(find.byType(WorkHireHomeScreen), findsOneWidget);
      expect(find.text('Find Workers'), findsOneWidget);
      expect(find.text('Register as Worker'), findsOneWidget);
      expect(harness.router.canPop(), isTrue);

      // Nested Work Hire screens return to Work Hire, then Home.
      await tester.tap(find.byKey(const Key('work_hire_find_workers_card')));
      await tester.pumpAndSettle();
      expect(find.byType(FindWorkersScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(WorkHireHomeScreen), findsOneWidget);
      expect(harness.router.canPop(), isTrue);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(WorkHireHomeScreen), findsNothing);
      expect(harness.router.canPop(), isFalse);
      expect(_selectedIndex(tester), 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'feature flag off hides Work Hire and redistributes destinations evenly',
      (WidgetTester tester) async {
        final _StoreHarness harness = await _pumpStore(
          tester,
          workerHiringEnabled: false,
        );

        final NavigationBar navBar = _navigationBar(tester);
        final List<NavigationDestination> destinations = navBar.destinations
            .cast<NavigationDestination>();
        expect(
          destinations.map((NavigationDestination d) => d.label).toList(),
          <String>['Home', 'Cart', 'Categories'],
        );
        expect(
          destinations.map((NavigationDestination d) => d.key).toList(),
          <Key?>[
            const Key('bottom_nav_home'),
            const Key('bottom_nav_cart'),
            const Key('bottom_nav_categories'),
          ],
        );
        expect(find.byKey(const Key('bottom_nav_work_hire')), findsNothing);
        expect(find.text('Work Hire'), findsNothing);
        expect(find.byKey(const Key('home_work_hire_card')), findsNothing);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.byType(AppBar), findsOneWidget);
        expect(find.byType(CategoryBrowseScreen), findsOneWidget);
        expect(find.text('Browse categories'), findsOneWidget);
        expect(find.text('Vegetables'), findsOneWidget);

        final double expectedWidth = 430 / 3;
        expect(
          tester.getSize(find.byKey(const Key('bottom_nav_home'))).width,
          moreOrLessEquals(expectedWidth),
        );
        expect(
          tester.getSize(find.byKey(const Key('bottom_nav_cart'))).width,
          moreOrLessEquals(expectedWidth),
        );
        expect(
          tester.getSize(find.byKey(const Key('bottom_nav_categories'))).width,
          moreOrLessEquals(expectedWidth),
        );

        await _tapNav(tester, 'Categories');
        expect(_selectedIndex(tester), 2);
        expect(
          find.text('Browse all product categories to find what you need.'),
          findsOneWidget,
        );
        expect(find.text('Browse categories'), findsNothing);
        expect(find.byKey(const Key('home_work_hire_card')), findsNothing);

        await _tapNav(tester, 'Home');
        expect(_selectedIndex(tester), 0);
        expect(find.text('Browse categories'), findsOneWidget);

        await _tapNav(tester, 'Cart');
        expect(find.byType(CartScreen), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(_selectedIndex(tester), 0);
        expect(harness.router.canPop(), isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Cart keeps state, updates badge dynamically, and opens checkout',
      (WidgetTester tester) async {
        final _StoreHarness harness = await _pumpStore(
          tester,
          cartItems: <CartItemModel>[
            _cartItem(
              id: 'item-tomato',
              productId: 'prod-tomato',
              quantity: 1.5,
              unit: ProductUnit.kg,
            ),
            _cartItem(
              id: 'item-apple',
              productId: 'prod-apple',
              quantity: 2,
              unit: ProductUnit.piece,
            ),
          ],
        );

        expect(_cartBadge(tester).isLabelVisible, isTrue);
        expect(_cartBadgeCount(tester), '2');

        await _tapNav(tester, 'Cart');
        expect(find.byType(CartScreen), findsOneWidget);
        expect(find.byType(HomeScreen, skipOffstage: false), findsOneWidget);
        expect(find.text('Cart'), findsWidgets);
        expect(find.text('Tomato'), findsOneWidget);
        expect(find.text('Apple'), findsOneWidget);
        expect(find.byType(WeightQuantitySelector), findsOneWidget);
        expect(find.byType(PieceQuantitySelector), findsOneWidget);
        expect(find.text('2 items'), findsOneWidget);
        expect(find.text(Money.formatPaise(30000)), findsOneWidget);

        // Increase Apple quantity from 2 to 3; state updates and persists.
        final Finder appleCard = find.ancestor(
          of: find.text('Apple'),
          matching: find.byType(Card),
        );
        await tester.tap(
          find.descendant(
            of: appleCard,
            matching: find.byTooltip('Increase quantity'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('2 items'), findsOneWidget);
        expect(find.text(Money.formatPaise(42000)), findsOneWidget);
        expect(
          harness.cartRepo.items
              .firstWhere((CartItemModel item) => item.id == 'item-apple')
              .quantity,
          3,
        );

        // Remove Tomato; summary and badge data update.
        final Finder tomatoCard = find.ancestor(
          of: find.text('Tomato'),
          matching: find.byType(Card),
        );
        await tester.tap(
          find.descendant(of: tomatoCard, matching: find.byTooltip('Remove')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Tomato'), findsNothing);
        expect(find.text('1 item'), findsOneWidget);
        expect(find.text(Money.formatPaise(36000)), findsOneWidget);

        // Existing checkout flow remains reachable and returns to Cart.
        await tester.tap(find.text('Proceed to Checkout'));
        await tester.pumpAndSettle();
        expect(find.byType(CheckoutScreen), findsOneWidget);
        expect(find.text('Checkout'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(CartScreen), findsOneWidget);
        expect(find.text('Apple'), findsOneWidget);
        expect(find.text('Tomato'), findsNothing);

        // Remove the last item; Cart shows empty state.
        final Finder remainingAppleCard = find.ancestor(
          of: find.text('Apple'),
          matching: find.byType(Card),
        );
        await tester.tap(
          find.descendant(
            of: remainingAppleCard,
            matching: find.byTooltip('Remove'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Your cart is empty'), findsOneWidget);
        expect(harness.cartRepo.items, isEmpty);

        // Continue shopping pops back to Home with the updated zero badge.
        await tester.tap(find.text('Continue shopping'));
        await tester.pumpAndSettle();
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(_selectedIndex(tester), 0);
        expect(_cartBadge(tester).isLabelVisible, isFalse);
        expect(_cartBadgeCount(tester), '0');

        // Cart state survives navigating to another destination and back.
        await _tapNav(tester, 'Categories');
        await _tapNav(tester, 'Cart');
        expect(find.byType(CartScreen), findsOneWidget);
        expect(find.text('Your cart is empty'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(_selectedIndex(tester), 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Categories reuses storefront content with distinct state and back',
      (WidgetTester tester) async {
        final _StoreHarness harness = await _pumpStore(tester);

        expect(find.text('Browse categories'), findsOneWidget);
        expect(find.byKey(const Key('home_work_hire_card')), findsNothing);
        expect(
          find.text('Browse all product categories to find what you need.'),
          findsNothing,
        );

        await _tapNav(tester, 'Categories');
        expect(_selectedIndex(tester), 3);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.byType(CategoryBrowseScreen), findsOneWidget);
        expect(find.byType(AppBar), findsOneWidget);
        expect(find.text('Browse categories'), findsNothing);
        expect(find.byKey(const Key('home_work_hire_card')), findsNothing);
        expect(
          find.text('Browse all product categories to find what you need.'),
          findsOneWidget,
        );
        expect(find.text('Vegetables'), findsOneWidget);
        expect(find.text('Fruits'), findsOneWidget);
        expect(harness.categoryRepo.getCategoriesCalls, 1);
        expect(_homeCanPop(tester), isFalse);

        // Categories -> product list -> product detail -> back chain.
        await tester.tap(find.text('Vegetables'));
        await tester.pumpAndSettle();
        expect(find.byType(ProductListScreen), findsOneWidget);
        expect(harness.productRepo.productListCategoryIds.last, 'cat-veg');
        expect(find.text('Tomato'), findsOneWidget);
        expect(find.text('Spinach'), findsOneWidget);
        expect(find.text('Apple'), findsNothing);

        await tester.tap(find.text('Tomato'));
        await tester.pumpAndSettle();
        expect(find.byType(ProductDetailScreen), findsOneWidget);
        expect(find.text('Tomato'), findsWidgets);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(ProductListScreen), findsOneWidget);
        expect(find.byType(ProductDetailScreen), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();

        // Returned to Categories inside the same HomeScreen instance.
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.byType(ProductListScreen), findsNothing);
        expect(_selectedIndex(tester), 3);
        expect(
          find.text('Browse all product categories to find what you need.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('home_work_hire_card')), findsNothing);
        expect(find.text('Vegetables'), findsOneWidget);
        expect(harness.categoryRepo.getCategoriesCalls, 1);

        // System back on Categories returns to Home without popping the app.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(_selectedIndex(tester), 0);
        expect(find.text('Browse categories'), findsOneWidget);
        expect(find.byKey(const Key('home_work_hire_card')), findsNothing);
        expect(
          find.text('Browse all product categories to find what you need.'),
          findsNothing,
        );
        expect(find.byType(CategoryBrowseScreen), findsOneWidget);
        expect(harness.categoryRepo.getCategoriesCalls, 1);
        expect(harness.router.canPop(), isFalse);
        expect(_homeCanPop(tester), isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'category to product flow from Home returns Home with selection intact',
      (WidgetTester tester) async {
        await _pumpStore(tester);

        await tester.tap(find.text('Fruits'));
        await tester.pumpAndSettle();
        expect(find.byType(ProductListScreen), findsOneWidget);
        expect(find.text('Apple'), findsOneWidget);
        expect(find.text('Tomato'), findsNothing);

        await tester.tap(find.text('Apple'));
        await tester.pumpAndSettle();
        expect(find.byType(ProductDetailScreen), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(ProductListScreen), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();

        expect(find.byType(HomeScreen), findsOneWidget);
        expect(_selectedIndex(tester), 0);
        expect(find.text('Browse categories'), findsOneWidget);
        expect(find.byKey(const Key('home_work_hire_card')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('My Orders, Settings and Sign out top actions are preserved', (
      WidgetTester tester,
    ) async {
      final _StoreHarness harness = await _pumpStore(tester);

      final Finder appBar = find.byType(AppBar);
      expect(appBar, findsOneWidget);
      for (final String tooltip in <String>[
        'My orders',
        'Cart',
        'Sign out',
        'Settings',
      ]) {
        expect(
          find.descendant(of: appBar, matching: find.byTooltip(tooltip)),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(
          of: appBar,
          matching: find.byIcon(Icons.receipt_long_outlined),
        ),
        findsOneWidget,
      );

      // Original top AppBar My orders action still opens OrdersScreen.
      await tester.tap(find.byTooltip('My orders'));
      await tester.pumpAndSettle();
      expect(find.byType(OrdersScreen), findsOneWidget);
      expect(find.text('My Orders'), findsOneWidget);
      expect(find.byTooltip('Refresh'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(_selectedIndex(tester), 0);

      // Settings is pushed from Home and has a working AppBar back button.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byType(HomeScreen, skipOffstage: false), findsOneWidget);
      final Finder settingsBack = find.descendant(
        of: find.byType(AppBar),
        matching: find.byTooltip('Back'),
      );
      expect(settingsBack, findsOneWidget);
      await tester.tap(settingsBack);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(
        harness.router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.home,
      );
      expect(_selectedIndex(tester), 0);
      expect(find.byKey(const Key('home_work_hire_card')), findsNothing);

      // Android system back from Settings returns to Home.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(
        harness.router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.home,
      );
      expect(_selectedIndex(tester), 0);
      expect(tester.takeException(), isNull);

      // Sign out still clears auth and returns to login.
      final _StoreHarness secondHarness = await _pumpStore(tester);
      expect(
        secondHarness.router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.home,
      );
      await tester.tap(find.byTooltip('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Login route'), findsOneWidget);
      expect(
        secondHarness.router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.login,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Settings opened directly can still go back to Home', (
      WidgetTester tester,
    ) async {
      final _StoreHarness harness = await _pumpStore(
        tester,
        initialLocation: AppRoutes.settings,
      );

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Test Customer'), findsOneWidget);
      expect(
        harness.router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.settings,
      );

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(
        harness.router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.home,
      );
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(_selectedIndex(tester), 0);

      // Direct Settings route also handles Android system back to Home.
      final _StoreHarness secondHarness = await _pumpStore(
        tester,
        initialLocation: AppRoutes.settings,
      );
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(
        secondHarness.router.routerDelegate.currentConfiguration.uri.path,
        AppRoutes.home,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'narrow screens render without overflow for four or three destinations',
      (WidgetTester tester) async {
        const Size small = Size(320, 568);
        await _pumpStore(tester, size: small, textScale: 1.3);

        expect(tester.takeException(), isNull);
        expect(
          tester
              .getSize(find.byKey(const Key('home_bottom_navigation_bar')))
              .width,
          320,
        );
        for (final String key in <String>[
          'bottom_nav_home',
          'bottom_nav_work_hire',
          'bottom_nav_cart',
          'bottom_nav_categories',
        ]) {
          expect(
            tester.getSize(find.byKey(Key(key))).width,
            moreOrLessEquals(320 / 4),
          );
        }

        await _tapNav(tester, 'Categories');
        expect(tester.takeException(), isNull);
        expect(_selectedIndex(tester), 3);

        await _tapNav(tester, 'Home');
        expect(tester.takeException(), isNull);
        expect(_selectedIndex(tester), 0);

        await _pumpStore(
          tester,
          workerHiringEnabled: false,
          size: small,
          textScale: 1.3,
        );
        expect(tester.takeException(), isNull);
        expect(_navigationBar(tester).destinations.length, 3);
        for (final String key in <String>[
          'bottom_nav_home',
          'bottom_nav_cart',
          'bottom_nav_categories',
        ]) {
          expect(
            tester.getSize(find.byKey(Key(key))).width,
            moreOrLessEquals(320 / 3),
          );
        }
        expect(
          tester
              .getSize(find.byKey(const Key('home_bottom_navigation_bar')))
              .width,
          320,
        );

        await _tapNav(tester, 'Categories');
        expect(_selectedIndex(tester), 2);
        expect(tester.takeException(), isNull);
      },
    );
  });
}

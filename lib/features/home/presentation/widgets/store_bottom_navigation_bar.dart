import 'package:flutter/material.dart';

/// Top-level storefront destinations shown in the bottom navigation bar.
enum StoreNavDestination { home, workHire, cart, categories }

/// Material 3 bottom navigation bar for the storefront home screen.
///
/// Destinations are always laid out with equal width. When Work Hire is
/// disabled the remaining destinations are redistributed automatically.
class StoreBottomNavigationBar extends StatelessWidget {
  const StoreBottomNavigationBar({
    super.key,
    required this.selectedDestination,
    required this.cartItemCount,
    required this.showWorkHire,
    required this.onDestinationSelected,
  });

  final StoreNavDestination selectedDestination;
  final int cartItemCount;
  final bool showWorkHire;
  final ValueChanged<StoreNavDestination> onDestinationSelected;

  /// Duration of the Material 3 destination selection animation.
  static const Duration selectionAnimationDuration = Duration(
    milliseconds: 300,
  );

  /// Destinations currently visible, in display order.
  static List<StoreNavDestination> destinationsFor({
    required bool showWorkHire,
  }) {
    return <StoreNavDestination>[
      StoreNavDestination.home,
      if (showWorkHire) StoreNavDestination.workHire,
      StoreNavDestination.cart,
      StoreNavDestination.categories,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme text = Theme.of(context).textTheme;
    final List<StoreNavDestination> destinations = destinationsFor(
      showWorkHire: showWorkHire,
    );
    final int selectedIndex = destinations.indexOf(selectedDestination);

    return NavigationBarTheme(
      data: NavigationBarThemeData(
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>((states) {
          final bool selected = states.contains(WidgetState.selected);
          return text.labelMedium?.copyWith(
            color: selected ? colors.primary : colors.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith<IconThemeData>((states) {
          final bool selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? colors.primary : colors.onSurfaceVariant,
          );
        }),
      ),
      child: NavigationBar(
        key: const Key('home_bottom_navigation_bar'),
        selectedIndex: selectedIndex < 0 ? 0 : selectedIndex,
        onDestinationSelected: (int index) =>
            onDestinationSelected(destinations[index]),
        animationDuration: selectionAnimationDuration,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: colors.shadow.withValues(alpha: 0.12),
        indicatorColor: colors.primaryContainer,
        elevation: 3,
        height: 72,
        destinations: <Widget>[
          for (final StoreNavDestination destination in destinations)
            _destination(destination),
        ],
      ),
    );
  }

  NavigationDestination _destination(StoreNavDestination destination) {
    switch (destination) {
      case StoreNavDestination.home:
        return const NavigationDestination(
          key: Key('bottom_nav_home'),
          icon: Icon(Icons.home_rounded),
          selectedIcon: Icon(Icons.home_rounded),
          label: 'Home',
        );
      case StoreNavDestination.workHire:
        return const NavigationDestination(
          key: Key('bottom_nav_work_hire'),
          icon: Icon(Icons.work_outline_rounded),
          selectedIcon: Icon(Icons.work_outline_rounded),
          label: 'Work Hire',
        );
      case StoreNavDestination.cart:
        return NavigationDestination(
          key: const Key('bottom_nav_cart'),
          icon: _cartIcon(),
          selectedIcon: _cartIcon(),
          label: 'Cart',
        );
      case StoreNavDestination.categories:
        return const NavigationDestination(
          key: Key('bottom_nav_categories'),
          icon: Icon(Icons.grid_view_rounded),
          selectedIcon: Icon(Icons.grid_view_rounded),
          label: 'Categories',
        );
    }
  }

  Widget _cartIcon() {
    return Badge(
      key: const Key('bottom_nav_cart_badge'),
      isLabelVisible: cartItemCount > 0,
      label: Text('$cartItemCount'),
      child: const Icon(Icons.shopping_cart_outlined),
    );
  }
}

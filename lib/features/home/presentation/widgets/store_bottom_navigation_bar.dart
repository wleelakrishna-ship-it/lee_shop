import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';

/// Top-level storefront destinations shown in the bottom navigation bar.
enum StoreNavDestination { home, categories, workHire, wishlist, account }

/// Rounded white bottom navigation bar for the Lee Shop storefront.
class StoreBottomNavigationBar extends StatelessWidget {
  const StoreBottomNavigationBar({
    super.key,
    required this.selectedDestination,
    required this.wishlistCount,
    required this.onDestinationSelected,
    this.showWorkHire = false,
  });

  final StoreNavDestination selectedDestination;
  final int wishlistCount;
  final bool showWorkHire;
  final ValueChanged<StoreNavDestination> onDestinationSelected;

  /// Duration of the Material 3 destination selection animation.
  static const Duration selectionAnimationDuration = Duration(
    milliseconds: 300,
  );

  /// Destinations currently visible, in display order.
  static List<StoreNavDestination> destinationsFor({
    bool showWorkHire = false,
  }) {
    return <StoreNavDestination>[
      StoreNavDestination.home,
      StoreNavDestination.categories,
      if (showWorkHire) StoreNavDestination.workHire,
      StoreNavDestination.wishlist,
      StoreNavDestination.account,
    ];
  }

  @override
  Widget build(BuildContext context) {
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
            color: selected ? AppTheme.brandBlue : const Color(0xFF94A3B8),
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            fontSize: 11.5,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith<IconThemeData>((states) {
          final bool selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? AppTheme.brandBlue : const Color(0xFF94A3B8),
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
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shadowColor: const Color(0xFF0F172A).withValues(alpha: 0.10),
        indicatorColor: const Color(0xFFEFF6FF),
        elevation: 8,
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
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home_rounded),
          label: 'Home',
        );
      case StoreNavDestination.categories:
        return const NavigationDestination(
          key: Key('bottom_nav_categories'),
          icon: Icon(Icons.grid_view_rounded),
          selectedIcon: Icon(Icons.grid_view_rounded),
          label: 'Categories',
        );
      case StoreNavDestination.workHire:
        return const NavigationDestination(
          key: Key('bottom_nav_work_hire'),
          icon: Icon(Icons.handyman_outlined),
          selectedIcon: Icon(Icons.handyman_rounded),
          label: 'Work Hire',
        );
      case StoreNavDestination.wishlist:
        return NavigationDestination(
          key: const Key('bottom_nav_wishlist'),
          icon: _wishlistIcon(false),
          selectedIcon: _wishlistIcon(true),
          label: 'Wishlist',
        );
      case StoreNavDestination.account:
        return const NavigationDestination(
          key: Key('bottom_nav_account'),
          icon: Icon(Icons.person_outline_rounded),
          selectedIcon: Icon(Icons.person_rounded),
          label: 'Account',
        );
    }
  }

  Widget _wishlistIcon(bool selected) {
    return Badge(
      key: const Key('bottom_nav_wishlist_badge'),
      isLabelVisible: wishlistCount > 0,
      backgroundColor: AppTheme.brandOrange,
      label: Text('$wishlistCount'),
      child: Icon(
        selected ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      ),
    );
  }
}

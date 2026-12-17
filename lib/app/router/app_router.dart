import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/env.dart';
import '../../features/admin/presentation/admin_home_screen.dart';
import '../../features/auth/presentation/forgot_password_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/cart/presentation/cart_screen.dart';
import '../../features/home/presentation/category_browse_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/orders/presentation/orders_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import 'app_routes.dart';

/// Listens to Supabase auth state changes so the router re-evaluates redirects.
class _AuthStateListenable extends ChangeNotifier {
  _AuthStateListenable() {
    if (Env.hasSupabaseConfig) {
      Supabase.instance.client.auth.onAuthStateChange.listen((_) {
        notifyListeners();
      });
    }
  }
}

// Add this helper function
bool isAuthRoute(String path) {
  return path == AppRoutes.login ||
         path == AppRoutes.register ||
         path == AppRoutes.forgotPassword;
}
/// Single source of truth for the app router.
final Provider<GoRouter> appRouterProvider = Provider<GoRouter>((ref) {
  final authListenable = _AuthStateListenable();

  bool isLoggedIn() {
    if (!Env.hasSupabaseConfig) return false;
    try {
      return Supabase.instance.client.auth.currentSession != null;
    } catch (_) {
      return false;
    }
  }

  final router = GoRouter(
    initialLocation: AppRoutes.login,
    refreshListenable: authListenable,
    redirect: (context, state) {
    final bool loggedIn = isLoggedIn();
    final String location = state.matchedLocation;

    // Not logged in → force to login (except auth routes themselves).
    if (!loggedIn && !isAuthRoute(location)) {
      return AppRoutes.login;
    }

    // If user is logged in and trying to go to /admin
    if (loggedIn && location == AppRoutes.admin) {
      final role = ref.watch(authNotifierProvider).value?.role.name;
      if (role != 'admin') {
        return AppRoutes.home; // or AppRoutes.categories
      }
    }

    return null;
    },
    routes: <RouteBase>[
      GoRoute(path: AppRoutes.home, builder: (_, _) => const HomeScreen()),
      GoRoute(path: AppRoutes.login, builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: AppRoutes.register,
        builder: (_, _) => const RegisterScreen(),
      ),
      GoRoute(
        path: AppRoutes.forgotPassword,
        builder: (_, _) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: AppRoutes.authReset,
        builder: (context, state) => const LoginScreen(resetComplete: true),
      ),
      GoRoute(
        path: AppRoutes.admin,
        builder: (_, _) => const AdminHomeScreen(),
      ),
      GoRoute(path: AppRoutes.cart, builder: (_, _) => const CartScreen()),
      GoRoute(path: AppRoutes.orders, builder: (_, _) => const OrdersScreen()),
      GoRoute(
        path: AppRoutes.categories,
        builder: (_, _) => const CategoryBrowseScreen(),
      ),
      GoRoute(
        path: AppRoutes.settings,
        builder: (_, _) => const SettingsScreen(),
      ),
    ],
  );
  return router;
});

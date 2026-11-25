import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../core/models/enums.dart';
import '../../../core/widgets/app_button.dart';
import '../../auth/presentation/providers/auth_providers.dart';

/// Branded launch screen that routes the user based on their session.
class StartupScreen extends ConsumerWidget {
  const StartupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AsyncValue<dynamic> authState = ref.watch(authNotifierProvider);

    void goNext() {
      final dynamic profile = authState.value;
      if (profile == null) {
        context.go(AppRoutes.login);
      } else if (profile.role == UserRole.admin) {
        context.go(AppRoutes.admin);
      } else {
        context.go(AppRoutes.home);
      }
    }

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              colors.surface,
              colors.primaryContainer.withValues(alpha: 0.45),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.xxl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 104,
                    height: 104,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.shopping_bag_outlined,
                      size: 56,
                      color: colors.onPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxl),
                  Text(
                    'Lee_shop',
                    style: textTheme.displaySmall?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Your neighbourhood store, delivered.',
                    textAlign: TextAlign.center,
                    style: textTheme.bodyLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 40),
                  AppButton(
                    label: authState.isLoading ? 'Loading…' : 'Continue',
                    isLoading: authState.isLoading,
                    onPressed: authState.isLoading ? null : goNext,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

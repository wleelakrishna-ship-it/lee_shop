import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/loading_view.dart';
import '../../auth/data/models/profile_model.dart';
import '../../auth/presentation/providers/auth_providers.dart';

/// Settings screen for the authenticated user.
/// Contains account management options including delete account.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authNotifierProvider);
    final isLoading = authState.isLoading;

    // Settings can be pushed from Home (normal flow) or opened directly via
    // its route (for example a deep link). In both cases Back must work and
    // return the customer to the storefront Home screen.
    return PopScope<Object?>(
      canPop: context.canPop(),
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) {
          context.go(AppRoutes.home);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(AppRoutes.home);
              }
            },
          ),
          title: const Text('Settings'),
        ),
        body: isLoading
            ? const LoadingView()
            : authState.value == null
            ? const EmptyState(
                icon: Icons.logout,
                title: 'Not signed in',
                message: 'Please sign in to access settings.',
              )
            : _buildSettingsList(context, ref, authState.value!),
      ),
    );
  }

  Widget _buildSettingsList(
    BuildContext context,
    WidgetRef ref,
    ProfileModel profile,
  ) {
    return ListView(
      children: [
        // Account section header
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Account',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),

        // Profile info card
        Card(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          child: ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(profile.fullName),
            subtitle: Text('Role: ${profile.role.name}'),
            trailing: profile.isActive
                ? const Text('Active', style: TextStyle(color: Colors.green))
                : const Text('Inactive', style: TextStyle(color: Colors.red)),
          ),
        ),
        const Divider(height: 1),

        // Delete account section
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Danger Zone',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ),

        Card(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          child: ListTile(
            leading: const Icon(Icons.delete_outline, color: Colors.red),
            title: const Text('Delete Account'),
            subtitle: const Text(
              'Deactivate your account. '
              'This cannot be undone.',
              style: TextStyle(fontSize: 12),
            ),
            onTap: profile.isActive
                ? () => _confirmDeleteAccount(context, ref)
                : null,
          ),
        ),
        const SizedBox(height: 24),

        // Sign out button
        Padding(
          padding: const EdgeInsets.all(16),
          child: AppButton(
            label: 'Sign Out',
            icon: Icons.logout,
            onPressed: () async {
              await ref.read(authNotifierProvider.notifier).signOut();
              if (context.mounted) context.go(AppRoutes.login);
            },
          ),
        ),
      ],
    );
  }

  Future<void> _confirmDeleteAccount(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account'),
        content: const Text(
          'Are you sure you want to deactivate your account? '
          'This action cannot be undone. All your data will be preserved '
          'but your account will be marked inactive.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Account'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await ref.read(authNotifierProvider.notifier).deactivateAccount();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Account deactivated successfully.'),
            backgroundColor: Colors.green,
          ),
        );
        context.go(AppRoutes.login);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed to deactivate: $e')));
      }
    }
  }
}

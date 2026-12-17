// lib/features/auth/presentation/providers/auth_notifier.dart

import 'package:flutter/material.dart';
import 'package:riverpod/riverpod.dart';
import 'package:lee_shop/core/models/user.dart'; // Adjust path if needed

// Define the AuthState
class AuthState {
  final bool isSignedIn;
  final User? user;
  final String? error;

  const AuthState({
    required this.isSignedIn,
    this.user,
    this.error,
  });

  factory AuthState.initial() => const AuthState(isSignedIn: false, user: null);

  AuthState copyWith({
    bool? isSignedIn,
    User? user,
    String? error,
  }) {
    return AuthState(
      isSignedIn: isSignedIn ?? this.isSignedIn,
      user: user ?? this.user,
      error: error ?? this.error,
    );
  }

  // Helper to check if user is an admin
  bool get isAdministrator => user?.role.name == 'admin';
}

// AuthNotifier Provider
final authNotifierProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  return AuthNotifier();
});

class AuthNotifier extends StateNotifier<AuthState> {
  AuthNotifier() : super(const AuthState.initial());

  // Simulated user data (you'll fetch this from Supabase)
  User? _currentUser;

  // Simulate auth state change (from Supabase login)
  void onAuthStateChanged(User? user) {
    _currentUser = user;

    // Update state
    final isSignedIn = user != null;

    // Set role from Supabase (e.g., 'admin' or 'customer')
    final role = user?.role ?? Role.customer;

    // Update state with user and role
    final newAuthState = AuthState(
      isSignedIn: isSignedIn,
      user: user,
      error: null,
    );

    // Notify UI
    notifyState(newAuthState);
  }

  // Method to sign out
  Future<void> signOut() async {
    // Clear current user
    _currentUser = null;

    // Update state
    notifyState(const AuthState.initial());
  }

  // Method to get user role
  String? getRole() {
    return _currentUser?.role.name;
  }

  // Getter for user
  User? get currentUser => _currentUser;

  // Method to check if user is admin
  bool get isAdministrator => _currentUser?.role.name == 'admin';
}
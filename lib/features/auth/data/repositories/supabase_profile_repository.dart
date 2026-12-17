// ignore_for_file: prefer_initializing_formals

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/models/enums.dart';
import '../models/profile_model.dart';
import 'profile_repository.dart';

/// Supabase implementation of [ProfileRepository].
class SupabaseProfileRepository implements ProfileRepository {
  SupabaseProfileRepository({required SupabaseClient client})
    : _client = client;

  final SupabaseClient _client;

  @override
  Future<ProfileModel?> getProfile(String userId) async {
    final Map<String, dynamic>? data = await _client
        .from('profiles')
        .select()
        .eq('id', userId)
        .maybeSingle();
    if (data == null) return null;
    return ProfileModel.fromJson(data);
  }

  @override
  Future<ProfileModel> createProfile({
    required String id,
    required String fullName,
    required UserRole role,
  }) async {
    final Map<String, dynamic> data = await _client
        .from('profiles')
        .insert({'id': id, 'full_name': fullName, 'role': role.name})
        .select()
        .single();
    return ProfileModel.fromJson(data);
  }

  @override
  Future<ProfileModel> updateProfile(ProfileModel profile) async {
    final Map<String, dynamic> data = await _client
        .from('profiles')
        .update(
          profile.toJson()
            ..remove('id')
            ..remove('created_at'),
        )
        .eq('id', profile.id)
        .select()
        .single();
    return ProfileModel.fromJson(data);
  }

  @override
  Future<bool> isAdmin() async {
    final String? userId = _client.auth.currentUser?.id;
    if (userId == null) return false;
    final Map<String, dynamic>? data = await _client
        .from('profiles')
        .select('role')
        .eq('id', userId)
        .maybeSingle();
    return data?['role'] == 'admin';
  }

  @override
  Future<List<ProfileModel>> getAdminProfiles() async {
    final List<dynamic> data = await _client
        .from('profiles')
        .select()
        .eq('role', 'admin');
    return data
        .map((e) => ProfileModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> deactivateProfile(String userId) async {
    await _client
        .from('profiles')
        .update({
          'is_active': false,
          'updated_at': DateTime.now().toIso8601String(),
        })
        .eq('id', userId);
  }
}

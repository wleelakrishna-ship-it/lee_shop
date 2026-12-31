// ignore_for_file: prefer_initializing_formals

import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/errors/app_exception.dart';
import '../../domain/worker_profile_input.dart';
import '../../domain/worker_verification_status.dart';
import '../models/worker_profile_model.dart';
import 'worker_hiring_repository.dart';

/// Supabase implementation of [WorkerHiringRepository].
///
/// Talks directly to `public.worker_profiles` (RLS-protected) and the
/// `work-hire-photos` bucket created by `supabase/manual/work_hire_setup.sql`.
/// Verification status, ownership, price snapshots and review metadata are
/// enforced by database triggers, not by this client.
class SupabaseWorkerHiringRepository implements WorkerHiringRepository {
  SupabaseWorkerHiringRepository({required SupabaseClient client})
    : _client = client;

  final SupabaseClient _client;

  static const String _profilesTable = 'worker_profiles';
  static const String _photoBucket = 'work-hire-photos';

  @override
  String? get currentUserId => _client.auth.currentUser?.id;

  @override
  Future<WorkerProfileModel?> getMyWorkerProfile() async {
    final String? userId = currentUserId;
    if (userId == null) return null;
    final Map<String, dynamic>? row = await _client
        .from(_profilesTable)
        .select()
        .eq('user_id', userId)
        .maybeSingle();
    if (row == null) return null;
    return WorkerProfileModel.fromJson(row);
  }

  @override
  Future<WorkerProfileModel> saveProfile(WorkerProfileInput input) async {
    final String userId = _requireUserId();
    final Map<String, dynamic>? existing = await _client
        .from(_profilesTable)
        .select('id')
        .eq('user_id', userId)
        .maybeSingle();
    final Map<String, dynamic> row;
    if (existing == null) {
      row = await _client
          .from(_profilesTable)
          .insert(input.toRow())
          .select()
          .single();
    } else {
      row = await _client
          .from(_profilesTable)
          .update(input.toRow())
          .eq('id', existing['id'] as String)
          .select()
          .single();
    }
    return WorkerProfileModel.fromJson(row);
  }

  @override
  Future<WorkerProfileModel> setAvailability({
    required bool isAvailable,
  }) async {
    final String userId = _requireUserId();
    final Map<String, dynamic> row = await _client
        .from(_profilesTable)
        .update(<String, dynamic>{'is_available': isAvailable})
        .eq('user_id', userId)
        .select()
        .single();
    return WorkerProfileModel.fromJson(row);
  }

  @override
  Future<List<WorkerProfileModel>> listProfiles({
    Set<WorkerVerificationStatus>? statuses,
  }) async {
    final Set<WorkerVerificationStatus> filter =
        statuses ??
        <WorkerVerificationStatus>{
          WorkerVerificationStatus.pending,
          WorkerVerificationStatus.approved,
        };
    var query = _client.from(_profilesTable).select();
    if (filter.isNotEmpty) {
      query = query.inFilter(
        'verification_status',
        filter.map((s) => s.dbValue).toList(growable: false),
      );
    }
    final List<dynamic> rows = await query.order('created_at', ascending: true);
    return rows
        .cast<Map<String, dynamic>>()
        .map(WorkerProfileModel.fromJson)
        .toList(growable: false);
  }

  @override
  Future<WorkerProfileModel> setWorkerStatus({
    required String workerId,
    required WorkerAdminAction action,
    String? reason,
  }) async {
    final Map<String, dynamic> row = await _client
        .from(_profilesTable)
        .update(<String, dynamic>{
          'verification_status': action.targetStatus.dbValue,
          'status_reason': action == WorkerAdminAction.approve ? null : reason,
        })
        .eq('id', workerId)
        .select()
        .single();
    return WorkerProfileModel.fromJson(row);
  }

  @override
  Future<String> uploadProfilePhoto({
    required Uint8List bytes,
    required String fileName,
  }) async {
    final String userId = _requireUserId();
    final String ext = fileName.contains('.')
        ? fileName.substring(fileName.lastIndexOf('.')).toLowerCase()
        : '.jpg';
    final String path = '$userId/${DateTime.now().millisecondsSinceEpoch}$ext';
    final String contentType = switch (ext) {
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    await _client.storage
        .from(_photoBucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(upsert: true, contentType: contentType),
        );
    return path;
  }

  @override
  String getPublicPhotoUrl(String storagePath) {
    return _client.storage.from(_photoBucket).getPublicUrl(storagePath);
  }

  String _requireUserId() {
    final String? userId = currentUserId;
    if (userId == null) {
      throw const AuthFailureException(
        'Sign in again before saving your worker profile.',
      );
    }
    return userId;
  }
}

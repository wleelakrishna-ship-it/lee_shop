// ignore_for_file: prefer_initializing_formals

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/address_model.dart';
import 'address_repository.dart';

class SupabaseAddressRepository implements AddressRepository {
  SupabaseAddressRepository({required SupabaseClient client})
    : _client = client;

  final SupabaseClient _client;

  @override
  Future<List<AddressModel>> getAddresses(String userId) async {
    final List<dynamic> data = await _client
        .from('addresses')
        .select()
        .eq('user_id', userId)
        .order('is_default', ascending: false)
        .order('created_at', ascending: false);
    return data
        .map((e) => AddressModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<AddressModel> getAddress(String addressId) async {
    final Map<String, dynamic> data = await _client
        .from('addresses')
        .select()
        .eq('id', addressId)
        .single();
    return AddressModel.fromJson(data);
  }

  @override
  Future<AddressModel> createAddress(AddressModel address) async {
    final Map<String, dynamic> data = await _client
        .from('addresses')
        .insert(
          address.toJson()
            ..remove('id')
            ..remove('created_at')
            ..remove('updated_at'),
        )
        .select()
        .single();
    return AddressModel.fromJson(data);
  }

  @override
  Future<AddressModel> updateAddress(AddressModel address) async {
    final Map<String, dynamic> data = await _client
        .from('addresses')
        .update(
          address.toJson()
            ..remove('id')
            ..remove('created_at'),
        )
        .eq('id', address.id)
        .select()
        .single();
    return AddressModel.fromJson(data);
  }

  @override
  Future<void> deleteAddress(String addressId) async {
    await _client.from('addresses').delete().eq('id', addressId);
  }

  @override
  Future<void> setDefaultAddress(String userId, String addressId) async {
    await _client
        .from('addresses')
        .update({'is_default': false})
        .eq('user_id', userId);
    await _client
        .from('addresses')
        .update({'is_default': true})
        .eq('id', addressId);
  }
}

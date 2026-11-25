// ignore_for_file: prefer_initializing_formals

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/category_model.dart';
import 'category_repository.dart';

class SupabaseCategoryRepository implements CategoryRepository {
  SupabaseCategoryRepository({required SupabaseClient client})
    : _client = client;

  final SupabaseClient _client;

  @override
  Future<List<CategoryModel>> getCategories({bool activeOnly = true}) async {
    var query = _client.from('categories').select();
    if (activeOnly) {
      query = query.eq('is_active', true);
    }
    final List<dynamic> data = await query.order('sort_order');
    return data
        .map((e) => CategoryModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<CategoryModel?> getCategory(String categoryId) async {
    final Map<String, dynamic>? data = await _client
        .from('categories')
        .select()
        .eq('id', categoryId)
        .maybeSingle();
    if (data == null) return null;
    return CategoryModel.fromJson(data);
  }

  @override
  Future<List<CategoryModel>> getChildCategories(String parentId) async {
    final List<dynamic> data = await _client
        .from('categories')
        .select()
        .eq('parent_id', parentId)
        .eq('is_active', true)
        .order('sort_order');
    return data
        .map((e) => CategoryModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<CategoryModel> createCategory(CategoryModel category) async {
    final Map<String, dynamic> data = await _client
        .from('categories')
        .insert(
          category.toJson()
            ..remove('id')
            ..remove('created_at')
            ..remove('updated_at'),
        )
        .select()
        .single();
    return CategoryModel.fromJson(data);
  }

  @override
  Future<CategoryModel> updateCategory(CategoryModel category) async {
    final Map<String, dynamic> data = await _client
        .from('categories')
        .update(
          category.toJson()
            ..remove('id')
            ..remove('created_at'),
        )
        .eq('id', category.id)
        .select()
        .single();
    return CategoryModel.fromJson(data);
  }

  @override
  Future<void> deleteCategory(String categoryId) async {
    await _client.from('categories').delete().eq('id', categoryId);
  }
}

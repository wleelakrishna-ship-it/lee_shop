// ignore_for_file: prefer_initializing_formals

import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/inventory_model.dart';
import '../models/product_image_model.dart';
import '../models/product_model.dart';
import '../models/product_variant_model.dart';
import 'product_repository.dart';

class SupabaseProductRepository implements ProductRepository {
  SupabaseProductRepository({required SupabaseClient client})
    : _client = client;

  final SupabaseClient _client;

  @override
  Future<List<ProductModel>> getProducts({
    String? categoryId,
    bool activeOnly = true,
    int limit = 50,
    int offset = 0,
  }) async {
    var query = _client
        .from('products')
        .select(
          '*, product_images(storage_path, is_primary, sort_order), inventory(quantity)',
        );
    if (categoryId != null) {
      query = query.eq('category_id', categoryId);
    }
    if (activeOnly) {
      query = query.eq('is_active', true);
    }
    final List<dynamic> data = await query
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1);
    return data
        .map((e) => ProductModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<ProductModel?> getProduct(String productId) async {
    final Map<String, dynamic>? data = await _client
        .from('products')
        .select(
          '*, product_images(storage_path, is_primary, sort_order), inventory(quantity)',
        )
        .eq('id', productId)
        .maybeSingle();
    if (data == null) return null;
    return ProductModel.fromJson(data);
  }

  @override
  Future<ProductModel> createProduct(ProductModel product) async {
    final Map<String, dynamic> data = await _client
        .from('products')
        .insert(
          product.toJson()
            ..remove('id')
            ..remove('created_at')
            ..remove('updated_at'),
        )
        .select()
        .single();
    return ProductModel.fromJson(data);
  }

  @override
  Future<ProductModel> updateProduct(ProductModel product) async {
    final Map<String, dynamic> data = await _client
        .from('products')
        .update(
          product.toJson()
            ..remove('id')
            ..remove('created_at'),
        )
        .eq('id', product.id)
        .select()
        .single();
    return ProductModel.fromJson(data);
  }

  @override
  Future<void> deleteProduct(String productId) async {
    await _client.from('products').delete().eq('id', productId);
  }

  @override
  Future<List<ProductImageModel>> getProductImages(String productId) async {
    final List<dynamic> data = await _client
        .from('product_images')
        .select()
        .eq('product_id', productId)
        .order('sort_order');
    return data
        .map((e) => ProductImageModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<ProductImageModel> addProductImage(ProductImageModel image) async {
    final Map<String, dynamic> data = await _client
        .from('product_images')
        .insert(
          image.toJson()
            ..remove('id')
            ..remove('created_at'),
        )
        .select()
        .single();
    return ProductImageModel.fromJson(data);
  }

  @override
  Future<void> deleteProductImage(String imageId) async {
    await _client.from('product_images').delete().eq('id', imageId);
  }

  @override
  Future<List<ProductVariantModel>> getProductVariants(String productId) async {
    final List<dynamic> data = await _client
        .from('product_variants')
        .select()
        .eq('product_id', productId)
        .order('created_at');
    return data
        .map((e) => ProductVariantModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<ProductVariantModel> createVariant(ProductVariantModel variant) async {
    final Map<String, dynamic> data = await _client
        .from('product_variants')
        .insert(
          variant.toJson()
            ..remove('id')
            ..remove('created_at')
            ..remove('updated_at'),
        )
        .select()
        .single();
    return ProductVariantModel.fromJson(data);
  }

  @override
  Future<ProductVariantModel> updateVariant(ProductVariantModel variant) async {
    final Map<String, dynamic> data = await _client
        .from('product_variants')
        .update(
          variant.toJson()
            ..remove('id')
            ..remove('created_at'),
        )
        .eq('id', variant.id)
        .select()
        .single();
    return ProductVariantModel.fromJson(data);
  }

  @override
  Future<void> deleteVariant(String variantId) async {
    await _client.from('product_variants').delete().eq('id', variantId);
  }

  @override
  Future<InventoryModel?> getInventory(
    String productId, {
    String? variantId,
  }) async {
    var query = _client.from('inventory').select().eq('product_id', productId);
    if (variantId != null) {
      query = query.eq('variant_id', variantId);
    } else {
      query = query.isFilter('variant_id', null);
    }
    // `UNIQUE (product_id, variant_id)` treats NULLs as distinct in Postgres,
    // so fetch the newest row rather than assuming exactly one exists.
    final List<dynamic> data = await query
        .order('updated_at', ascending: false)
        .limit(1);
    if (data.isEmpty) return null;
    return InventoryModel.fromJson(data.first as Map<String, dynamic>);
  }

  @override
  Future<InventoryModel> upsertInventory(InventoryModel inventory) async {
    final InventoryModel? existing = await getInventory(
      inventory.productId,
      variantId: inventory.variantId,
    );
    final Map<String, dynamic> payload = inventory.toJson()
      ..remove('id')
      ..remove('updated_at');

    final Map<String, dynamic> data;
    if (existing == null) {
      data = await _client.from('inventory').insert(payload).select().single();
    } else {
      data = await _client
          .from('inventory')
          .update(payload)
          .eq('id', existing.id)
          .select()
          .single();
    }
    return InventoryModel.fromJson(data);
  }

  @override
  Future<String> uploadProductImage({
    required String productId,
    required Uint8List bytes,
    required String fileName,
  }) async {
    final String ext = fileName.contains('.')
        ? fileName.substring(fileName.lastIndexOf('.')).toLowerCase()
        : '.jpg';
    final String path =
        '$productId/${DateTime.now().millisecondsSinceEpoch}$ext';
    final String contentType = switch (ext) {
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      '.gif' => 'image/gif',
      _ => 'image/jpeg',
    };
    await _client.storage
        .from('product-images')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(upsert: true, contentType: contentType),
        );
    return path;
  }

  @override
  String getPublicImageUrl(String storagePath) {
    return _client.storage.from('product-images').getPublicUrl(storagePath);
  }

  @override
  Future<void> deleteProductImageFile(String storagePath) async {
    await _client.storage.from('product-images').remove([storagePath]);
  }
}

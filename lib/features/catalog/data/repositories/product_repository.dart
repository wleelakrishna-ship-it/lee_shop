import 'dart:typed_data';

import '../models/inventory_model.dart';
import '../models/product_image_model.dart';
import '../models/product_model.dart';
import '../models/product_variant_model.dart';

/// Contract for product data access.
abstract class ProductRepository {
  Future<List<ProductModel>> getProducts({
    String? categoryId,
    bool activeOnly = true,
    int limit = 50,
    int offset = 0,
  });

  Future<ProductModel?> getProduct(String productId);
  Future<ProductModel> createProduct(ProductModel product);
  Future<ProductModel> updateProduct(ProductModel product);
  Future<void> deleteProduct(String productId);

  Future<List<ProductImageModel>> getProductImages(String productId);
  Future<ProductImageModel> addProductImage(ProductImageModel image);
  Future<void> deleteProductImage(String imageId);

  Future<List<ProductVariantModel>> getProductVariants(String productId);
  Future<ProductVariantModel> createVariant(ProductVariantModel variant);
  Future<ProductVariantModel> updateVariant(ProductVariantModel variant);
  Future<void> deleteVariant(String variantId);

  Future<InventoryModel?> getInventory(String productId, {String? variantId});
  Future<InventoryModel> upsertInventory(InventoryModel inventory);

  /// Uploads image bytes to the `product-images` storage bucket and returns
  /// the stored path.
  Future<String> uploadProductImage({
    required String productId,
    required Uint8List bytes,
    required String fileName,
  });

  /// Returns the public URL for a stored product image path.
  String getPublicImageUrl(String storagePath);

  /// Removes an image file from the `product-images` bucket.
  Future<void> deleteProductImageFile(String storagePath);
}

import '../models/category_model.dart';

/// Contract for category data access.
abstract class CategoryRepository {
  Future<List<CategoryModel>> getCategories({bool activeOnly = true});
  Future<CategoryModel?> getCategory(String categoryId);
  Future<List<CategoryModel>> getChildCategories(String parentId);
  Future<CategoryModel> createCategory(CategoryModel category);
  Future<CategoryModel> updateCategory(CategoryModel category);
  Future<void> deleteCategory(String categoryId);
}

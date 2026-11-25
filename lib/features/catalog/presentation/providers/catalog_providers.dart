import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/category_repository.dart';
import '../../data/repositories/product_repository.dart';
import '../../data/repositories/supabase_category_repository.dart';
import '../../data/repositories/supabase_product_repository.dart';
import '../../../../core/providers/supabase_provider.dart';

final Provider<CategoryRepository?> categoryRepositoryProvider =
    Provider<CategoryRepository?>((ref) {
      final client = ref.watch(supabaseClientProvider);
      if (client == null) return null;
      return SupabaseCategoryRepository(client: client);
    });

final Provider<ProductRepository?> productRepositoryProvider =
    Provider<ProductRepository?>((ref) {
      final client = ref.watch(supabaseClientProvider);
      if (client == null) return null;
      return SupabaseProductRepository(client: client);
    });

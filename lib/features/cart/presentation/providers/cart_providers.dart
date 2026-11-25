import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/cart_repository.dart';
import '../../data/repositories/supabase_cart_repository.dart';
import '../../../../core/providers/supabase_provider.dart';

final Provider<CartRepository?> cartRepositoryProvider =
    Provider<CartRepository?>((ref) {
      final client = ref.watch(supabaseClientProvider);
      if (client == null) return null;
      return SupabaseCartRepository(client: client);
    });

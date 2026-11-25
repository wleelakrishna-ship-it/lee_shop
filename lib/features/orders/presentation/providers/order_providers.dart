import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/order_repository.dart';
import '../../data/repositories/supabase_order_repository.dart';
import '../../../../core/providers/supabase_provider.dart';

final Provider<OrderRepository?> orderRepositoryProvider =
    Provider<OrderRepository?>((ref) {
      final client = ref.watch(supabaseClientProvider);
      if (client == null) return null;
      return SupabaseOrderRepository(client: client);
    });

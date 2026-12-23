import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/supabase_provider.dart';
import '../../data/repositories/review_repository.dart';
import '../../data/repositories/supabase_review_repository.dart';

final Provider<ReviewRepository?> reviewRepositoryProvider =
    Provider<ReviewRepository?>((ref) {
      final client = ref.watch(supabaseClientProvider);
      if (client == null) return null;
      return SupabaseReviewRepository(client: client);
    });

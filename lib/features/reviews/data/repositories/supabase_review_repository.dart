import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/review_model.dart';
import 'review_repository.dart';

class SupabaseReviewRepository implements ReviewRepository {
  SupabaseReviewRepository({required this._client});

  final SupabaseClient _client;

  @override
  Future<List<ReviewModel>> getProductReviews(String productId) async {
    final List<dynamic> data = await _client
        .from('product_reviews')
        .select()
        .eq('product_id', productId)
        .order('created_at', ascending: false);
    return data
        .map((e) => ReviewModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<ReviewModel>> getMyOrderReviews({
    required String orderId,
    required String userId,
  }) async {
    final List<dynamic> data = await _client
        .from('product_reviews')
        .select()
        .eq('order_id', orderId)
        .eq('user_id', userId)
        .order('created_at', ascending: false);
    return data
        .map((e) => ReviewModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<ReviewModel> upsertReview({
    required String productId,
    required String userId,
    required String orderId,
    required int rating,
    String? comment,
  }) async {
    final Map<String, dynamic> data = await _client
        .from('product_reviews')
        .upsert({
          'product_id': productId,
          'user_id': userId,
          'order_id': orderId,
          'rating': rating,
          'comment': comment,
          'updated_at': DateTime.now().toIso8601String(),
        }, onConflict: 'order_id,product_id,user_id')
        .select()
        .single();
    return ReviewModel.fromJson(data);
  }
}

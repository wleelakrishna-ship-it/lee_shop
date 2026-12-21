import '../models/review_model.dart';

/// Contract for product review data access.
abstract class ReviewRepository {
  /// Reviews for a product (newest first). Includes reviewer name when available.
  Future<List<ReviewModel>> getProductReviews(String productId);

  /// Current user's reviews for a specific order.
  Future<List<ReviewModel>> getMyOrderReviews({
    required String orderId,
    required String userId,
  });

  /// Create or update the current user's review for a product in an order.
  /// Uses the unique (order_id, product_id, user_id) constraint.
  Future<ReviewModel> upsertReview({
    required String productId,
    required String userId,
    required String orderId,
    required int rating,
    String? comment,
  });
}

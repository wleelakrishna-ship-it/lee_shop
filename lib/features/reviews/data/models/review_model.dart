/// Data model for a product review.
class ReviewModel {
  const ReviewModel({
    required this.id,
    required this.productId,
    required this.userId,
    required this.orderId,
    required this.rating,
    this.comment,
    required this.createdAt,
    required this.updatedAt,
    this.reviewerName,
  });

  final String id;
  final String productId;
  final String userId;
  final String orderId;
  final int rating;
  final String? comment;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Optional display name joined from profiles (not stored in product_reviews).
  final String? reviewerName;

  factory ReviewModel.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic>? profile =
        json['profiles'] as Map<String, dynamic>?;
    return ReviewModel(
      id: json['id'] as String,
      productId: json['product_id'] as String,
      userId: json['user_id'] as String,
      orderId: json['order_id'] as String,
      rating: (json['rating'] as num).toInt(),
      comment: json['comment'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      updatedAt: DateTime.parse(json['updated_at'] as String),
      reviewerName: profile?['full_name'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'product_id': productId,
    'user_id': userId,
    'order_id': orderId,
    'rating': rating,
    'comment': comment,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  /// Payload for insert/upsert (no id/timestamps).
  Map<String, dynamic> toInsertJson() => {
    'product_id': productId,
    'user_id': userId,
    'order_id': orderId,
    'rating': rating,
    'comment': comment,
  };

  ReviewModel copyWith({int? rating, String? comment, String? reviewerName}) {
    return ReviewModel(
      id: id,
      productId: productId,
      userId: userId,
      orderId: orderId,
      rating: rating ?? this.rating,
      comment: comment ?? this.comment,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
      reviewerName: reviewerName ?? this.reviewerName,
    );
  }
}

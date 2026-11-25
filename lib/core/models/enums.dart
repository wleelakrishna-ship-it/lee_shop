/// Shared domain enums used across features.

library;

///
/// These mirror the CHECK constraints in the database schema so that the
/// Dart layer and the database agree on allowed values.

enum UserRole { customer, admin }

enum PricingType { weight, piece }

enum ProductUnit { kg, gram, piece }

enum OrderStatus {
  pending,
  confirmed,
  preparing,
  outForDelivery,
  readyForPickup,
  delivered,
  pickedUp,
  cancelled,
}

enum FulfillmentType { delivery, pickup }

enum PaymentMethod { cod, upi }

enum PaymentStatus { pending, paid, failed, refunded }

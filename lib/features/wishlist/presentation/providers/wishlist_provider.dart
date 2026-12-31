import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local device wishlist storing product ids.
///
/// Persistence is best-effort: if SharedPreferences is unavailable (for
/// example in widget tests without a plugin mock) the in-memory set still
/// works for the current session.
class WishlistNotifier extends Notifier<Set<String>> {
  static const String storageKey = 'lee_shop_wishlist_product_ids';

  @override
  Set<String> build() {
    Future<void>.microtask(_load);
    return <String>{};
  }

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<String> stored = prefs.getStringList(storageKey) ?? <String>[];
      state = stored.toSet();
    } catch (_) {
      // Keep the empty in-memory set.
    }
  }

  Future<void> toggle(String productId) async {
    final Set<String> next = <String>{...state};
    if (!next.add(productId)) {
      next.remove(productId);
    }
    state = next;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(storageKey, next.toList());
    } catch (_) {
      // In-memory state still updated.
    }
  }

  bool contains(String productId) => state.contains(productId);
}

final NotifierProvider<WishlistNotifier, Set<String>> wishlistProvider =
    NotifierProvider<WishlistNotifier, Set<String>>(WishlistNotifier.new);

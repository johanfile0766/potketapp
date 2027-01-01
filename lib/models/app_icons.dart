import 'package:flutter/material.dart';

class AppIcons {
  AppIcons._();

  static const String emojiPrefix = 'emoji:';

  /// Returns true when [key] represents a custom or preset emoji (`emoji:🍜`).
  static bool isEmoji(String key) => key.startsWith(emojiPrefix) && key.length > emojiPrefix.length;

  /// Converts a raw emoji string (e.g. "🍜") into a storable DB icon key.
  static String toEmojiKey(String emoji) => '$emojiPrefix${emoji.trim()}';

  /// Extracts the display emoji character(s) from an `emoji:...` key.
  static String extractEmoji(String key) =>
      isEmoji(key) ? key.substring(emojiPrefix.length) : key;

  /// Renders either an emoji `Text` or a Material `Icon` cleanly at [size].
  static Widget buildGlyph(
    String key, {
    required Color color,
    double size = 20,
  }) {
    if (isEmoji(key)) {
      return Text(
        extractEmoji(key),
        style: TextStyle(fontSize: size * 1.05, height: 1.0),
        textAlign: TextAlign.center,
      );
    }
    return Icon(resolve(key), color: color, size: size);
  }

  /// Curated emoji presets covering food, transport, home, shopping, health, fun, pets, work & finance.
  static const List<String> emojis = [
    // Food & Drinks
    '🍚', '🍜', '🍱', '🍣', '🍔', '🍕', '🍟', '🌮', '🥗', '🍲',
    '🍳', '🥖', '🍰', '🍩', '🍦', '☕', '🧋', '🍵', '🥤', '🍺',
    '🍷', '🛒', '🍎', '🥩',
    // Transport & Vehicle
    '🚗', '🚕', '🚌', '🚆', '🚇', '🛵', '🏍️', '🚲', '✈️', '⛽',
    '🅿️', '🔧', '🛞', '🧼', '🚢',
    // Home & Bills
    '🏠', '🏢', '🛏️', '⚡', '💧', '📶', '📱', '💻', '📺', '🧹',
    '🧺', '🔑', '🛠️', '📦',
    // Shopping & Lifestyle
    '🛍️', '👕', '👟', '👗', '💄', '💈', '💍', '⌚', '🎧', '🎮',
    '🎬', '🎵', '📚', '🎓', '✏️', '🎨', '📸', '🎁', '💐', '🧸',
    // Health & Fitness
    '💊', '🏥', '🩺', '🦷', '🏋️', '🏃', '🧘', '⚽', '🏸', '🏊',
    // Family, Pets & Travel
    '👨‍👩‍👧', '👶', '🐶', '🐱', '🐟', '🌿', '🏖️', '🏕️', '🏨', '🗺️',
    // Income, Savings & Finance
    '💰', '💵', '💸', '💳', '🏦', '📈', '📊', '💼', '🏆', '💎',
    '🪙', '🐷', '🧾', '⚖️', '🛡️', '🎯', '⭐', '🔥', '❤️', '✨',
  ];

  static const Map<String, IconData> map = {
    'wallet': Icons.account_balance_wallet_outlined,
    'cash': Icons.payments_outlined,
    'bank': Icons.account_balance_outlined,
    'credit': Icons.credit_card_outlined,
    'ewallet': Icons.phone_android_outlined,
    'food': Icons.restaurant_outlined,
    'fastfood': Icons.fastfood_outlined,
    'bakery': Icons.bakery_dining_outlined,
    'coffee': Icons.local_cafe_outlined,
    'bar': Icons.local_bar_outlined,
    'grocery': Icons.local_grocery_store_outlined,
    'transport': Icons.directions_bus_outlined,
    'train': Icons.train_outlined,
    'taxi': Icons.local_taxi_outlined,
    'bike': Icons.two_wheeler_outlined,
    'car': Icons.directions_car_outlined,
    'repair': Icons.build_outlined,
    'fuel': Icons.local_gas_station_outlined,
    'parking': Icons.local_parking_outlined,
    'home': Icons.home_outlined,
    'apartment': Icons.apartment_outlined,
    'utilities': Icons.bolt_outlined,
    'water': Icons.water_drop_outlined,
    'internet': Icons.wifi_outlined,
    'phone': Icons.smartphone_outlined,
    'laundry': Icons.local_laundry_service_outlined,
    'shopping': Icons.shopping_bag_outlined,
    'clothes': Icons.checkroom_outlined,
    'beauty': Icons.spa_outlined,
    'gift': Icons.card_giftcard_outlined,
    'health': Icons.medical_services_outlined,
    'hospital': Icons.local_hospital_outlined,
    'pharmacy': Icons.medication_outlined,
    'fitness': Icons.fitness_center_outlined,
    'education': Icons.school_outlined,
    'book': Icons.menu_book_outlined,
    'entertainment': Icons.movie_outlined,
    'music': Icons.music_note_outlined,
    'game': Icons.sports_esports_outlined,
    'travel': Icons.flight_outlined,
    'hotel': Icons.hotel_outlined,
    'beach': Icons.beach_access_outlined,
    'pet': Icons.pets_outlined,
    'family': Icons.family_restroom_outlined,
    'child': Icons.child_care_outlined,
    'salary': Icons.work_outline,
    'bonus': Icons.stars_outlined,
    'invest': Icons.trending_up_outlined,
    'freelance': Icons.laptop_mac_outlined,
    'store': Icons.storefront_outlined,
    'refund': Icons.replay_outlined,
    'savings': Icons.savings_outlined,
    'moneybag': Icons.monetization_on_outlined,
    'transfer': Icons.swap_horiz_outlined,
    'subscription': Icons.subscriptions_outlined,
    'receipt': Icons.receipt_long_outlined,
    'tag': Icons.local_offer_outlined,
    'note': Icons.edit_note_outlined,
    'shield': Icons.shield_outlined,
    'person': Icons.person_outline,
    'haircut': Icons.content_cut_outlined,
    'diamond': Icons.diamond_outlined,
    'palette': Icons.palette_outlined,
    'sports': Icons.sports_soccer_outlined,
    'cocktail': Icons.local_bar_outlined,
    'beer': Icons.sports_bar_outlined,
    'theater': Icons.theater_comedy_outlined,
    'laptop': Icons.computer_outlined,
    'flower': Icons.local_florist_outlined,
    'heart': Icons.favorite_outline,
    'toy': Icons.toys_outlined,
    'smoke': Icons.smoking_rooms_outlined,
    'apps': Icons.apps_outlined,
    'other': Icons.more_horiz_outlined,
    'category': Icons.category_outlined,
  };

  /// 39 curated distinct colors (3x expanded from original 13) for categories, wallets, and tags.
  static const List<int> palette = [
    // Reds & Roses (6)
    0xFFDC2626, // Red
    0xFFEF4444, // Bright Red
    0xFFB91C1C, // Deep Red
    0xFFE11D48, // Rose
    0xFFF43F5E, // Coral Rose
    0xFFFB7185, // Soft Coral
    // Oranges & Ambers (6)
    0xFFEA580C, // Orange
    0xFFF97316, // Tangerine
    0xFFFB923C, // Peach Orange
    0xFFD97706, // Amber
    0xFFF59E0B, // Marigold
    0xFFEAB308, // Gold Yellow
    // Greens & Limes (7)
    0xFF84CC16, // Lime Bright
    0xFF65A30D, // Lime
    0xFF4D7C0F, // Olive Green
    0xFF22C55E, // Fresh Green
    0xFF16A34A, // Green
    0xFF15803D, // Forest Green
    0xFF10B981, // Emerald
    // Teals & Cyans (6)
    0xFF0D9488, // Teal
    0xFF14B8A6, // Mint Teal
    0xFF2DD4BF, // Bright Mint
    0xFF0891B2, // Cyan Deep
    0xFF06B6D4, // Cyan
    0xFF0EA5E9, // Sky
    // Blues & Indigos (5)
    0xFF38BDF8, // Light Sky
    0xFF2563EB, // Blue
    0xFF3B82F6, // Royal Blue
    0xFF1D4ED8, // Cobalt
    0xFF4F46E5, // Indigo Deep
    // Purples & Pinks (5)
    0xFF6366F1, // Indigo
    0xFF7C3AED, // Violet
    0xFF9333EA, // Purple
    0xFFC026D3, // Fuchsia
    0xFFDB2777, // Pink
    // Browns & Neutrals (4)
    0xFF92400E, // Mocha Brown
    0xFFA16207, // Bronze
    0xFF64748B, // Cool Slate
    0xFF475569, // Slate
  ];

  static IconData resolve(String key) {
    return map[key] ?? Icons.category_outlined;
  }
}

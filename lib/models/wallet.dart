import 'enums.dart';

class Wallet {
  const Wallet({
    this.id,
    required this.name,
    required this.walletType,
    required this.initialBalanceSatang,
    required this.color,
    required this.icon,
    this.isArchived = false,
    required this.createdAt,
  });

  final int? id;
  final String name;
  final WalletType walletType;
  final int initialBalanceSatang;
  final int color;
  final String icon;
  final bool isArchived;
  final int createdAt;

  Wallet copyWith({
    int? id,
    String? name,
    WalletType? walletType,
    int? initialBalanceSatang,
    int? color,
    String? icon,
    bool? isArchived,
    int? createdAt,
  }) {
    return Wallet(
      id: id ?? this.id,
      name: name ?? this.name,
      walletType: walletType ?? this.walletType,
      initialBalanceSatang: initialBalanceSatang ?? this.initialBalanceSatang,
      color: color ?? this.color,
      icon: icon ?? this.icon,
      isArchived: isArchived ?? this.isArchived,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'name': name,
      'wallet_type': walletType.dbValue,
      'initial_balance_satang': initialBalanceSatang,
      'color': color,
      'icon': icon,
      'is_archived': isArchived ? 1 : 0,
      'created_at': createdAt,
    };
  }

  factory Wallet.fromMap(Map<String, Object?> map) {
    return Wallet(
      id: map['id'] as int?,
      name: map['name'] as String,
      walletType: WalletType.fromDb(map['wallet_type'] as String),
      initialBalanceSatang: map['initial_balance_satang'] as int? ?? 0,
      color: map['color'] as int? ?? 0xFF2563EB,
      icon: map['icon'] as String? ?? 'wallet',
      isArchived: (map['is_archived'] as int? ?? 0) == 1,
      createdAt: map['created_at'] as int? ?? 0,
    );
  }
}

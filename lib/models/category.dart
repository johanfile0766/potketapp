import 'enums.dart';

class CategoryModel {
  const CategoryModel({
    this.id,
    required this.name,
    required this.type,
    required this.color,
    required this.icon,
    this.sortOrder = 0,
  });

  final int? id;
  final String name;
  final TransactionType type;
  final int color;
  final String icon;
  final int sortOrder;

  CategoryModel copyWith({
    int? id,
    String? name,
    TransactionType? type,
    int? color,
    String? icon,
    int? sortOrder,
  }) {
    return CategoryModel(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      color: color ?? this.color,
      icon: icon ?? this.icon,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'name': name,
      'type': type.dbValue,
      'color': color,
      'icon': icon,
      'sort_order': sortOrder,
    };
  }

  factory CategoryModel.fromMap(Map<String, Object?> map) {
    return CategoryModel(
      id: map['id'] as int?,
      name: map['name'] as String,
      type: TransactionType.fromDb(map['type'] as String),
      color: map['color'] as int? ?? 0xFF0EA5E9,
      icon: map['icon'] as String? ?? 'category',
      sortOrder: map['sort_order'] as int? ?? 0,
    );
  }
}

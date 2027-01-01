class TagModel {
  const TagModel({
    this.id,
    required this.name,
    required this.color,
  });

  final int? id;
  final String name;
  final int color;

  TagModel copyWith({
    int? id,
    String? name,
    int? color,
  }) {
    return TagModel(
      id: id ?? this.id,
      name: name ?? this.name,
      color: color ?? this.color,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'name': name,
      'color': color,
    };
  }

  factory TagModel.fromMap(Map<String, Object?> map) {
    return TagModel(
      id: map['id'] as int?,
      name: map['name'] as String,
      color: map['color'] as int? ?? 0xFF6366F1,
    );
  }
}

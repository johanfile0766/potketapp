import 'dart:convert';

class AutoRule {
  const AutoRule({
    this.id,
    required this.name,
    required this.matchKeyword,
    this.targetType = 'all',
    this.categoryId,
    this.tagIds = const [],
    this.priority = 0,
    this.isActive = true,
    required this.createdAt,
  });

  final int? id;
  final String name;
  final String matchKeyword;
  final String targetType; // 'all' | 'income' | 'expense'
  final int? categoryId;
  final List<int> tagIds;
  final int priority;
  final bool isActive;
  final int createdAt;

  bool matches({required String note, required String txType}) {
    if (!isActive) return false;
    final kw = matchKeyword.trim().toLowerCase();
    if (kw.isEmpty) return false;
    if (targetType != 'all' && targetType != txType) return false;
    return note.toLowerCase().contains(kw);
  }

  AutoRule copyWith({
    int? id,
    String? name,
    String? matchKeyword,
    String? targetType,
    int? categoryId,
    bool clearCategoryId = false,
    List<int>? tagIds,
    int? priority,
    bool? isActive,
    int? createdAt,
  }) {
    return AutoRule(
      id: id ?? this.id,
      name: name ?? this.name,
      matchKeyword: matchKeyword ?? this.matchKeyword,
      targetType: targetType ?? this.targetType,
      categoryId: clearCategoryId ? null : (categoryId ?? this.categoryId),
      tagIds: tagIds ?? this.tagIds,
      priority: priority ?? this.priority,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'name': name.trim(),
      'match_keyword': matchKeyword.trim(),
      'target_type': targetType,
      'category_id': categoryId,
      'tag_ids_json': jsonEncode(tagIds),
      'priority': priority,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt,
    };
  }

  factory AutoRule.fromMap(Map<String, Object?> map) {
    final rawTags = map['tag_ids_json'] as String?;
    final decodedTags = <int>[];
    if (rawTags != null && rawTags.isNotEmpty) {
      try {
        final list = jsonDecode(rawTags);
        if (list is List) {
          decodedTags.addAll(list.whereType<num>().map((e) => e.toInt()));
        }
      } catch (_) {
        // Ignore malformed JSON instead of crashing app load.
      }
    }
    return AutoRule(
      id: map['id'] as int?,
      name: map['name'] as String,
      matchKeyword: map['match_keyword'] as String,
      targetType: map['target_type'] as String? ?? 'all',
      categoryId: map['category_id'] as int?,
      tagIds: decodedTags,
      priority: map['priority'] as int? ?? 0,
      isActive: (map['is_active'] as int? ?? 1) == 1,
      createdAt: map['created_at'] as int? ?? 0,
    );
  }
}

class ImportBatch {
  const ImportBatch({
    required this.id,
    required this.label,
    required this.createdAt,
    required this.importedCount,
    required this.skippedDupCount,
    this.isRolledBack = false,
  });

  final String id;
  final String label;
  final int createdAt;
  final int importedCount;
  final int skippedDupCount;
  final bool isRolledBack;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'label': label,
      'created_at': createdAt,
      'imported_count': importedCount,
      'skipped_dup_count': skippedDupCount,
      'is_rolled_back': isRolledBack ? 1 : 0,
    };
  }

  factory ImportBatch.fromMap(Map<String, Object?> map) {
    return ImportBatch(
      id: map['id'] as String,
      label: map['label'] as String? ?? 'Bulk Import',
      createdAt: map['created_at'] as int? ?? 0,
      importedCount: map['imported_count'] as int? ?? 0,
      skippedDupCount: map['skipped_dup_count'] as int? ?? 0,
      isRolledBack: (map['is_rolled_back'] as int? ?? 0) == 1,
    );
  }
}

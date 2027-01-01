import 'dart:convert';

import 'enums.dart';

class TransactionFilter {
  const TransactionFilter({
    this.queryText = '',
    this.typeFilter,
    this.walletIds = const [],
    this.categoryIds = const [],
    this.tagIds = const [],
    this.tagLogic = TagFilterLogic.or,
    this.recurrenceFilter = RecurrenceFilter.all,
    this.dateScope = DateScope.month,
    this.startAt,
    this.endAt,
    this.includeCancelled = false,
    this.feedTabMode,
    this.todayCutoffMs,
  });

  final String queryText;
  final TransactionType? typeFilter; // null = all
  final List<int> walletIds;
  final List<int> categoryIds;
  final List<int> tagIds;
  final TagFilterLogic tagLogic;
  final RecurrenceFilter recurrenceFilter;
  final DateScope dateScope;
  final int? startAt;
  final int? endAt;
  final bool includeCancelled;

  /// Optional tab separation for the Cashflow feed:
  /// - [FeedTabMode.upToToday]: only rows with transaction_at <= todayCutoffMs
  /// - [FeedTabMode.future]: only future/scheduled rows (transaction_at > todayCutoffMs OR status = 'scheduled')
  final FeedTabMode? feedTabMode;
  final int? todayCutoffMs;

  bool get hasActiveFilters =>
      queryText.trim().isNotEmpty ||
      typeFilter != null ||
      walletIds.isNotEmpty ||
      categoryIds.isNotEmpty ||
      tagIds.isNotEmpty ||
      recurrenceFilter != RecurrenceFilter.all;

  TransactionFilter copyWith({
    String? queryText,
    TransactionType? typeFilter,
    bool clearTypeFilter = false,
    List<int>? walletIds,
    List<int>? categoryIds,
    List<int>? tagIds,
    TagFilterLogic? tagLogic,
    RecurrenceFilter? recurrenceFilter,
    DateScope? dateScope,
    int? startAt,
    bool clearStartAt = false,
    int? endAt,
    bool clearEndAt = false,
    bool? includeCancelled,
    FeedTabMode? feedTabMode,
    bool clearFeedTabMode = false,
    int? todayCutoffMs,
  }) {
    return TransactionFilter(
      queryText: queryText ?? this.queryText,
      typeFilter: clearTypeFilter ? null : (typeFilter ?? this.typeFilter),
      walletIds: walletIds ?? this.walletIds,
      categoryIds: categoryIds ?? this.categoryIds,
      tagIds: tagIds ?? this.tagIds,
      tagLogic: tagLogic ?? this.tagLogic,
      recurrenceFilter: recurrenceFilter ?? this.recurrenceFilter,
      dateScope: dateScope ?? this.dateScope,
      startAt: clearStartAt ? null : (startAt ?? this.startAt),
      endAt: clearEndAt ? null : (endAt ?? this.endAt),
      includeCancelled: includeCancelled ?? this.includeCancelled,
      feedTabMode:
          clearFeedTabMode ? null : (feedTabMode ?? this.feedTabMode),
      todayCutoffMs: todayCutoffMs ?? this.todayCutoffMs,
    );
  }
}

class FilterPreset {
  const FilterPreset({
    this.id,
    required this.name,
    this.queryText = '',
    this.typeFilter = 'all',
    this.walletIds = const [],
    this.categoryIds = const [],
    this.tagIds = const [],
    this.tagLogic = TagFilterLogic.or,
    this.recurrenceFilter = RecurrenceFilter.all,
    this.dateScope = DateScope.month,
    this.sortOrder = 0,
    required this.createdAt,
  });

  final int? id;
  final String name;
  final String queryText;
  final String typeFilter; // 'all' | 'income' | 'expense'
  final List<int> walletIds;
  final List<int> categoryIds;
  final List<int> tagIds;
  final TagFilterLogic tagLogic;
  final RecurrenceFilter recurrenceFilter;
  final DateScope dateScope;
  final int sortOrder;
  final int createdAt;

  TransactionFilter toTransactionFilter() {
    return TransactionFilter(
      queryText: queryText,
      typeFilter:
          typeFilter == 'all' ? null : TransactionType.fromDb(typeFilter),
      walletIds: walletIds,
      categoryIds: categoryIds,
      tagIds: tagIds,
      tagLogic: tagLogic,
      recurrenceFilter: recurrenceFilter,
      dateScope: dateScope,
    );
  }

  FilterPreset copyWith({
    int? id,
    String? name,
    String? queryText,
    String? typeFilter,
    List<int>? walletIds,
    List<int>? categoryIds,
    List<int>? tagIds,
    TagFilterLogic? tagLogic,
    RecurrenceFilter? recurrenceFilter,
    DateScope? dateScope,
    int? sortOrder,
    int? createdAt,
  }) {
    return FilterPreset(
      id: id ?? this.id,
      name: name ?? this.name,
      queryText: queryText ?? this.queryText,
      typeFilter: typeFilter ?? this.typeFilter,
      walletIds: walletIds ?? this.walletIds,
      categoryIds: categoryIds ?? this.categoryIds,
      tagIds: tagIds ?? this.tagIds,
      tagLogic: tagLogic ?? this.tagLogic,
      recurrenceFilter: recurrenceFilter ?? this.recurrenceFilter,
      dateScope: dateScope ?? this.dateScope,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'name': name,
      'query_text': queryText,
      'type_filter': typeFilter,
      'wallet_ids_json': jsonEncode(walletIds),
      'category_ids_json': jsonEncode(categoryIds),
      'tag_ids_json': jsonEncode(tagIds),
      'tag_logic': tagLogic.dbValue,
      'recurrence_filter': recurrenceFilter.dbValue,
      'date_scope': dateScope.dbValue,
      'sort_order': sortOrder,
      'created_at': createdAt,
    };
  }

  factory FilterPreset.fromMap(Map<String, Object?> map) {
    return FilterPreset(
      id: map['id'] as int?,
      name: map['name'] as String,
      queryText: map['query_text'] as String? ?? '',
      typeFilter: map['type_filter'] as String? ?? 'all',
      walletIds: _decodeIntList(map['wallet_ids_json'] as String?),
      categoryIds: _decodeIntList(map['category_ids_json'] as String?),
      tagIds: _decodeIntList(map['tag_ids_json'] as String?),
      tagLogic: TagFilterLogic.fromDb(map['tag_logic'] as String? ?? 'OR'),
      recurrenceFilter:
          RecurrenceFilter.fromDb(map['recurrence_filter'] as String? ?? 'all'),
      dateScope: DateScope.fromDb(map['date_scope'] as String? ?? 'month'),
      sortOrder: map['sort_order'] as int? ?? 0,
      createdAt: map['created_at'] as int? ?? 0,
    );
  }

  static List<int> _decodeIntList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded.whereType<num>().map((e) => e.toInt()).toList();
  }
}

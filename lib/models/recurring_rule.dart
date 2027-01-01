import 'enums.dart';

class RecurringRule {
  const RecurringRule({
    this.id,
    required this.type,
    required this.amountSatang,
    this.totalPrincipalSatang,
    required this.note,
    required this.categoryId,
    required this.walletId,
    required this.intervalType,
    required this.intervalValue,
    required this.startAt,
    this.endAt,
    this.totalOccurrences,
    this.isInstallment = false,
    this.reminderOffsetMinutes,
    this.isActive = true,
  });

  final int? id;
  final TransactionType type;
  final int amountSatang;
  final int? totalPrincipalSatang;
  final String note;
  final int categoryId;
  final int walletId;
  final RecurrenceIntervalType intervalType;
  final int intervalValue;
  final int startAt;
  final int? endAt;
  final int? totalOccurrences;
  final bool isInstallment;
  final int? reminderOffsetMinutes;
  final bool isActive;

  RecurringRule copyWith({
    int? id,
    TransactionType? type,
    int? amountSatang,
    int? totalPrincipalSatang,
    String? note,
    int? categoryId,
    int? walletId,
    RecurrenceIntervalType? intervalType,
    int? intervalValue,
    int? startAt,
    int? endAt,
    bool clearEndAt = false,
    int? totalOccurrences,
    bool clearTotalOccurrences = false,
    bool? isInstallment,
    int? reminderOffsetMinutes,
    bool clearReminderOffset = false,
    bool? isActive,
  }) {
    return RecurringRule(
      id: id ?? this.id,
      type: type ?? this.type,
      amountSatang: amountSatang ?? this.amountSatang,
      totalPrincipalSatang: totalPrincipalSatang ?? this.totalPrincipalSatang,
      note: note ?? this.note,
      categoryId: categoryId ?? this.categoryId,
      walletId: walletId ?? this.walletId,
      intervalType: intervalType ?? this.intervalType,
      intervalValue: intervalValue ?? this.intervalValue,
      startAt: startAt ?? this.startAt,
      endAt: clearEndAt ? null : (endAt ?? this.endAt),
      totalOccurrences: clearTotalOccurrences
          ? null
          : (totalOccurrences ?? this.totalOccurrences),
      isInstallment: isInstallment ?? this.isInstallment,
      reminderOffsetMinutes: clearReminderOffset
          ? null
          : (reminderOffsetMinutes ?? this.reminderOffsetMinutes),
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'type': type.dbValue,
      'amount_satang': amountSatang,
      'total_principal_satang': totalPrincipalSatang,
      'note': note,
      'category_id': categoryId,
      'wallet_id': walletId,
      'interval_type': intervalType.dbValue,
      'interval_value': intervalValue,
      'start_at': startAt,
      'end_at': endAt,
      'total_occurrences': totalOccurrences,
      'is_installment': isInstallment ? 1 : 0,
      'reminder_offset_minutes': reminderOffsetMinutes,
      'is_active': isActive ? 1 : 0,
    };
  }

  factory RecurringRule.fromMap(Map<String, Object?> map) {
    return RecurringRule(
      id: map['id'] as int?,
      type: TransactionType.fromDb(map['type'] as String),
      amountSatang: map['amount_satang'] as int? ?? 0,
      totalPrincipalSatang: map['total_principal_satang'] as int?,
      note: map['note'] as String? ?? '',
      categoryId: map['category_id'] as int,
      walletId: map['wallet_id'] as int,
      intervalType: RecurrenceIntervalType.fromDb(map['interval_type'] as String),
      intervalValue: map['interval_value'] as int? ?? 1,
      startAt: map['start_at'] as int,
      endAt: map['end_at'] as int?,
      totalOccurrences: map['total_occurrences'] as int?,
      isInstallment: (map['is_installment'] as int? ?? 0) == 1,
      reminderOffsetMinutes: map['reminder_offset_minutes'] as int?,
      isActive: (map['is_active'] as int? ?? 1) == 1,
    );
  }
}

class RecurringRuleSummary {
  const RecurringRuleSummary({
    required this.rule,
    required this.categoryName,
    required this.categoryColor,
    required this.categoryIcon,
    required this.walletName,
    required this.postedCount,
    required this.scheduledCount,
    this.nextScheduledAt,
    this.tagIds = const [],
  });

  final RecurringRule rule;
  final String categoryName;
  final int categoryColor;
  final String categoryIcon;
  final String walletName;
  final int postedCount;
  final int scheduledCount;
  final int? nextScheduledAt;
  final List<int> tagIds;
}

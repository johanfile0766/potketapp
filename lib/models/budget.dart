import 'enums.dart';

class BudgetModel {
  const BudgetModel({
    this.id,
    required this.scopeType,
    this.scopeId,
    required this.limitSatang,
    required this.cycleType,
    this.startDate,
    this.endDate,
    this.isActive = true,
    this.deletedAt,
  });

  final int? id;
  final BudgetScopeType scopeType;
  final int? scopeId;
  final int limitSatang;
  final BudgetCycleType cycleType;
  final int? startDate;
  final int? endDate;
  final bool isActive;
  final int? deletedAt;

  BudgetModel copyWith({
    int? id,
    BudgetScopeType? scopeType,
    int? scopeId,
    int? limitSatang,
    BudgetCycleType? cycleType,
    int? startDate,
    int? endDate,
    bool? isActive,
    int? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return BudgetModel(
      id: id ?? this.id,
      scopeType: scopeType ?? this.scopeType,
      scopeId: scopeId ?? this.scopeId,
      limitSatang: limitSatang ?? this.limitSatang,
      cycleType: cycleType ?? this.cycleType,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      isActive: isActive ?? this.isActive,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'scope_type': scopeType.dbValue,
      'scope_id': scopeId,
      'limit_satang': limitSatang,
      'cycle_type': cycleType.dbValue,
      'start_date': startDate,
      'end_date': endDate,
      'is_active': isActive ? 1 : 0,
      'deleted_at': deletedAt,
    };
  }

  factory BudgetModel.fromMap(Map<String, Object?> map) {
    return BudgetModel(
      id: map['id'] as int?,
      scopeType: BudgetScopeType.fromDb(map['scope_type'] as String),
      scopeId: map['scope_id'] as int?,
      limitSatang: map['limit_satang'] as int? ?? 0,
      cycleType: BudgetCycleType.fromDb(map['cycle_type'] as String),
      startDate: map['start_date'] as int?,
      endDate: map['end_date'] as int?,
      isActive: (map['is_active'] as int? ?? 1) == 1,
      deletedAt: map['deleted_at'] as int?,
    );
  }
}

class BudgetProgress {
  const BudgetProgress({
    required this.budget,
    required this.label,
    required this.color,
    required this.postedSatang,
    required this.scheduledSatang,
    required this.periodStart,
    required this.periodEnd,
    required this.daysRemaining,
  });

  final BudgetModel budget;
  final String label;
  final int color;
  final int postedSatang;
  final int scheduledSatang;
  final DateTime periodStart;
  final DateTime periodEnd;
  final int daysRemaining;

  int get committedSatang => postedSatang + scheduledSatang;
  int get remainingSatang => budget.limitSatang - committedSatang;

  /// Safe daily allowance using integer floor division (never returns negative).
  int get dailyAllowanceSatang {
    if (remainingSatang <= 0) return 0;
    final safeDays = daysRemaining <= 0 ? 1 : daysRemaining;
    return remainingSatang ~/ safeDays;
  }

  /// Display-only percentage for UI progress bar.
  double get usagePercentUi {
    if (budget.limitSatang <= 0) return 0.0;
    return (committedSatang * 100.0) / budget.limitSatang;
  }

  double get postedPercentUi {
    if (budget.limitSatang <= 0) return 0.0;
    return (postedSatang * 100.0) / budget.limitSatang;
  }
}

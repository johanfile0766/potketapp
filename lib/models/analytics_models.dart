import 'enums.dart';

class PeriodRange {
  const PeriodRange({
    required this.start,
    required this.end,
    required this.label,
  });

  final DateTime start; // inclusive
  final DateTime end; // inclusive

  final String label;

  int get startMs => start.millisecondsSinceEpoch;
  int get endMs => end.millisecondsSinceEpoch;
}

class CashflowSummary {
  const CashflowSummary({
    required this.incomeSatang,
    required this.expenseSatang,
    required this.transactionCount,
  });

  final int incomeSatang;
  final int expenseSatang;
  final int transactionCount;

  int get netSatang => incomeSatang - expenseSatang;
}

class DeltaMetric {
  const DeltaMetric({
    required this.currentSatang,
    required this.previousSatang,
    required this.isIncomeMetric,
  });

  final int currentSatang;
  final int previousSatang;
  final bool isIncomeMetric;

  int get diffSatang => currentSatang - previousSatang;

  /// True when previous period had 0 and current period has > 0.
  /// UI should display "ใหม่" instead of dividing by zero.
  bool get isNew => previousSatang == 0 && currentSatang > 0;

  /// Display-only percent change (null when [isNew] to prevent Infinity/NaN).
  double? get percentChangeUi {
    if (previousSatang == 0) {
      return currentSatang == 0 ? 0.0 : null;
    }
    return ((currentSatang - previousSatang) * 100.0) / previousSatang;
  }

  bool get isIncrease => diffSatang > 0;
  bool get isDecrease => diffSatang < 0;

  /// Reverses semantic good/bad polarity automatically for income vs expense.
  /// Expense up = bad (false), Expense down = good (true).
  /// Income up = good (true), Income down = bad (false).
  bool? get isFavorable {
    if (diffSatang == 0) return null;
    return isIncomeMetric ? diffSatang > 0 : diffSatang < 0;
  }
}

class CategoryBreakdownItem {
  const CategoryBreakdownItem({
    required this.categoryId,
    required this.name,
    required this.color,
    required this.icon,
    required this.amountSatang,
    required this.previousSatang,
    required this.transactionCount,
    required this.sharePercentUi,
    this.delta,
  });

  final int categoryId;
  final String name;
  final int color;
  final String icon;
  final int amountSatang;
  final int previousSatang;
  final int transactionCount;
  final double sharePercentUi;
  final DeltaMetric? delta;
}

class TagBreakdownItem {
  const TagBreakdownItem({
    required this.tagId,
    required this.name,
    required this.color,
    required this.amountSatang,
    required this.previousSatang,
    required this.transactionCount,
    required this.sharePercentUi,
    this.delta,
  });

  final int tagId;
  final String name;
  final int color;
  final int amountSatang;
  final int previousSatang;
  final int transactionCount;
  final double sharePercentUi;
  final DeltaMetric? delta;
}

class AnalyticsSnapshot {
  const AnalyticsSnapshot({
    required this.scope,
    required this.type,
    required this.currentRange,
    this.comparisonRange,
    required this.comparisonMode,
    required this.fairComparisonMode,
    required this.currentGrandTotalSatang,
    required this.currentDistinctTransactionCount,
    required this.previousGrandTotalSatang,
    this.grandTotalDelta,
    required this.incomeSummary,
    required this.expenseSummary,
    this.incomeDelta,
    this.expenseDelta,
    required this.categories,
    required this.tags,
  });

  final DateScope scope;
  final TransactionType type;
  final PeriodRange? currentRange;
  final PeriodRange? comparisonRange;
  final ComparisonMode comparisonMode;
  final FairComparisonMode fairComparisonMode;

  /// Strictly aggregated from DISTINCT transaction.id so multi-tag items are never double-counted.
  final int currentGrandTotalSatang;
  final int currentDistinctTransactionCount;
  final int previousGrandTotalSatang;
  final DeltaMetric? grandTotalDelta;

  final CashflowSummary incomeSummary;
  final CashflowSummary expenseSummary;
  final DeltaMetric? incomeDelta;
  final DeltaMetric? expenseDelta;

  final List<CategoryBreakdownItem> categories;
  final List<TagBreakdownItem> tags;
}

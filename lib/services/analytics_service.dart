import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';

import '../database/db_helper.dart';
import '../models/analytics_models.dart';
import '../models/enums.dart';
import '../models/filter_preset.dart';
import '../models/money_utils.dart';
import 'recurrence_service.dart';

class AnalyticsService {
  AnalyticsService(this._dbHelper);

  final DbHelper _dbHelper;

  /// Computes the active [PeriodRange] for [scope] anchored at [anchorDate],
  /// honoring user preferences [weekStartDay] (1=Mon, 7=Sun) and [monthStartDay] (1..28).
  static PeriodRange? resolveRange({
    required DateScope scope,
    required DateTime anchorDate,
    int weekStartDay = DateTime.monday,
    int monthStartDay = 1,
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    final anchor = DateTime(anchorDate.year, anchorDate.month, anchorDate.day);

    switch (scope) {
      case DateScope.all:
        return null;

      case DateScope.week:
        final diff = (anchor.weekday - weekStartDay + 7) % 7;
        final start = DateTime(anchor.year, anchor.month, anchor.day - diff);
        final end = DateTime(start.year, start.month, start.day + 6, 23, 59, 59, 999);
        final fmt = DateFormat('d MMM', 'th');
        return PeriodRange(
          start: start,
          end: end,
          label: '${fmt.format(start)} – ${fmt.format(end)}',
        );

      case DateScope.month:
        final clampedStartDay = monthStartDay.clamp(1, 28);
        late DateTime start;
        if (anchor.day >= clampedStartDay) {
          start = DateTime(anchor.year, anchor.month, clampedStartDay);
        } else {
          final prevMonth = RecurrenceService.addMonthsClamped(
            DateTime(anchor.year, anchor.month, 1),
            -1,
          );
          start = DateTime(prevMonth.year, prevMonth.month, clampedStartDay);
        }
        final nextCycle = RecurrenceService.addMonthsClamped(start, 1);
        final end = nextCycle.subtract(const Duration(milliseconds: 1));
        final fmt = clampedStartDay == 1
            ? DateFormat('MMMM yyyy', 'th')
            : DateFormat('d MMM yy', 'th');
        final label = clampedStartDay == 1
            ? fmt.format(start)
            : '${fmt.format(start)} – ${fmt.format(end)}';
        return PeriodRange(start: start, end: end, label: label);

      case DateScope.year:
        final start = DateTime(anchor.year, 1, 1);
        final end = DateTime(anchor.year, 12, 31, 23, 59, 59, 999);
        return PeriodRange(
          start: start,
          end: end,
          label: 'ปี ${anchor.year + 543} (${anchor.year})',
        );

      case DateScope.custom:
        final s = customStart ?? DateTime(anchor.year, anchor.month, 1);
        final e = customEnd ?? anchor;
        final start = DateTime(s.year, s.month, s.day);
        final end = DateTime(e.year, e.month, e.day, 23, 59, 59, 999);
        final fmt = DateFormat('d MMM yy', 'th');
        return PeriodRange(
          start: start,
          end: end,
          label: '${fmt.format(start)} – ${fmt.format(end)}',
        );
    }
  }

  /// Moves [anchorDate] forward/backward by [delta] units of [scope].
  static DateTime shiftAnchor({
    required DateScope scope,
    required DateTime anchorDate,
    required int delta,
  }) {
    switch (scope) {
      case DateScope.all:
      case DateScope.custom:
        return anchorDate;
      case DateScope.week:
        return anchorDate.add(Duration(days: delta * 7));
      case DateScope.month:
        return RecurrenceService.addMonthsClamped(anchorDate, delta);
      case DateScope.year:
        return RecurrenceService.addMonthsClamped(anchorDate, delta * 12);
    }
  }

  /// Resolves the previous/comparison [PeriodRange] for MoM/WoW/YoY delta.
  /// Returns null when [scope] is [DateScope.all] or [comparisonMode] is [ComparisonMode.none].
  /// When [fairMode] is [FairComparisonMode.mtd], truncates the comparison window to match
  /// the elapsed days within the active current period (e.g. days 1–15 vs days 1–15 last month).
  static PeriodRange? resolveComparisonRange({
    required DateScope scope,
    required PeriodRange? currentRange,
    required ComparisonMode comparisonMode,
    required FairComparisonMode fairMode,
    DateTime? nowOverride,
  }) {
    if (scope == DateScope.all ||
        currentRange == null ||
        comparisonMode == ComparisonMode.none) {
      return null;
    }

    final now = nowOverride ?? DateTime.now();
    late DateTime prevStart;
    late DateTime prevFullEnd;

    if (comparisonMode == ComparisonMode.yearOverYear || scope == DateScope.year) {
      prevStart = RecurrenceService.addMonthsClamped(currentRange.start, -12);
      final rawEnd = RecurrenceService.addMonthsClamped(
        DateTime(currentRange.end.year, currentRange.end.month, currentRange.end.day),
        -12,
      );
      prevFullEnd = DateTime(rawEnd.year, rawEnd.month, rawEnd.day, 23, 59, 59, 999);
    } else {
      switch (scope) {
        case DateScope.week:
          prevStart = currentRange.start.subtract(const Duration(days: 7));
          prevFullEnd = currentRange.end.subtract(const Duration(days: 7));
          break;
        case DateScope.month:
          prevStart = RecurrenceService.addMonthsClamped(currentRange.start, -1);
          prevFullEnd = currentRange.start.subtract(const Duration(milliseconds: 1));
          break;
        case DateScope.custom:
          final spanDays =
              DateTime(currentRange.end.year, currentRange.end.month, currentRange.end.day)
                  .difference(
                    DateTime(currentRange.start.year, currentRange.start.month, currentRange.start.day),
                  )
                  .inDays +
                  1;
          prevStart = currentRange.start.subtract(Duration(days: spanDays));
          prevFullEnd = currentRange.start.subtract(const Duration(milliseconds: 1));
          break;
        case DateScope.all:
        case DateScope.year:
          return null;
      }
    }

    DateTime effectiveEnd = prevFullEnd;
    if (fairMode == FairComparisonMode.mtd) {
      // Only clip when now falls inside the current period (e.g. comparing day 1..15 vs day 1..15).
      final isCurrentOngoing =
          !now.isBefore(currentRange.start) && !now.isAfter(currentRange.end);
      final elapsedDayCount = isCurrentOngoing
          ? DateTime(now.year, now.month, now.day)
              .difference(
                DateTime(currentRange.start.year, currentRange.start.month, currentRange.start.day),
              )
              .inDays
          : DateTime(currentRange.end.year, currentRange.end.month, currentRange.end.day)
              .difference(
                DateTime(currentRange.start.year, currentRange.start.month, currentRange.start.day),
              )
              .inDays;

      final candidateEnd = DateTime(
        prevStart.year,
        prevStart.month,
        prevStart.day + math.max(0, elapsedDayCount),
        23,
        59,
        59,
        999,
      );
      if (candidateEnd.isBefore(prevFullEnd)) {
        effectiveEnd = candidateEnd;
      }
    }

    final fmt = DateFormat('d MMM yy', 'th');
    return PeriodRange(
      start: prevStart,
      end: effectiveEnd,
      label: '${fmt.format(prevStart)} – ${fmt.format(effectiveEnd)}',
    );
  }

  /// For MTD fair comparisons, also clip the current range end to today's end when ongoing.
  static PeriodRange? clipCurrentRangeForMtd({
    required PeriodRange? currentRange,
    required FairComparisonMode fairMode,
    required ComparisonMode comparisonMode,
    DateTime? nowOverride,
  }) {
    if (currentRange == null ||
        fairMode != FairComparisonMode.mtd ||
        comparisonMode == ComparisonMode.none) {
      return currentRange;
    }
    final now = nowOverride ?? DateTime.now();
    if (!now.isBefore(currentRange.start) && !now.isAfter(currentRange.end)) {
      final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
      return PeriodRange(
        start: currentRange.start,
        end: todayEnd,
        label: currentRange.label,
      );
    }
    return currentRange;
  }

  Future<AnalyticsSnapshot> buildSnapshot({
    required DateScope scope,
    required TransactionType type,
    required DateTime anchorDate,
    required ComparisonMode comparisonMode,
    required FairComparisonMode fairComparisonMode,
    int weekStartDay = DateTime.monday,
    int monthStartDay = 1,
    DateTime? customStart,
    DateTime? customEnd,
    DateTime? nowOverride,
  }) async {
    final db = await _dbHelper.database;
    final rawRange = resolveRange(
      scope: scope,
      anchorDate: anchorDate,
      weekStartDay: weekStartDay,
      monthStartDay: monthStartDay,
      customStart: customStart,
      customEnd: customEnd,
    );

    final effectiveComparisonMode =
        scope == DateScope.all ? ComparisonMode.none : comparisonMode;

    final effectiveCurrent = clipCurrentRangeForMtd(
      currentRange: rawRange,
      fairMode: fairComparisonMode,
      comparisonMode: effectiveComparisonMode,
      nowOverride: nowOverride,
    );

    final comparisonRange = resolveComparisonRange(
      scope: scope,
      currentRange: rawRange,
      comparisonMode: effectiveComparisonMode,
      fairMode: fairComparisonMode,
      nowOverride: nowOverride,
    );

    final currentCashflow = await _dbHelper.queryCashflowSummary(
      TransactionFilter(
        dateScope: scope,
        startAt: effectiveCurrent?.startMs,
        endAt: effectiveCurrent?.endMs,
      ),
    );

    CashflowSummary? prevCashflow;
    if (comparisonRange != null) {
      prevCashflow = await _dbHelper.queryCashflowSummary(
        TransactionFilter(
          dateScope: scope,
          startAt: comparisonRange.startMs,
          endAt: comparisonRange.endMs,
        ),
      );
    }

    // Distinct Grand Total strictly from DISTINCT transactions.id (never inflated by multi-tag joins).
    final currentTotalRow = await _queryDistinctTypeTotal(
      db: db,
      type: type,
      range: effectiveCurrent,
    );
    final prevTotalRow = comparisonRange != null
        ? await _queryDistinctTypeTotal(
            db: db,
            type: type,
            range: comparisonRange,
          )
        : (amountSatang: 0, txCount: 0);

    final isIncome = type == TransactionType.income;
    final grandTotalDelta = comparisonRange != null
        ? DeltaMetric(
            currentSatang: currentTotalRow.amountSatang,
            previousSatang: prevTotalRow.amountSatang,
            isIncomeMetric: isIncome,
          )
        : null;

    final incomeDelta = prevCashflow != null
        ? DeltaMetric(
            currentSatang: currentCashflow.incomeSatang,
            previousSatang: prevCashflow.incomeSatang,
            isIncomeMetric: true,
          )
        : null;

    final expenseDelta = prevCashflow != null
        ? DeltaMetric(
            currentSatang: currentCashflow.expenseSatang,
            previousSatang: prevCashflow.expenseSatang,
            isIncomeMetric: false,
          )
        : null;

    // Category aggregation (cancelled excluded)
    final curCatMap = await _queryCategoryAggregates(
      db: db,
      type: type,
      range: effectiveCurrent,
    );
    final prevCatMap = comparisonRange != null
        ? await _queryCategoryAggregates(
            db: db,
            type: type,
            range: comparisonRange,
          )
        : <int, _CatAggRow>{};

    final categoryItems = curCatMap.values.map((row) {
      final prevAmount = prevCatMap[row.categoryId]?.amountSatang ?? 0;
      return CategoryBreakdownItem(
        categoryId: row.categoryId,
        name: row.name,
        color: row.color,
        icon: row.icon,
        amountSatang: row.amountSatang,
        previousSatang: prevAmount,
        transactionCount: row.txCount,
        sharePercentUi: MoneyUtils.percentageForUi(
          row.amountSatang,
          currentTotalRow.amountSatang,
        ),
        delta: comparisonRange != null
            ? DeltaMetric(
                currentSatang: row.amountSatang,
                previousSatang: prevAmount,
                isIncomeMetric: isIncome,
              )
            : null,
      );
    }).toList()
      ..sort((a, b) => b.amountSatang.compareTo(a.amountSatang));

    // Tag aggregation: each tag receives the full amount of every transaction carrying that tag.
    // Grand Total above remains strictly DISTINCT transaction.id so 500 THB with 2 tags shows
    // 500 under each tag but 500 (not 1,000) in Grand Total.
    final curTagMap = await _queryTagAggregates(
      db: db,
      type: type,
      range: effectiveCurrent,
    );
    final prevTagMap = comparisonRange != null
        ? await _queryTagAggregates(
            db: db,
            type: type,
            range: comparisonRange,
          )
        : <int, _TagAggRow>{};

    final tagItems = curTagMap.values.map((row) {
      final prevAmount = prevTagMap[row.tagId]?.amountSatang ?? 0;
      return TagBreakdownItem(
        tagId: row.tagId,
        name: row.name,
        color: row.color,
        amountSatang: row.amountSatang,
        previousSatang: prevAmount,
        transactionCount: row.txCount,
        sharePercentUi: MoneyUtils.percentageForUi(
          row.amountSatang,
          currentTotalRow.amountSatang,
        ),
        delta: comparisonRange != null
            ? DeltaMetric(
                currentSatang: row.amountSatang,
                previousSatang: prevAmount,
                isIncomeMetric: isIncome,
              )
            : null,
      );
    }).toList()
      ..sort((a, b) => b.amountSatang.compareTo(a.amountSatang));

    return AnalyticsSnapshot(
      scope: scope,
      type: type,
      currentRange: effectiveCurrent,
      comparisonRange: comparisonRange,
      comparisonMode: effectiveComparisonMode,
      fairComparisonMode: fairComparisonMode,
      currentGrandTotalSatang: currentTotalRow.amountSatang,
      currentDistinctTransactionCount: currentTotalRow.txCount,
      previousGrandTotalSatang: prevTotalRow.amountSatang,
      grandTotalDelta: grandTotalDelta,
      incomeSummary: CashflowSummary(
        incomeSatang: currentCashflow.incomeSatang,
        expenseSatang: 0,
        transactionCount: currentCashflow.transactionCount,
      ),
      expenseSummary: CashflowSummary(
        incomeSatang: 0,
        expenseSatang: currentCashflow.expenseSatang,
        transactionCount: currentCashflow.transactionCount,
      ),
      incomeDelta: incomeDelta,
      expenseDelta: expenseDelta,
      categories: categoryItems,
      tags: tagItems,
    );
  }

  Future<({int amountSatang, int txCount})> _queryDistinctTypeTotal({
    required Database db,
    required TransactionType type,
    required PeriodRange? range,
  }) async {
    final where = StringBuffer("t.status != 'cancelled' AND t.deleted_at IS NULL AND t.type = ?");
    final args = <Object?>[type.dbValue];
    if (range != null) {
      where.write(' AND t.transaction_at >= ? AND t.transaction_at <= ?');
      args.add(range.startMs);
      args.add(range.endMs);
    }

    final rows = await db.rawQuery('''
      SELECT COALESCE(SUM(t.amount_satang), 0) AS total_satang,
             COUNT(DISTINCT t.id) AS tx_count
      FROM transactions t
      WHERE ${where.toString()}
    ''', args);

    final row = rows.first;
    return (
      amountSatang: (row['total_satang'] as int?) ?? 0,
      txCount: (row['tx_count'] as int?) ?? 0,
    );
  }

  Future<Map<int, _CatAggRow>> _queryCategoryAggregates({
    required Database db,
    required TransactionType type,
    required PeriodRange? range,
  }) async {
    final where = StringBuffer("t.status != 'cancelled' AND t.deleted_at IS NULL AND t.type = ?");
    final args = <Object?>[type.dbValue];
    if (range != null) {
      where.write(' AND t.transaction_at >= ? AND t.transaction_at <= ?');
      args.add(range.startMs);
      args.add(range.endMs);
    }

    final rows = await db.rawQuery('''
      SELECT c.id AS category_id,
             c.name,
             c.color,
             c.icon,
             COALESCE(SUM(t.amount_satang), 0) AS total_satang,
             COUNT(DISTINCT t.id) AS tx_count
      FROM transactions t
      INNER JOIN categories c ON c.id = t.category_id
      WHERE ${where.toString()}
      GROUP BY c.id, c.name, c.color, c.icon
    ''', args);

    return {
      for (final r in rows)
        r['category_id'] as int: _CatAggRow(
          categoryId: r['category_id'] as int,
          name: r['name'] as String,
          color: r['color'] as int,
          icon: r['icon'] as String,
          amountSatang: (r['total_satang'] as int?) ?? 0,
          txCount: (r['tx_count'] as int?) ?? 0,
        ),
    };
  }

  Future<Map<int, _TagAggRow>> _queryTagAggregates({
    required Database db,
    required TransactionType type,
    required PeriodRange? range,
  }) async {
    final where = StringBuffer("t.status != 'cancelled' AND t.deleted_at IS NULL AND t.type = ?");
    final args = <Object?>[type.dbValue];
    if (range != null) {
      where.write(' AND t.transaction_at >= ? AND t.transaction_at <= ?');
      args.add(range.startMs);
      args.add(range.endMs);
    }

    final rows = await db.rawQuery('''
      SELECT tg.id AS tag_id,
             tg.name,
             tg.color,
             COALESCE(SUM(t.amount_satang), 0) AS total_satang,
             COUNT(DISTINCT t.id) AS tx_count
      FROM transactions t
      INNER JOIN transaction_tags tt ON tt.transaction_id = t.id
      INNER JOIN tags tg ON tg.id = tt.tag_id
      WHERE ${where.toString()}
      GROUP BY tg.id, tg.name, tg.color
    ''', args);

    return {
      for (final r in rows)
        r['tag_id'] as int: _TagAggRow(
          tagId: r['tag_id'] as int,
          name: r['name'] as String,
          color: r['color'] as int,
          amountSatang: (r['total_satang'] as int?) ?? 0,
          txCount: (r['tx_count'] as int?) ?? 0,
        ),
    };
  }
}

class _CatAggRow {
  const _CatAggRow({
    required this.categoryId,
    required this.name,
    required this.color,
    required this.icon,
    required this.amountSatang,
    required this.txCount,
  });

  final int categoryId;
  final String name;
  final int color;
  final String icon;
  final int amountSatang;
  final int txCount;
}

class _TagAggRow {
  const _TagAggRow({
    required this.tagId,
    required this.name,
    required this.color,
    required this.amountSatang,
    required this.txCount,
  });

  final int tagId;
  final String name;
  final int color;
  final int amountSatang;
  final int txCount;
}

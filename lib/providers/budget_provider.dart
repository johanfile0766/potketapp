import 'package:flutter/foundation.dart';

import '../database/db_helper.dart';
import '../models/budget.dart';
import '../models/enums.dart';
import '../services/analytics_service.dart';

class BudgetProvider extends ChangeNotifier {
  BudgetProvider(this._dbHelper);

  final DbHelper _dbHelper;

  bool _loading = false;
  List<BudgetProgress> _progressList = const [];
  int _monthStartDay = 1;

  bool get loading => _loading;
  List<BudgetProgress> get progressList => _progressList;

  void syncSettings({required int monthStartDay}) {
    if (_monthStartDay != monthStartDay) {
      _monthStartDay = monthStartDay;
      refresh();
    }
  }

  Future<void> refresh({DateTime? anchorDate}) async {
    _loading = true;
    notifyListeners();
    try {
      final now = anchorDate ?? DateTime.now();
      final budgets = await _dbHelper.getBudgets(activeOnly: false);
      final categories = await _dbHelper.getCategories();
      final tags = await _dbHelper.getTags();
      final catMap = {for (final c in categories) c.id!: c};
      final tagMap = {for (final t in tags) t.id!: t};

      final monthRange = AnalyticsService.resolveRange(
        scope: DateScope.month,
        anchorDate: now,
        monthStartDay: _monthStartDay,
      )!;

      final items = <BudgetProgress>[];
      for (final b in budgets) {
        final start = b.cycleType == BudgetCycleType.custom && b.startDate != null
            ? DateTime.fromMillisecondsSinceEpoch(b.startDate!)
            : monthRange.start;
        final end = b.cycleType == BudgetCycleType.custom && b.endDate != null
            ? DateTime.fromMillisecondsSinceEpoch(b.endDate!)
            : monthRange.end;

        final usage = await _dbHelper.queryBudgetUsage(
          budget: b,
          startMs: start.millisecondsSinceEpoch,
          endMs: end.millisecondsSinceEpoch,
        );

        String label;
        int color;
        switch (b.scopeType) {
          case BudgetScopeType.overall:
            label = 'งบรวมทั้งหมด';
            color = 0xFF2563EB;
            break;
          case BudgetScopeType.category:
            final c = catMap[b.scopeId];
            label = c?.name ?? 'หมวดหมู่';
            color = c?.color ?? 0xFF0EA5E9;
            break;
          case BudgetScopeType.tag:
            final t = tagMap[b.scopeId];
            label = '#${t?.name ?? 'แท็ก'}';
            color = t?.color ?? 0xFF9333EA;
            break;
        }

        final todayStart = DateTime(now.year, now.month, now.day);
        final endDay = DateTime(end.year, end.month, end.day);
        final remainingDays = endDay.difference(todayStart).inDays + 1;

        items.add(
          BudgetProgress(
            budget: b,
            label: label,
            color: color,
            postedSatang: usage.postedSatang,
            scheduledSatang: usage.scheduledSatang,
            periodStart: start,
            periodEnd: end,
            daysRemaining: remainingDays < 1 ? 1 : remainingDays,
          ),
        );
      }
      _progressList = items;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> saveBudget(BudgetModel budget) async {
    if (budget.id == null) {
      await _dbHelper.insertBudget(budget);
    } else {
      await _dbHelper.updateBudget(budget);
    }
    await refresh();
  }

  Future<void> deleteBudget(int id) async {
    await _dbHelper.softDeleteBudget(id);
    await refresh();
  }

  Future<void> restoreBudget(int id) async {
    await _dbHelper.restoreBudget(id);
    await refresh();
  }
}

import 'package:flutter/foundation.dart';

import '../models/analytics_models.dart';
import '../models/enums.dart';
import '../services/analytics_service.dart';

class AnalyticsProvider extends ChangeNotifier {
  AnalyticsProvider(this._analyticsService);

  final AnalyticsService _analyticsService;

  DateScope _scope = DateScope.month;
  TransactionType _type = TransactionType.expense;
  DateTime _anchorDate = DateTime.now();
  ComparisonMode _comparisonMode = ComparisonMode.previousPeriod;
  FairComparisonMode _fairComparisonMode = FairComparisonMode.fullPeriod;
  AnalyticsChartMode _chartMode = AnalyticsChartMode.donut;
  int _weekStartDay = DateTime.monday;
  int _monthStartDay = 1;

  bool _loading = false;
  AnalyticsSnapshot? _snapshot;

  DateScope get scope => _scope;
  TransactionType get type => _type;
  DateTime get anchorDate => _anchorDate;
  ComparisonMode get comparisonMode => _comparisonMode;
  FairComparisonMode get fairComparisonMode => _fairComparisonMode;
  AnalyticsChartMode get chartMode => _chartMode;
  bool get loading => _loading;
  AnalyticsSnapshot? get snapshot => _snapshot;

  void syncSettings({
    required int weekStartDay,
    required int monthStartDay,
  }) {
    final changed =
        _weekStartDay != weekStartDay || _monthStartDay != monthStartDay;
    _weekStartDay = weekStartDay;
    _monthStartDay = monthStartDay;
    if (changed) refresh();
  }

  Future<void> refresh() async {
    _loading = true;
    notifyListeners();
    try {
      _snapshot = await _analyticsService.buildSnapshot(
        scope: _scope,
        type: _type,
        anchorDate: _anchorDate,
        comparisonMode: _comparisonMode,
        fairComparisonMode: _fairComparisonMode,
        weekStartDay: _weekStartDay,
        monthStartDay: _monthStartDay,
      );
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> setScope(DateScope scope) async {
    _scope = scope;
    await refresh();
  }

  Future<void> setType(TransactionType type) async {
    _type = type;
    await refresh();
  }

  Future<void> setComparisonMode(ComparisonMode mode) async {
    _comparisonMode = mode;
    await refresh();
  }

  Future<void> setFairComparisonMode(FairComparisonMode mode) async {
    _fairComparisonMode = mode;
    await refresh();
  }

  void setChartMode(AnalyticsChartMode mode) {
    _chartMode = mode;
    notifyListeners();
  }

  Future<void> shiftPeriod(int delta) async {
    _anchorDate = AnalyticsService.shiftAnchor(
      scope: _scope,
      anchorDate: _anchorDate,
      delta: delta,
    );
    await refresh();
  }
}

import 'package:flutter/foundation.dart';

import '../database/db_helper.dart';
import '../models/analytics_models.dart';
import '../models/auto_rule.dart';
import '../models/budget.dart';
import '../models/category.dart';
import '../models/enums.dart';
import '../models/filter_preset.dart';
import '../models/recurring_rule.dart';
import '../models/tag.dart';
import '../models/transaction_record.dart';
import '../models/wallet.dart';
import '../services/analytics_service.dart';
import '../services/installment_payoff_service.dart';
import '../services/notification_service.dart';
import '../services/recurrence_service.dart';

class FinanceProvider extends ChangeNotifier {
  FinanceProvider({
    required this.dbHelper,
    required this.recurrenceService,
    required this.installmentService,
    required this.notificationService,
  });

  final DbHelper dbHelper;
  final RecurrenceService recurrenceService;
  final InstallmentPayoffService installmentService;
  final NotificationService notificationService;

  bool _loading = false;
  String? _error;

  List<Wallet> _wallets = const [];
  List<Wallet> _allWallets = const [];
  Map<int, int> _walletBalancesSatang = const {};
  List<CategoryModel> _categories = const [];
  List<TagModel> _tags = const [];
  List<FilterPreset> _filterPresets = const [];
  List<TransactionRecord> _transactions = const [];
  List<InstallmentPlanSummary> _installmentPlans = const [];
  List<RecurringRuleSummary> _recurringRuleSummaries = const [];
  List<AutoRule> _autoRules = const [];
  List<ImportBatch> _importBatches = const [];
  List<TransactionRecord> _trashedTransactions = const [];
  List<BudgetModel> _trashedBudgets = const [];
  int _futureCount = 0;
  FeedTabMode _feedTabMode = FeedTabMode.upToToday;
  CashflowSummary _summary = const CashflowSummary(
    incomeSatang: 0,
    expenseSatang: 0,
    transactionCount: 0,
  );

  TransactionFilter _filter = const TransactionFilter(dateScope: DateScope.month);
  DateTime _anchorDate = DateTime.now();
  DateTime? _customStart;
  DateTime? _customEnd;
  int? _activePresetId;
  int _weekStartDay = DateTime.monday;
  int _monthStartDay = 1;
  String _currencySymbol = '฿';

  bool get loading => _loading;
  String? get error => _error;
  List<Wallet> get wallets => _wallets;
  List<Wallet> get allWallets => _allWallets;
  Map<int, int> get walletBalancesSatang => _walletBalancesSatang;
  List<CategoryModel> get categories => _categories;
  List<TagModel> get tags => _tags;
  List<FilterPreset> get filterPresets => _filterPresets;
  List<TransactionRecord> get transactions => _transactions;
  List<InstallmentPlanSummary> get installmentPlans => _installmentPlans;
  List<RecurringRuleSummary> get recurringRuleSummaries =>
      _recurringRuleSummaries;
  List<AutoRule> get autoRules => _autoRules;
  List<ImportBatch> get importBatches => _importBatches;
  List<TransactionRecord> get trashedTransactions => _trashedTransactions;
  List<BudgetModel> get trashedBudgets => _trashedBudgets;
  int get trashTotalCount =>
      _trashedTransactions.length + _trashedBudgets.length;
  int get futureCount => _futureCount;
  FeedTabMode get feedTabMode => _feedTabMode;
  CashflowSummary get summary => _summary;
  TransactionFilter get filter => _filter;
  DateTime get anchorDate => _anchorDate;
  DateTime? get customStart => _customStart;
  DateTime? get customEnd => _customEnd;
  int? get activePresetId => _activePresetId;

  List<CategoryModel> categoriesByType(TransactionType type) =>
      _categories.where((c) => c.type == type).toList();

  PeriodRange? get activeRange => AnalyticsService.resolveRange(
        scope: _filter.dateScope,
        anchorDate: _anchorDate,
        weekStartDay: _weekStartDay,
        monthStartDay: _monthStartDay,
        customStart: _customStart,
        customEnd: _customEnd,
      );

  void syncSettings({
    required int weekStartDay,
    required int monthStartDay,
    required String currencySymbol,
  }) {
    final changed = _weekStartDay != weekStartDay ||
        _monthStartDay != monthStartDay ||
        _currencySymbol != currencySymbol;
    _weekStartDay = weekStartDay;
    _monthStartDay = monthStartDay;
    _currencySymbol = currencySymbol;
    if (changed) {
      reloadFeed();
    }
  }

  /// Initial startup workflow: idempotent recurring sync + auto-post + load all data.
  Future<void> initialize() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      await dbHelper.purgeExpiredTrash(retentionDays: 10);
      await recurrenceService.syncRecurringRules();
      await loadAll();
    } catch (e) {
      _error = 'ไม่สามารถโหลดข้อมูลได้: $e';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> loadAll() async {
    final results = await Future.wait([
      dbHelper.getWallets(includeArchived: false),
      dbHelper.getWallets(includeArchived: true),
      dbHelper.getWalletBalancesSatang(),
      dbHelper.getCategories(),
      dbHelper.getTags(),
      dbHelper.getFilterPresets(),
      installmentService.getAllPlanSummaries(),
      dbHelper.getRecurringRuleSummaries(includeInstallments: false),
      dbHelper.getAutoRules(),
      dbHelper.getImportBatches(),
      dbHelper.getTrashedTransactions(),
      dbHelper.getTrashedBudgets(),
    ]);
    _wallets = results[0] as List<Wallet>;
    _allWallets = results[1] as List<Wallet>;
    _walletBalancesSatang = results[2] as Map<int, int>;
    _categories = results[3] as List<CategoryModel>;
    _tags = results[4] as List<TagModel>;
    _filterPresets = results[5] as List<FilterPreset>;
    _installmentPlans = results[6] as List<InstallmentPlanSummary>;
    _recurringRuleSummaries = results[7] as List<RecurringRuleSummary>;
    _autoRules = results[8] as List<AutoRule>;
    _importBatches = results[9] as List<ImportBatch>;
    _trashedTransactions = results[10] as List<TransactionRecord>;
    _trashedBudgets = results[11] as List<BudgetModel>;
    await reloadFeed(notify: false);
    notifyListeners();
  }

  static int _endOfTodayMs() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, 23, 59, 59, 999)
        .millisecondsSinceEpoch;
  }

  Future<void> reloadFeed({bool notify = true}) async {
    final range = activeRange;
    final cutoffMs = _endOfTodayMs();
    final scoped = _filter.copyWith(
      startAt: _feedTabMode == FeedTabMode.future ? null : range?.startMs,
      clearStartAt: _feedTabMode == FeedTabMode.future || range == null,
      endAt: _feedTabMode == FeedTabMode.future ? null : range?.endMs,
      clearEndAt: _feedTabMode == FeedTabMode.future || range == null,
      includeCancelled: false,
      feedTabMode: _feedTabMode,
      todayCutoffMs: cutoffMs,
    );
    _transactions = await dbHelper.queryTransactions(
      scoped,
      ascending: _feedTabMode == FeedTabMode.future,
    );
    _summary = await dbHelper.queryCashflowSummary(scoped);

    final futureSummary = await dbHelper.queryCashflowSummary(
      TransactionFilter(
        dateScope: DateScope.all,
        includeCancelled: false,
        feedTabMode: FeedTabMode.future,
        todayCutoffMs: cutoffMs,
      ),
    );
    _futureCount = futureSummary.transactionCount;
    if (notify) notifyListeners();
  }

  Future<void> setFeedTabMode(FeedTabMode mode) async {
    if (_feedTabMode == mode) return;
    _feedTabMode = mode;
    await reloadFeed();
  }

  Future<void> setDateScope(
    DateScope scope, {
    DateTime? customStart,
    DateTime? customEnd,
  }) async {
    _activePresetId = null;
    if (scope == DateScope.custom) {
      _customStart = customStart ?? _customStart ?? DateTime(_anchorDate.year, _anchorDate.month, 1);
      _customEnd = customEnd ?? _customEnd ?? DateTime.now();
    }
    _filter = _filter.copyWith(dateScope: scope);
    await reloadFeed();
  }

  Future<void> shiftPeriod(int delta) async {
    _anchorDate = AnalyticsService.shiftAnchor(
      scope: _filter.dateScope,
      anchorDate: _anchorDate,
      delta: delta,
    );
    await reloadFeed();
  }

  Future<void> applyFilter(TransactionFilter newFilter, {int? presetId}) async {
    _filter = newFilter.copyWith(includeCancelled: false);
    _activePresetId = presetId;
    await reloadFeed();
  }

  Future<void> resetFilters() async {
    _activePresetId = null;
    _filter = TransactionFilter(dateScope: _filter.dateScope);
    await reloadFeed();
  }

  Future<void> setQueryText(String text) async {
    _activePresetId = null;
    _filter = _filter.copyWith(queryText: text);
    await reloadFeed();
  }

  Future<void> applyPreset(FilterPreset preset) async {
    _activePresetId = preset.id;
    _filter = preset.toTransactionFilter();
    await reloadFeed();
  }

  // ==================== Transactions CRUD ====================

  Future<void> addSingleTransaction({
    required TransactionType type,
    required int amountSatang,
    required String note,
    required int categoryId,
    required int walletId,
    required List<int> tagIds,
    required DateTime transactionAt,
    int? reminderOffsetMinutes,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final status = transactionAt.millisecondsSinceEpoch <= nowMs
        ? TransactionStatus.posted
        : TransactionStatus.scheduled;
    final reminderAt = reminderOffsetMinutes != null
        ? transactionAt.millisecondsSinceEpoch - (reminderOffsetMinutes * 60 * 1000)
        : null;

    final record = TransactionRecord(
      type: type,
      amountSatang: amountSatang,
      note: note.trim(),
      categoryId: categoryId,
      walletId: walletId,
      transactionAt: transactionAt.millisecondsSinceEpoch,
      status: status,
      reminderAt: reminderAt,
      createdAt: nowMs,
      updatedAt: nowMs,
    );

    final id = await dbHelper.insertTransactionWithTags(record, tagIds);
    if (reminderAt != null && status == TransactionStatus.scheduled) {
      final hydrated = await dbHelper.getTransactionById(id);
      if (hydrated != null) {
        await notificationService.scheduleForTransaction(
          hydrated,
          currencySymbol: _currencySymbol,
        );
      }
    }
    await loadAll();
  }

  Future<void> addRecurringTransaction({
    required TransactionType type,
    required int amountSatang,
    required String note,
    required int categoryId,
    required int walletId,
    required List<int> tagIds,
    required DateTime startAt,
    required RecurrenceIntervalType intervalType,
    required int intervalValue,
    DateTime? endAt,
    int? totalOccurrences,
    int? reminderOffsetMinutes,
  }) async {
    final ids = await recurrenceService.createRecurringTransaction(
      type: type,
      amountSatang: amountSatang,
      note: note,
      categoryId: categoryId,
      walletId: walletId,
      tagIds: tagIds,
      startAt: startAt,
      intervalType: intervalType,
      intervalValue: intervalValue,
      endAt: endAt,
      totalOccurrences: totalOccurrences,
      reminderOffsetMinutes: reminderOffsetMinutes,
    );

    if (reminderOffsetMinutes != null) {
      for (final id in ids.take(24)) {
        final tx = await dbHelper.getTransactionById(id);
        if (tx != null && tx.status == TransactionStatus.scheduled) {
          await notificationService.scheduleForTransaction(
            tx,
            currencySymbol: _currencySymbol,
          );
        }
      }
    }
    await loadAll();
  }

  Future<void> addInstallmentPlan({
    required TransactionType type,
    required int totalSatang,
    required String note,
    required int categoryId,
    required int walletId,
    required List<int> tagIds,
    required DateTime startAt,
    required RecurrenceIntervalType intervalType,
    required int intervalValue,
    int? count,
    DateTime? endAt,
    int? reminderOffsetMinutes,
  }) async {
    final created = await recurrenceService.createInstallmentPlan(
      type: type,
      totalSatang: totalSatang,
      note: note,
      categoryId: categoryId,
      walletId: walletId,
      tagIds: tagIds,
      startAt: startAt,
      intervalType: intervalType,
      intervalValue: intervalValue,
      count: count,
      endAt: endAt,
      reminderOffsetMinutes: reminderOffsetMinutes,
    );

    if (reminderOffsetMinutes != null) {
      for (final id in created.transactionIds) {
        final tx = await dbHelper.getTransactionById(id);
        if (tx != null && tx.status == TransactionStatus.scheduled) {
          await notificationService.scheduleForTransaction(
            tx,
            currencySymbol: _currencySymbol,
          );
        }
      }
    }
    await loadAll();
  }

  Future<void> updateTransaction(
    TransactionRecord existing, {
    required TransactionType type,
    required int amountSatang,
    required String note,
    required int categoryId,
    required int walletId,
    required List<int> tagIds,
    required DateTime transactionAt,
    required TransactionStatus status,
    int? reminderOffsetMinutes,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final reminderAt = reminderOffsetMinutes != null
        ? transactionAt.millisecondsSinceEpoch - (reminderOffsetMinutes * 60 * 1000)
        : null;

    final updated = existing.copyWith(
      type: type,
      amountSatang: amountSatang,
      note: note.trim(),
      categoryId: categoryId,
      walletId: walletId,
      transactionAt: transactionAt.millisecondsSinceEpoch,
      status: status,
      reminderAt: reminderAt,
      updatedAt: nowMs,
    );

    await dbHelper.updateTransactionWithTags(updated, tagIds);
    if (existing.id != null) {
      await notificationService.cancelTransactionNotification(existing.id!);
      if (reminderAt != null && status == TransactionStatus.scheduled) {
        final hydrated = await dbHelper.getTransactionById(existing.id!);
        if (hydrated != null) {
          await notificationService.scheduleForTransaction(
            hydrated,
            currencySymbol: _currencySymbol,
          );
        }
      }
    }
    await loadAll();
  }

  Future<void> markTransactionStatus(int id, TransactionStatus status) async {
    await dbHelper.updateTransactionStatus(id, status);
    if (status != TransactionStatus.scheduled) {
      await notificationService.cancelTransactionNotification(id);
    }
    await loadAll();
  }

  /// Soft-deletes a transaction into the 10-day recoverable Trash.
  Future<void> deleteTransaction(int id) async {
    await dbHelper.softDeleteTransaction(id);
    await notificationService.cancelTransactionNotification(id);
    await loadAll();
  }

  /// Soft-deletes multiple transactions atomically into the 10-day Trash.
  Future<int> bulkDeleteTransactions(List<int> ids) async {
    if (ids.isEmpty) return 0;
    final deleted = await dbHelper.softDeleteTransactionsByIds(ids);
    await notificationService.cancelMany(ids);
    await loadAll();
    return deleted;
  }

  Future<void> refreshTrash() async {
    _trashedTransactions = await dbHelper.getTrashedTransactions();
    _trashedBudgets = await dbHelper.getTrashedBudgets();
    notifyListeners();
  }

  Future<void> restoreTransaction(int id) async {
    await dbHelper.restoreTransaction(id);
    final restored = await dbHelper.getTransactionById(id);
    if (restored != null &&
        restored.status == TransactionStatus.scheduled &&
        restored.reminderAt != null) {
      await notificationService.scheduleForTransaction(
        restored,
        currencySymbol: _currencySymbol,
      );
    }
    await loadAll();
  }

  Future<void> restoreTransactions(List<int> ids) async {
    await dbHelper.restoreTransactionsByIds(ids);
    for (final id in ids.take(24)) {
      final restored = await dbHelper.getTransactionById(id);
      if (restored != null &&
          restored.status == TransactionStatus.scheduled &&
          restored.reminderAt != null) {
        await notificationService.scheduleForTransaction(
          restored,
          currencySymbol: _currencySymbol,
        );
      }
    }
    await loadAll();
  }

  Future<void> permanentlyDeleteTransaction(int id) async {
    await dbHelper.deleteTransaction(id);
    await notificationService.cancelTransactionNotification(id);
    await loadAll();
  }

  Future<void> restoreBudget(int id) async {
    await dbHelper.restoreBudget(id);
    await loadAll();
  }

  Future<void> permanentlyDeleteBudget(int id) async {
    await dbHelper.deleteBudget(id);
    await loadAll();
  }

  Future<void> emptyAllTrash() async {
    await dbHelper.emptyAllTrash();
    await loadAll();
  }

  // ==================== Auto-Rules & Import Batch Rollback ====================

  Future<void> saveAutoRule(AutoRule rule) async {
    if (rule.id == null) {
      await dbHelper.insertAutoRule(rule);
    } else {
      await dbHelper.updateAutoRule(rule);
    }
    await loadAll();
  }

  Future<void> deleteAutoRule(int id) async {
    await dbHelper.deleteAutoRule(id);
    await loadAll();
  }

  Future<int> rollbackImportBatch(String batchId) async {
    final deletedIds = await dbHelper.rollbackImportBatch(batchId);
    await notificationService.cancelMany(deletedIds);
    await loadAll();
    return deletedIds.length;
  }

  Future<void> convertSingleToRecurring({
    required int existingTransactionId,
    required TransactionType type,
    required int amountSatang,
    required String note,
    required int categoryId,
    required int walletId,
    required List<int> tagIds,
    required DateTime startAt,
    required RecurrenceIntervalType intervalType,
    required int intervalValue,
    DateTime? endAt,
    int? totalOccurrences,
    int? reminderOffsetMinutes,
  }) async {
    final ids = await recurrenceService.convertSingleToRecurring(
      existingTransactionId: existingTransactionId,
      type: type,
      amountSatang: amountSatang,
      note: note,
      categoryId: categoryId,
      walletId: walletId,
      tagIds: tagIds,
      startAt: startAt,
      intervalType: intervalType,
      intervalValue: intervalValue,
      endAt: endAt,
      totalOccurrences: totalOccurrences,
      reminderOffsetMinutes: reminderOffsetMinutes,
    );
    await notificationService.cancelTransactionNotification(existingTransactionId);
    if (reminderOffsetMinutes != null) {
      for (final id in ids.take(24)) {
        final tx = await dbHelper.getTransactionById(id);
        if (tx != null && tx.status == TransactionStatus.scheduled) {
          await notificationService.scheduleForTransaction(
            tx,
            currencySymbol: _currencySymbol,
          );
        }
      }
    }
    await loadAll();
  }

  Future<void> convertSingleToInstallmentPlan({
    required int existingTransactionId,
    required TransactionType type,
    required int totalSatang,
    required String note,
    required int categoryId,
    required int walletId,
    required List<int> tagIds,
    required DateTime startAt,
    required RecurrenceIntervalType intervalType,
    required int intervalValue,
    int? count,
    DateTime? endAt,
    int? reminderOffsetMinutes,
  }) async {
    final created = await recurrenceService.convertSingleToInstallmentPlan(
      existingTransactionId: existingTransactionId,
      type: type,
      totalSatang: totalSatang,
      note: note,
      categoryId: categoryId,
      walletId: walletId,
      tagIds: tagIds,
      startAt: startAt,
      intervalType: intervalType,
      intervalValue: intervalValue,
      count: count,
      endAt: endAt,
      reminderOffsetMinutes: reminderOffsetMinutes,
    );
    await notificationService.cancelTransactionNotification(existingTransactionId);
    if (reminderOffsetMinutes != null) {
      for (final id in created.transactionIds.take(24)) {
        final tx = await dbHelper.getTransactionById(id);
        if (tx != null && tx.status == TransactionStatus.scheduled) {
          await notificationService.scheduleForTransaction(
            tx,
            currencySymbol: _currencySymbol,
          );
        }
      }
    }
    await loadAll();
  }

  Future<void> updateRecurringRuleAndFuture({
    required RecurringRule updatedRule,
    required List<int> tagIds,
    required bool applyToScheduledRows,
  }) async {
    final result = await dbHelper.updateRecurringRuleAndFuture(
      updatedRule: updatedRule,
      tagIds: tagIds,
      applyToScheduledRows: applyToScheduledRows,
    );
    await notificationService.cancelMany([
      ...result.updatedIds,
      ...result.cancelledIds,
    ]);
    if (applyToScheduledRows && result.intervalChanged && updatedRule.isActive) {
      await recurrenceService.syncRecurringRules();
    } else if (applyToScheduledRows && updatedRule.reminderOffsetMinutes != null) {
      for (final id in result.updatedIds.take(24)) {
        final tx = await dbHelper.getTransactionById(id);
        if (tx != null && tx.status == TransactionStatus.scheduled) {
          await notificationService.scheduleForTransaction(
            tx,
            currencySymbol: _currencySymbol,
          );
        }
      }
    }
    await loadAll();
  }

  Future<void> toggleRecurringRuleActive(int ruleId, bool isActive) async {
    await dbHelper.setRecurringRuleActive(ruleId, isActive);
    await loadAll();
  }

  Future<int> deleteRecurringFuture(int ruleId, {bool deactivateRule = true}) async {
    final deletedIds = await dbHelper.deleteFutureTransactionsForRule(
      ruleId,
      deactivateRule: deactivateRule,
    );
    await notificationService.cancelMany(deletedIds);
    await loadAll();
    return deletedIds.length;
  }

  Future<int> deleteRecurringRuleAll(int ruleId, {required bool includePosted}) async {
    final deletedIds = await dbHelper.deleteRecurringRuleWithTransactions(
      ruleId,
      includePosted: includePosted,
    );
    await notificationService.cancelMany(deletedIds);
    await loadAll();
    return deletedIds.length;
  }

  Future<EarlyPayoffResult> executeEarlyPayoff({
    required String installmentGroupId,
    required int discountSatang,
    required DateTime payoffDate,
    required int walletId,
    String? customNote,
  }) async {
    final result = await installmentService.executeEarlyPayoff(
      installmentGroupId: installmentGroupId,
      discountSatang: discountSatang,
      payoffDate: payoffDate,
      walletId: walletId,
      customNote: customNote,
      currencySymbol: _currencySymbol,
    );
    await notificationService.cancelMany(result.cancelledTransactionIds);
    await loadAll();
    return result;
  }

  // ==================== Wallets / Categories / Tags / Presets ====================

  Future<void> saveWallet(Wallet wallet) async {
    if (wallet.id == null) {
      await dbHelper.insertWallet(wallet);
    } else {
      await dbHelper.updateWallet(wallet);
    }
    await loadAll();
  }

  Future<void> saveCategory(CategoryModel category) async {
    if (category.id == null) {
      await dbHelper.insertCategory(category);
    } else {
      await dbHelper.updateCategory(category);
    }
    await loadAll();
  }

  Future<bool> deleteCategoryIfUnused(int categoryId) async {
    final ok = await dbHelper.deleteCategoryIfUnused(categoryId);
    if (ok) await loadAll();
    return ok;
  }

  Future<void> reorderCategories(List<CategoryModel> ordered) async {
    await dbHelper.reorderCategories(ordered);
    await loadAll();
  }

  Future<TagModel> createOrGetTag(String name, {int color = 0xFF6366F1}) async {
    final id = await dbHelper.insertTag(TagModel(name: name, color: color));
    await loadAll();
    return _tags.firstWhere((t) => t.id == id);
  }

  Future<void> updateTag(TagModel tag) async {
    await dbHelper.updateTag(tag);
    await loadAll();
  }

  Future<void> deleteTag(int tagId) async {
    await dbHelper.deleteTag(tagId);
    await loadAll();
  }

  Future<void> mergeTags({
    required int sourceTagId,
    required int targetTagId,
  }) async {
    await dbHelper.mergeTags(
      sourceTagId: sourceTagId,
      targetTagId: targetTagId,
    );
    await loadAll();
  }

  Future<void> saveFilterPreset(FilterPreset preset) async {
    if (preset.id == null) {
      await dbHelper.insertFilterPreset(preset);
    } else {
      await dbHelper.updateFilterPreset(preset);
    }
    await loadAll();
  }

  Future<void> deleteFilterPreset(int id) async {
    if (_activePresetId == id) _activePresetId = null;
    await dbHelper.deleteFilterPreset(id);
    await loadAll();
  }

  Future<void> reorderFilterPresets(List<FilterPreset> ordered) async {
    await dbHelper.reorderFilterPresets(ordered);
    await loadAll();
  }
}

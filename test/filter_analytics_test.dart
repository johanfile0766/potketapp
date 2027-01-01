import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:satang_ledger/database/db_helper.dart';
import 'package:satang_ledger/models/analytics_models.dart';
import 'package:satang_ledger/models/enums.dart';
import 'package:satang_ledger/models/filter_preset.dart';
import 'package:satang_ledger/models/transaction_record.dart';
import 'package:satang_ledger/services/analytics_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await initializeDateFormatting('th', null);
  });

  Future<DbHelper> openInMemoryDb() async {
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: DbHelper.schemaVersion,
        onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) async {
          await DbHelper.createSchema(db);
          await DbHelper.seedDefaults(db);
        },
      ),
    );
    return DbHelper(testDatabase: db);
  }

  group('Tag AND/OR Filter & Presets', () {
    test('AND requires all selected tags, OR matches any, and presets persist', () async {
      final dbHelper = await openInMemoryDb();
      final cats = await dbHelper.getCategories(type: TransactionType.expense);
      final wallets = await dbHelper.getWallets();
      final carTag = await dbHelper.insertTag(
        (await dbHelper.getTags()).firstWhere((t) => t.name == 'รถ'),
      );
      final repairTag = await dbHelper.insertTag(
        (await dbHelper.getTags()).firstWhere((t) => t.name == 'ซ่อมบำรุง'),
      );
      final now = DateTime(2026, 12, 15, 10, 0).millisecondsSinceEpoch;

      // tx1: #รถ + #ซ่อมบำรุง (500 THB)
      await dbHelper.insertTransactionWithTags(
        TransactionRecord(
          type: TransactionType.expense,
          amountSatang: 50000,
          note: 'เปลี่ยนยางรถ',
          categoryId: cats.first.id!,
          walletId: wallets.first.id!,
          transactionAt: now,
          createdAt: now,
          updatedAt: now,
        ),
        [carTag, repairTag],
      );
      // tx2: #รถ only (300 THB)
      await dbHelper.insertTransactionWithTags(
        TransactionRecord(
          type: TransactionType.expense,
          amountSatang: 30000,
          note: 'ล้างรถ',
          categoryId: cats.first.id!,
          walletId: wallets.first.id!,
          transactionAt: now,
          createdAt: now,
          updatedAt: now,
        ),
        [carTag],
      );
      // tx3: cancelled tx with both tags (MUST be excluded)
      await dbHelper.insertTransactionWithTags(
        TransactionRecord(
          type: TransactionType.expense,
          amountSatang: 99900,
          note: 'รายการยกเลิก',
          categoryId: cats.first.id!,
          walletId: wallets.first.id!,
          transactionAt: now,
          status: TransactionStatus.cancelled,
          createdAt: now,
          updatedAt: now,
        ),
        [carTag, repairTag],
      );

      final andResults = await dbHelper.queryTransactions(
        TransactionFilter(
          tagIds: [carTag, repairTag],
          tagLogic: TagFilterLogic.and,
          dateScope: DateScope.all,
        ),
      );
      expect(andResults.length, 1);
      expect(andResults.first.note, 'เปลี่ยนยางรถ');

      final orResults = await dbHelper.queryTransactions(
        TransactionFilter(
          tagIds: [carTag, repairTag],
          tagLogic: TagFilterLogic.or,
          dateScope: DateScope.all,
        ),
      );
      expect(orResults.length, 2);

      // Persist & reload Filter Preset
      final presetId = await dbHelper.insertFilterPreset(
        FilterPreset(
          name: 'ซ่อมรถด่วน',
          queryText: 'ยาง',
          typeFilter: 'expense',
          walletIds: [wallets.first.id!],
          categoryIds: [cats.first.id!],
          tagIds: [carTag, repairTag],
          tagLogic: TagFilterLogic.and,
          recurrenceFilter: RecurrenceFilter.single,
          dateScope: DateScope.month,
          sortOrder: 0,
          createdAt: now,
        ),
      );
      final presets = await dbHelper.getFilterPresets();
      final saved = presets.singleWhere((p) => p.id == presetId);
      expect(saved.name, 'ซ่อมรถด่วน');
      expect(saved.tagLogic, TagFilterLogic.and);
      expect(saved.tagIds, [carTag, repairTag]);
      expect(saved.recurrenceFilter, RecurrenceFilter.single);

      await dbHelper.close();
    });
  });

  group('Analytics Delta & Distinct Tag Grand Total', () {
    test('handles zero previous base as isNew without NaN/Infinity and flips income/expense polarity', () {
      const expenseNew = DeltaMetric(
        currentSatang: 50000,
        previousSatang: 0,
        isIncomeMetric: false,
      );
      expect(expenseNew.isNew, isTrue);
      expect(expenseNew.percentChangeUi, isNull);
      expect(expenseNew.isFavorable, isFalse);

      const expenseDown = DeltaMetric(
        currentSatang: 40000,
        previousSatang: 50000,
        isIncomeMetric: false,
      );
      expect(expenseDown.percentChangeUi, closeTo(-20.0, 0.0001));
      expect(expenseDown.isFavorable, isTrue); // spending less is good

      const incomeUp = DeltaMetric(
        currentSatang: 60000,
        previousSatang: 50000,
        isIncomeMetric: true,
      );
      expect(incomeUp.percentChangeUi, closeTo(20.0, 0.0001));
      expect(incomeUp.isFavorable, isTrue); // earning more is good
    });

    test('MTD comparison clips previous month to matching elapsed days', () {
      final current = AnalyticsService.resolveRange(
        scope: DateScope.month,
        anchorDate: DateTime(2026, 12, 15),
      )!;
      final comp = AnalyticsService.resolveComparisonRange(
        scope: DateScope.month,
        currentRange: current,
        comparisonMode: ComparisonMode.previousPeriod,
        fairMode: FairComparisonMode.mtd,
        nowOverride: DateTime(2026, 12, 15, 18, 0),
      )!;
      expect(comp.start, DateTime(2026, 11, 1));
      expect(comp.end.year, 2026);
      expect(comp.end.month, 11);
      expect(comp.end.day, 15);
    });

    test('multi-tag transaction shows full amount per tag but distinct Grand Total avoids double counting', () async {
      final dbHelper = await openInMemoryDb();
      final analytics = AnalyticsService(dbHelper);
      final cats = await dbHelper.getCategories(type: TransactionType.expense);
      final wallets = await dbHelper.getWallets();
      final tags = await dbHelper.getTags();
      final now = DateTime(2026, 12, 10, 12, 0).millisecondsSinceEpoch;

      // Single 500.00 THB transaction with 2 tags
      await dbHelper.insertTransactionWithTags(
        TransactionRecord(
          type: TransactionType.expense,
          amountSatang: 50000,
          note: 'เลี้ยงทีม',
          categoryId: cats.first.id!,
          walletId: wallets.first.id!,
          transactionAt: now,
          createdAt: now,
          updatedAt: now,
        ),
        [tags[0].id!, tags[1].id!],
      );

      final snap = await analytics.buildSnapshot(
        scope: DateScope.month,
        type: TransactionType.expense,
        anchorDate: DateTime(2026, 12, 15),
        comparisonMode: ComparisonMode.previousPeriod,
        fairComparisonMode: FairComparisonMode.fullPeriod,
      );

      // Each tag sees the full 500 THB (50,000 satang)
      expect(snap.tags.length, 2);
      expect(snap.tags[0].amountSatang, 50000);
      expect(snap.tags[1].amountSatang, 50000);

      // Grand Total strictly counts DISTINCT transaction.id -> 500 THB, NOT 1,000 THB!
      expect(snap.currentGrandTotalSatang, 50000);
      expect(snap.currentDistinctTransactionCount, 1);

      await dbHelper.close();
    });
  });
}

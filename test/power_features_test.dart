import 'package:flutter_test/flutter_test.dart';
import 'package:satang_ledger/database/db_helper.dart';
import 'package:satang_ledger/models/auto_rule.dart';
import 'package:satang_ledger/models/budget.dart';
import 'package:satang_ledger/models/enums.dart';
import 'package:satang_ledger/models/filter_preset.dart';
import 'package:satang_ledger/models/transaction_record.dart';
import 'package:satang_ledger/services/bulk_import_service.dart';
import 'package:satang_ledger/services/smart_entry_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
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

  group('Auto-Rule Engine + Dedup Hash + Batch Rollback', () {
    test('auto-fills category and tags from rule, skips duplicates, and rolls back entire batch', () async {
      final dbHelper = await openInMemoryDb();
      final service = BulkImportService(dbHelper);
      final cats = await dbHelper.getCategories(type: TransactionType.expense);
      final fuelCat = cats.firstWhere((c) => c.name == 'รถ/น้ำมัน');
      final tags = await dbHelper.getTags();
      final carTag = tags.firstWhere((t) => t.name == 'รถ');

      await dbHelper.insertAutoRule(
        AutoRule(
          name: 'เติมน้ำมัน PTT',
          matchKeyword: 'PTT',
          targetType: 'expense',
          categoryId: fuelCat.id,
          tagIds: [carTag.id!],
          priority: 10,
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );

      // Line 1: empty category -> should be filled by Auto-Rule PTT -> รถ/น้ำมัน + #รถ
      // Line 2: exact duplicate of Line 1 within the same paste -> flagged duplicate
      const pasted = '''
2026-12-30 09:00 | expense | 800.50 | | เงินสด | | เติมน้ำมัน PTT
2026-12-30 09:00 | expense | 800.50 | | เงินสด | | เติมน้ำมัน PTT
2026-12-30 12:00 | expense | 65 | อาหาร | เงินสด | #ทำงาน | ข้าวมันไก่
''';

      final parsed = await service.parseText(
        rawText: pasted,
        mode: BulkImportMode.transactions,
      );
      expect(parsed.totalRows, 3);
      expect(parsed.validCount, 2);
      expect(parsed.duplicateCount, 1);
      expect(parsed.autoMatchedCount, 1);
      expect(parsed.transactionRows.first.categoryName, 'รถ/น้ำมัน');
      expect(parsed.transactionRows.first.tagNames, contains('รถ'));

      final commit1 = await service.commitImport(parseResult: parsed);
      expect(commit1.importedCount, 2);
      expect(commit1.skippedDuplicateCount, 1);
      expect(commit1.batchId, isNotNull);

      // Re-importing the exact same text should skip ALL lines as duplicates against DB
      final reParsed = await service.parseText(
        rawText: pasted,
        mode: BulkImportMode.transactions,
      );
      expect(reParsed.validCount, 0);
      expect(reParsed.duplicateCount, 3);

      // Rollback entire batch in 1 atomic operation
      final deletedIds = await dbHelper.rollbackImportBatch(commit1.batchId!);
      expect(deletedIds.length, 2);

      // Verify distinct categories with same date/amount/wallet/note produce DIFFERENT dedup hashes
      final hashA = BulkImportService.computeDedupHash(
        transactionAt: DateTime(2026, 12, 30, 12, 0),
        type: TransactionType.expense,
        amountSatang: 5000,
        categoryName: 'อาหาร',
        walletName: 'เงินสด',
        note: '',
      );
      final hashB = BulkImportService.computeDedupHash(
        transactionAt: DateTime(2026, 12, 30, 12, 0),
        type: TransactionType.expense,
        amountSatang: 5000,
        categoryName: 'เครื่องดื่ม',
        walletName: 'เงินสด',
        note: '',
      );
      expect(hashA, isNot(hashB));

      final remaining = await dbHelper.queryTransactions(
        const TransactionFilter(dateScope: DateScope.all),
      );
      expect(remaining, isEmpty);

      await dbHelper.close();
    });
  });

  group('Quick Smart-Bar Parser', () {
    test('extracts amount, note, tags, wallet alias, income flag, and applies auto-rules', () async {
      final dbHelper = await openInMemoryDb();
      final wallets = await dbHelper.getWallets();
      final categories = await dbHelper.getCategories();
      final tags = await dbHelper.getTags();
      final fuelCat = categories.firstWhere((c) => c.name == 'รถ/น้ำมัน');
      final rules = [
        AutoRule(
          id: 1,
          name: 'PTT Rule',
          matchKeyword: 'PTT',
          targetType: 'expense',
          categoryId: fuelCat.id,
          tagIds: [tags.first.id!],
          priority: 10,
          createdAt: 0,
        ),
      ];

      final exp = SmartEntryService.parse(
        rawInput: 'เติมน้ำมัน PTT 800.50 #รถ scb',
        wallets: wallets,
        categories: categories,
        tags: tags,
        autoRules: rules,
      );
      expect(exp.type, TransactionType.expense);
      expect(exp.amountSatang, 80050);
      expect(exp.note, 'เติมน้ำมัน PTT');
      expect(exp.walletName, 'บัญชีธนาคาร'); // scb alias -> bank wallet
      expect(exp.categoryId, fuelCat.id);
      expect(exp.tagNames, contains('รถ'));
      expect(exp.tagNames, contains(tags.first.name));

      final inc = SmartEntryService.parse(
        rawInput: '+เงินเดือน 35000 เงินสด',
        wallets: wallets,
        categories: categories,
        tags: tags,
        autoRules: rules,
      );
      expect(inc.type, TransactionType.income);
      expect(inc.amountSatang, 3500000);
      expect(inc.walletName, 'เงินสด');

      final inlineInc = SmartEntryService.parse(
        rawInput: 'โบนัส +5000 scb',
        wallets: wallets,
        categories: categories,
        tags: tags,
        autoRules: rules,
      );
      expect(inlineInc.type, TransactionType.income);
      expect(inlineInc.amountSatang, 500000);
      expect(inlineInc.walletName, 'บัญชีธนาคาร');

      final qtyVsPrice = SmartEntryService.parse(
        rawInput: 'ซื้อน้ำ 2 ขวด 30 เงินสด',
        wallets: wallets,
        categories: categories,
        tags: tags,
        autoRules: rules,
      );
      expect(qtyVsPrice.amountSatang, 3000); // picks 30 THB, not quantity 2

      final porkFresh = SmartEntryService.parse(
        rawInput: 'หมู สด 120 kbank',
        wallets: wallets,
        categories: categories,
        tags: tags,
        autoRules: rules,
      );
      expect(porkFresh.amountSatang, 12000);
      expect(porkFresh.walletName, 'บัญชีธนาคาร'); // kbank, not falsely matching "สด"

      await dbHelper.close();
    });
  });

  group('Soft Delete Trash (10-Day Retention & Undo)', () {
    test('soft-deletes transactions and budgets, hides from queries, restores cleanly, and purges >10 days', () async {
      final dbHelper = await openInMemoryDb();
      final cats = await dbHelper.getCategories(type: TransactionType.expense);
      final wallets = await dbHelper.getWallets();
      final now = DateTime(2026, 12, 30, 12, 0);

      final txId = await dbHelper.insertTransactionWithTags(
        TransactionRecord(
          type: TransactionType.expense,
          amountSatang: 25000,
          note: 'เผลอลบ',
          categoryId: cats.first.id!,
          walletId: wallets.first.id!,
          transactionAt: now.millisecondsSinceEpoch,
          createdAt: now.millisecondsSinceEpoch,
          updatedAt: now.millisecondsSinceEpoch,
        ),
        const [],
      );
      final budgetId = await dbHelper.insertBudget(
        const BudgetModel(
          scopeType: BudgetScopeType.overall,
          limitSatang: 500000,
          cycleType: BudgetCycleType.monthly,
        ),
      );

      // Soft delete both
      await dbHelper.softDeleteTransaction(txId);
      await dbHelper.softDeleteBudget(budgetId);

      // Hidden from active feed & budgets
      final activeTx = await dbHelper.queryTransactions(
        const TransactionFilter(dateScope: DateScope.all),
      );
      expect(activeTx, isEmpty);
      expect(await dbHelper.getBudgets(), isEmpty);

      // Visible in trash
      expect((await dbHelper.getTrashedTransactions()).length, 1);
      expect((await dbHelper.getTrashedBudgets()).length, 1);

      // Undo / restore
      await dbHelper.restoreTransaction(txId);
      await dbHelper.restoreBudget(budgetId);
      expect((await dbHelper.queryTransactions(const TransactionFilter(dateScope: DateScope.all))).length, 1);
      expect((await dbHelper.getBudgets()).length, 1);

      // Soft delete again and test 10-day expiration purge
      await dbHelper.softDeleteTransaction(txId);
      final purgedSoon = await dbHelper.purgeExpiredTrash(
        retentionDays: 10,
        nowOverride: DateTime.now().add(const Duration(days: 5)),
      );
      expect(purgedSoon.transactionsPurged, 0);

      final purgedExpired = await dbHelper.purgeExpiredTrash(
        retentionDays: 10,
        nowOverride: DateTime.now().add(const Duration(days: 11)),
      );
      expect(purgedExpired.transactionsPurged, 1);
      expect(await dbHelper.getTrashedTransactions(), isEmpty);

      await dbHelper.close();
    });
  });
}

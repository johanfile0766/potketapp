import 'package:flutter_test/flutter_test.dart';
import 'package:satang_ledger/database/db_helper.dart';
import 'package:satang_ledger/models/enums.dart';
import 'package:satang_ledger/models/filter_preset.dart';
import 'package:satang_ledger/services/installment_payoff_service.dart';
import 'package:satang_ledger/services/recurrence_service.dart';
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

  group('Early Payoff (Atomic SQLite Transaction)', () {
    test('rejects discount greater than remaining balance', () async {
      final dbHelper = await openInMemoryDb();
      final recurrence = RecurrenceService(dbHelper);
      final payoffService = InstallmentPayoffService(dbHelper);

      final cats = await dbHelper.getCategories(type: TransactionType.expense);
      final wallets = await dbHelper.getWallets();
      final now = DateTime(2026, 12, 29, 12, 0);

      final plan = await recurrence.createInstallmentPlan(
        type: TransactionType.expense,
        totalSatang: 300000, // 3,000.00 / 3 = 1,000.00 each
        note: 'ผ่อนโทรศัพท์',
        categoryId: cats.first.id!,
        walletId: wallets.first.id!,
        tagIds: const [],
        startAt: DateTime(2026, 12, 1, 10, 0),
        intervalType: RecurrenceIntervalType.monthly,
        intervalValue: 1,
        count: 3,
        nowOverride: now,
      );

      // 1 posted (1,000) + 2 scheduled (2,000 remaining)
      await expectLater(
        () => payoffService.executeEarlyPayoff(
          installmentGroupId: plan.groupId,
          discountSatang: 200001, // exceeds 200,000 satang
          payoffDate: now,
          walletId: wallets.last.id!,
        ),
        throwsArgumentError,
      );

      await dbHelper.close();
    });

    test('cancels scheduled rows, preserves posted rows, disables rule, inserts payoff tx with tags', () async {
      final dbHelper = await openInMemoryDb();
      final recurrence = RecurrenceService(dbHelper);
      final payoffService = InstallmentPayoffService(dbHelper);

      final cats = await dbHelper.getCategories(type: TransactionType.expense);
      final wallets = await dbHelper.getWallets();
      final tags = await dbHelper.getTags();
      final now = DateTime(2026, 12, 29, 12, 0);

      final created = await recurrence.createInstallmentPlan(
        type: TransactionType.expense,
        totalSatang: 100000, // 1,000.00 -> [33333, 33333, 33334]
        note: 'ผ่อนเครื่องใช้ไฟฟ้า',
        categoryId: cats.first.id!,
        walletId: wallets.first.id!,
        tagIds: [tags[0].id!, tags[1].id!],
        startAt: DateTime(2026, 12, 1, 10, 0), // 1 posted, 2 scheduled
        intervalType: RecurrenceIntervalType.monthly,
        intervalValue: 1,
        count: 3,
        nowOverride: now,
      );

      final beforeSummary = await payoffService.getPlanSummary(created.groupId);
      expect(beforeSummary!.postedCount, 1);
      expect(beforeSummary.scheduledCount, 2);
      expect(beforeSummary.remainingSatang, 66667);

      final result = await payoffService.executeEarlyPayoff(
        installmentGroupId: created.groupId,
        discountSatang: 5000, // 50.00 THB discount
        payoffDate: now,
        walletId: wallets[1].id!, // switched wallet from original
      );

      expect(result.cancelledTransactionIds.length, 2);
      expect(result.remainingSatang, 66667);
      expect(result.discountSatang, 5000);
      expect(result.payoffSatang, 61667);

      final allGroupTx = await dbHelper.getTransactionsByInstallmentGroup(created.groupId);
      expect(allGroupTx.length, 4); // 1 posted + 2 cancelled + 1 early payoff posted

      final postedOriginal = allGroupTx.where((t) => !t.isEarlyPayoff && t.status == TransactionStatus.posted).toList();
      final cancelledOriginal = allGroupTx.where((t) => t.status == TransactionStatus.cancelled).toList();
      final payoffTx = allGroupTx.where((t) => t.isEarlyPayoff).single;

      expect(postedOriginal.length, 1);
      expect(postedOriginal.single.amountSatang, 33333);
      expect(cancelledOriginal.length, 2);
      expect(payoffTx.status, TransactionStatus.posted);
      expect(payoffTx.amountSatang, 61667);
      expect(payoffTx.payoffDiscountSatang, 5000);
      expect(payoffTx.walletId, wallets[1].id!);
      expect(payoffTx.categoryId, cats.first.id!);
      expect(payoffTx.tags.map((t) => t.id).toSet(), {tags[0].id!, tags[1].id!});

      // Verify recurring rule deactivated
      final rule = await dbHelper.getRecurringRuleById(postedOriginal.single.recurringRuleId!);
      expect(rule!.isActive, isFalse);

      // Verify cashflow summary strictly excludes cancelled rows: 33333 + 61667 = 95000
      final cashflow = await dbHelper.queryCashflowSummary(
        const TransactionFilter(dateScope: DateScope.all),
      );
      expect(cashflow.expenseSatang, 95000);
      expect(cashflow.transactionCount, 2);

      // Verify startup sync does not recreate cancelled rows
      await recurrence.syncRecurringRules(nowOverride: now.add(const Duration(days: 120)));
      final afterSync = await dbHelper.getTransactionsByInstallmentGroup(created.groupId);
      expect(afterSync.length, 4);

      await dbHelper.close();
    });
  });
}

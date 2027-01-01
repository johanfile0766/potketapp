import 'package:flutter_test/flutter_test.dart';
import 'package:satang_ledger/database/db_helper.dart';
import 'package:satang_ledger/models/enums.dart';
import 'package:satang_ledger/models/filter_preset.dart';
import 'package:satang_ledger/models/transaction_record.dart';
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

  group('Feed Tab Separation (Up To Today vs Future)', () {
    test('upToToday excludes future and scheduled transactions while future shows them', () async {
      final dbHelper = await openInMemoryDb();
      final cats = await dbHelper.getCategories(type: TransactionType.expense);
      final wallets = await dbHelper.getWallets();

      final todayNoon = DateTime(2026, 12, 30, 12, 0).millisecondsSinceEpoch;
      final todayCutoff = DateTime(2026, 12, 30, 23, 59, 59, 999).millisecondsSinceEpoch;
      final tomorrowNoon = DateTime(2026, 12, 31, 12, 0).millisecondsSinceEpoch;

      await dbHelper.insertTransactionWithTags(
        TransactionRecord(
          type: TransactionType.expense,
          amountSatang: 10000,
          note: 'วันนี้',
          categoryId: cats.first.id!,
          walletId: wallets.first.id!,
          transactionAt: todayNoon,
          status: TransactionStatus.posted,
          createdAt: todayNoon,
          updatedAt: todayNoon,
        ),
        const [],
      );
      await dbHelper.insertTransactionWithTags(
        TransactionRecord(
          type: TransactionType.expense,
          amountSatang: 20000,
          note: 'พรุ่งนี้รอจ่าย',
          categoryId: cats.first.id!,
          walletId: wallets.first.id!,
          transactionAt: tomorrowNoon,
          status: TransactionStatus.scheduled,
          createdAt: todayNoon,
          updatedAt: todayNoon,
        ),
        const [],
      );

      final upToTodayRows = await dbHelper.queryTransactions(
        TransactionFilter(
          dateScope: DateScope.all,
          feedTabMode: FeedTabMode.upToToday,
          todayCutoffMs: todayCutoff,
        ),
      );
      expect(upToTodayRows.length, 1);
      expect(upToTodayRows.single.note, 'วันนี้');

      final futureRows = await dbHelper.queryTransactions(
        TransactionFilter(
          dateScope: DateScope.all,
          feedTabMode: FeedTabMode.future,
          todayCutoffMs: todayCutoff,
        ),
      );
      expect(futureRows.length, 1);
      expect(futureRows.single.note, 'พรุ่งนี้รอจ่าย');

      await dbHelper.close();
    });
  });

  group('Recurring Rules Management & Bulk Delete', () {
    test('updates recurring rule and syncs only future scheduled rows, then bulk deletes future', () async {
      final dbHelper = await openInMemoryDb();
      final recurrence = RecurrenceService(dbHelper);
      final cats = await dbHelper.getCategories(type: TransactionType.expense);
      final wallets = await dbHelper.getWallets();
      final tags = await dbHelper.getTags();
      final now = DateTime(2026, 12, 30, 10, 0);

      await recurrence.createRecurringTransaction(
        type: TransactionType.expense,
        amountSatang: 50000,
        note: 'ค่าเน็ตเดิม',
        categoryId: cats.first.id!,
        walletId: wallets.first.id!,
        tagIds: [tags.first.id!],
        startAt: DateTime(2026, 12, 1, 9, 0), // 1 posted + 2 scheduled
        intervalType: RecurrenceIntervalType.monthly,
        intervalValue: 1,
        totalOccurrences: 3,
        nowOverride: now,
      );

      final summaries = await dbHelper.getRecurringRuleSummaries();
      expect(summaries.length, 1);
      final rule = summaries.single.rule;
      expect(summaries.single.postedCount, 1);
      expect(summaries.single.scheduledCount, 2);

      // Verify clearReminderOffset actually sets reminderOffsetMinutes to null
      final cleared = rule.copyWith(reminderOffsetMinutes: 60).copyWith(
        clearReminderOffset: true,
      );
      expect(cleared.reminderOffsetMinutes, isNull);

      // Update amount & note on rule and apply to future scheduled rows only
      final updateResult = await dbHelper.updateRecurringRuleAndFuture(
        updatedRule: rule.copyWith(
          amountSatang: 65000,
          note: 'ค่าเน็ตใหม่',
        ),
        tagIds: [tags[1].id!],
        applyToScheduledRows: true,
      );
      expect(updateResult.updatedIds.length, 2);
      expect(updateResult.intervalChanged, isFalse);

      final all = await dbHelper.queryTransactions(
        const TransactionFilter(dateScope: DateScope.all),
      );
      final posted = all.where((t) => t.status == TransactionStatus.posted).single;
      final scheduled = all.where((t) => t.status == TransactionStatus.scheduled).toList();
      expect(posted.amountSatang, 50000);
      expect(posted.note, 'ค่าเน็ตเดิม');
      expect(scheduled.every((t) => t.amountSatang == 65000 && t.note == 'ค่าเน็ตใหม่'), isTrue);

      // Delete future scheduled rows in one shot while keeping posted history
      final deletedFuture = await dbHelper.deleteFutureTransactionsForRule(
        rule.id!,
        deactivateRule: true,
      );
      expect(deletedFuture.length, 2);

      final afterDelete = await dbHelper.queryTransactions(
        const TransactionFilter(dateScope: DateScope.all),
      );
      expect(afterDelete.length, 1);
      expect(afterDelete.single.status, TransactionStatus.posted);

      final refreshedRule = await dbHelper.getRecurringRuleById(rule.id!);
      expect(refreshedRule!.isActive, isFalse);

      await dbHelper.close();
    });

    test('converts single saved transaction into installment plan atomically', () async {
      final dbHelper = await openInMemoryDb();
      final recurrence = RecurrenceService(dbHelper);
      final cats = await dbHelper.getCategories(type: TransactionType.expense);
      final wallets = await dbHelper.getWallets();
      final now = DateTime(2026, 12, 30, 12, 0);

      final singleId = await dbHelper.insertTransactionWithTags(
        TransactionRecord(
          type: TransactionType.expense,
          amountSatang: 100000,
          note: 'ซื้อทีวี',
          categoryId: cats.first.id!,
          walletId: wallets.first.id!,
          transactionAt: now.millisecondsSinceEpoch,
          createdAt: now.millisecondsSinceEpoch,
          updatedAt: now.millisecondsSinceEpoch,
        ),
        const [],
      );

      final converted = await recurrence.convertSingleToInstallmentPlan(
        existingTransactionId: singleId,
        type: TransactionType.expense,
        totalSatang: 100000,
        note: 'ซื้อทีวี (ผ่อน)',
        categoryId: cats.first.id!,
        walletId: wallets.first.id!,
        tagIds: const [],
        startAt: now,
        intervalType: RecurrenceIntervalType.monthly,
        intervalValue: 1,
        count: 3,
        nowOverride: now,
      );

      expect(converted.transactionIds.length, 3);
      final oldTx = await dbHelper.getTransactionById(singleId);
      expect(oldTx, isNull); // replaced atomically, no orphaned duplicate

      final groupRows = await dbHelper.getTransactionsByInstallmentGroup(converted.groupId);
      expect(groupRows.map((r) => r.amountSatang).toList(), [33333, 33333, 33334]);

      await dbHelper.close();
    });

    test('bulk deletes multiple selected transactions atomically', () async {
      final dbHelper = await openInMemoryDb();
      final cats = await dbHelper.getCategories(type: TransactionType.expense);
      final wallets = await dbHelper.getWallets();
      final now = DateTime(2026, 12, 30, 12, 0).millisecondsSinceEpoch;

      final ids = <int>[];
      for (var i = 0; i < 4; i++) {
        ids.add(
          await dbHelper.insertTransactionWithTags(
            TransactionRecord(
              type: TransactionType.expense,
              amountSatang: 10000 * (i + 1),
              note: 'tx-$i',
              categoryId: cats.first.id!,
              walletId: wallets.first.id!,
              transactionAt: now,
              createdAt: now,
              updatedAt: now,
            ),
            const [],
          ),
        );
      }

      final deleted = await dbHelper.deleteTransactionsByIds(ids.sublist(0, 3));
      expect(deleted, 3);

      final remaining = await dbHelper.queryTransactions(
        const TransactionFilter(dateScope: DateScope.all),
      );
      expect(remaining.length, 1);
      expect(remaining.single.id, ids.last);

      await dbHelper.close();
    });
  });
}

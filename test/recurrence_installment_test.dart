import 'package:flutter_test/flutter_test.dart';
import 'package:satang_ledger/database/db_helper.dart';
import 'package:satang_ledger/models/enums.dart';
import 'package:satang_ledger/models/money_utils.dart';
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

  group('Recurrence Engine', () {
    test('clamps day 31 to month-end without drifting away from 31 (non-leap & leap years)', () {
      final nonLeapDates = RecurrenceService.generateOccurrences(
        startAt: DateTime(2025, 1, 31, 9, 0),
        intervalType: RecurrenceIntervalType.monthly,
        intervalValue: 1,
        maxOccurrences: 6,
      );
      expect(
        nonLeapDates.map(RecurrenceService.dateKey).toList(),
        [
          '2025-01-31',
          '2025-02-28',
          '2025-03-31',
          '2025-04-30',
          '2025-05-31',
          '2025-06-30',
        ],
      );

      final leapDates = RecurrenceService.generateOccurrences(
        startAt: DateTime(2024, 1, 31, 9, 0),
        intervalType: RecurrenceIntervalType.monthly,
        intervalValue: 1,
        maxOccurrences: 4,
      );
      expect(
        leapDates.map(RecurrenceService.dateKey).toList(),
        [
          '2024-01-31',
          '2024-02-29',
          '2024-03-31',
          '2024-04-30',
        ],
      );
    });

    test('yearly recurrence on Feb 29 leap year clamps to Feb 28 then returns to Feb 29', () {
      final dates = RecurrenceService.generateOccurrences(
        startAt: DateTime(2024, 2, 29, 10, 0),
        intervalType: RecurrenceIntervalType.yearly,
        intervalValue: 1,
        maxOccurrences: 5,
      );
      expect(
        dates.map(RecurrenceService.dateKey).toList(),
        [
          '2024-02-29',
          '2025-02-28',
          '2026-02-28',
          '2027-02-28',
          '2028-02-29',
        ],
      );
    });

    test('workday recurrence skips Saturdays and Sundays', () {
      // 2026-12-26 is Saturday -> should start Monday 2026-12-28.
      final dates = RecurrenceService.generateOccurrences(
        startAt: DateTime(2026, 12, 26, 8, 0),
        intervalType: RecurrenceIntervalType.workday,
        intervalValue: 1,
        maxOccurrences: 6,
      );
      expect(
        dates.map(RecurrenceService.dateKey).toList(),
        [
          '2026-12-28', // Mon
          '2026-12-29', // Tue
          '2026-12-30', // Wed
          '2026-12-31', // Thu
          '2027-01-01', // Fri
          '2027-01-04', // Mon (skipped Sat/Sun)
        ],
      );
    });

    test('syncRecurringRules is idempotent on repeated app startup', () async {
      final dbHelper = await openInMemoryDb();
      final service = RecurrenceService(dbHelper);
      final cats = await dbHelper.getCategories(type: TransactionType.expense);
      final wallets = await dbHelper.getWallets();

      final now = DateTime(2026, 12, 29, 10, 0);
      await service.createRecurringTransaction(
        type: TransactionType.expense,
        amountSatang: 50000,
        note: 'ค่าอินเทอร์เน็ต',
        categoryId: cats.first.id!,
        walletId: wallets.first.id!,
        tagIds: const [],
        startAt: DateTime(2026, 12, 1, 10, 0),
        intervalType: RecurrenceIntervalType.monthly,
        intervalValue: 1,
        totalOccurrences: 3,
        nowOverride: now,
      );

      final db = await dbHelper.database;
      final beforeCount = (await db.rawQuery('SELECT COUNT(*) AS cnt FROM transactions')).first['cnt'] as int;

      // Simulate reopening app multiple times
      await service.syncRecurringRules(nowOverride: now);
      await service.syncRecurringRules(nowOverride: now);
      await service.syncRecurringRules(nowOverride: now);

      final afterCount = (await db.rawQuery('SELECT COUNT(*) AS cnt FROM transactions')).first['cnt'] as int;
      expect(beforeCount, 3);
      expect(afterCount, 3);
      await dbHelper.close();
    });
  });

  group('Installment Split', () {
    test('splits 1,000.00 THB across 3 installments placing remainder satang on last', () {
      final amounts = MoneyUtils.splitInstallments(100000, 3);
      expect(amounts, [33333, 33333, 33334]);
      expect(amounts.fold<int>(0, (a, b) => a + b), 100000);
    });

    test('calculates installment schedule automatically from end date', () {
      final schedule = RecurrenceService.buildInstallmentSchedule(
        totalSatang: 100000,
        startAt: DateTime(2026, 1, 31, 12, 0),
        intervalType: RecurrenceIntervalType.monthly,
        intervalValue: 1,
        endAt: DateTime(2026, 3, 31),
      );
      expect(schedule.length, 3);
      expect(schedule.map((e) => e.scheduledDateKey).toList(), [
        '2026-01-31',
        '2026-02-28',
        '2026-03-31',
      ]);
      expect(schedule.map((e) => e.amountSatang).toList(), [33333, 33333, 33334]);
      expect(schedule.fold<int>(0, (s, e) => s + e.amountSatang), 100000);
    });
  });
}

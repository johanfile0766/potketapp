import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:satang_ledger/database/db_helper.dart';
import 'package:satang_ledger/models/enums.dart';
import 'package:satang_ledger/models/transaction_record.dart';
import 'package:satang_ledger/services/ai_export_service.dart';
import 'package:satang_ledger/services/analytics_service.dart';
import 'package:satang_ledger/services/bulk_import_service.dart';
import 'package:satang_ledger/services/installment_payoff_service.dart';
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

  group('Bulk Text Import', () {
    test('separates valid and invalid lines with exact line numbers and auto-creates missing entities', () async {
      final dbHelper = await openInMemoryDb();
      final service = BulkImportService(dbHelper);

      const pasted = '''
2026-12-29 12:30 | expense | 120.50 | อาหาร | เงินสด | #ข้าวเที่ยง,#ทำงาน | ข้าวมันไก่
invalid-date | expense | 50 | อาหาร | เงินสด | | แถวเสียวันที่
2026-12-29 14:00 | expense | -99 | อาหาร | เงินสด | | แถวเสียติดลบ
2026-12-29 18:00 | expense | 250.25 | กีฬาใหม่ | กระเป๋าใหม่ | #แท็กใหม่ | รองเท้าวิ่ง
''';

      final parsed = await service.parseText(
        rawText: pasted,
        mode: BulkImportMode.transactions,
      );

      expect(parsed.totalRows, 4);
      expect(parsed.validCount, 2);
      expect(parsed.invalidCount, 2);
      expect(parsed.transactionRows[1].lineNumber, 2);
      expect(parsed.transactionRows[1].error, contains('วันที่ผิดรูปแบบ'));
      expect(parsed.transactionRows[2].lineNumber, 3);
      expect(parsed.transactionRows[2].error, contains('จำนวนเงินไม่ถูกต้อง'));
      expect(parsed.missingCategories, contains('กีฬาใหม่'));
      expect(parsed.missingWallets, contains('กระเป๋าใหม่'));
      expect(parsed.missingTags, containsAll(['ข้าวเที่ยง', 'แท็กใหม่']));

      final commit = await service.commitImport(
        parseResult: parsed,
        autoCreateMissing: true,
      );
      expect(commit.importedCount, 2);
      expect(commit.skippedCount, 2);
      expect(commit.createdCategories, 1);
      expect(commit.createdWallets, 1);
      expect(commit.createdTags, 2);

      await dbHelper.close();
    });
  });

  group('AI-Ready Export', () {
    test('masks wallet names as Wallet A/B and strips personal notes when privacy masking enabled', () async {
      final dbHelper = await openInMemoryDb();
      final analytics = AnalyticsService(dbHelper);
      final installments = InstallmentPayoffService(dbHelper);
      final exportService = AiExportService(dbHelper, analytics, installments);

      final cats = await dbHelper.getCategories(type: TransactionType.expense);
      final wallets = await dbHelper.getWallets();
      final now = DateTime(2026, 12, 15, 12, 0).millisecondsSinceEpoch;

      await dbHelper.insertTransactionWithTags(
        TransactionRecord(
          type: TransactionType.expense,
          amountSatang: 45050,
          note: 'Secret personal note',
          categoryId: cats.first.id!,
          walletId: wallets[0].id!,
          transactionAt: now,
          createdAt: now,
          updatedAt: now,
        ),
        const [],
      );
      await dbHelper.insertTransactionWithTags(
        TransactionRecord(
          type: TransactionType.expense,
          amountSatang: 20000,
          note: 'Another private memo',
          categoryId: cats.first.id!,
          walletId: wallets[1].id!,
          transactionAt: now,
          createdAt: now,
          updatedAt: now,
        ),
        const [],
      );

      final mdOut = await exportService.generate(
        options: const AiExportOptions(
          format: AiExportFormat.markdown,
          scope: DateScope.month,
          maskWallets: true,
          stripNotes: true,
        ),
        anchorDate: DateTime(2026, 12, 15),
      );
      expect(mdOut.content, contains('Wallet A'));
      expect(mdOut.content, contains('Wallet B'));
      expect(mdOut.content, isNot(contains(wallets[0].name)));
      expect(mdOut.content, isNot(contains(wallets[1].name)));
      expect(mdOut.content, isNot(contains('Secret personal note')));
      expect(mdOut.estimatedTokens, greaterThan(0));

      final jsonOut = await exportService.generate(
        options: const AiExportOptions(
          format: AiExportFormat.json,
          scope: DateScope.month,
          maskWallets: true,
          stripNotes: true,
        ),
        anchorDate: DateTime(2026, 12, 15),
      );
      final decoded = jsonDecode(jsonOut.content) as Map<String, dynamic>;
      expect(decoded['masked_wallets'], isTrue);
      expect(decoded['notes_stripped'], isTrue);

      final csvOut = await exportService.generate(
        options: const AiExportOptions(
          format: AiExportFormat.csv,
          scope: DateScope.month,
          maskWallets: true,
          stripNotes: true,
        ),
        anchorDate: DateTime(2026, 12, 15),
      );
      expect(csvOut.content, contains('datetime,type,amount,category,wallet'));
      expect(csvOut.content, contains('Wallet A'));
      expect(csvOut.content, isNot(contains('Secret personal note')));

      await dbHelper.close();
    });
  });
}

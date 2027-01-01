import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../database/db_helper.dart';

class BackupService {
  BackupService(this._dbHelper);

  final DbHelper _dbHelper;

  static const List<String> _orderedTables = [
    'wallets',
    'categories',
    'tags',
    'auto_rules',
    'import_batches',
    'recurring_rules',
    'transactions',
    'transaction_tags',
    'filter_presets',
    'budgets',
    'app_settings',
  ];

  /// Exports the entire SQLite database as a portable UTF-8 JSON file.
  Future<File> exportJsonBackup() async {
    final db = await _dbHelper.database;
    final payload = <String, Object?>{
      'app': 'satang_ledger',
      'schema_version': DbHelper.schemaVersion,
      'exported_at': DateTime.now().toIso8601String(),
      'tables': <String, List<Map<String, Object?>>>{},
    };

    final tablesMap = payload['tables']! as Map<String, List<Map<String, Object?>>>;
    for (final table in _orderedTables) {
      tablesMap[table] = await db.query(table);
    }

    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final file = File(p.join(dir.path, 'satang_ledger_backup_$ts.json'));
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
    return file;
  }

  /// Restores the entire database atomically from a JSON backup file.
  Future<int> importJsonBackup(File jsonFile) async {
    final raw = await jsonFile.readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> || decoded['tables'] is! Map) {
      throw const FormatException('ไฟล์สำรอง JSON ไม่ถูกต้อง');
    }

    final tables = decoded['tables'] as Map<String, dynamic>;
    final db = await _dbHelper.database;
    var totalRestored = 0;

    await db.transaction((txn) async {
      await txn.execute('PRAGMA foreign_keys = OFF');
      try {
        for (final table in _orderedTables.reversed) {
          await txn.delete(table);
        }
        for (final table in _orderedTables) {
          final rows = tables[table];
          if (rows is! List) continue;
          for (final item in rows) {
            if (item is Map<String, dynamic>) {
              await txn.insert(
                table,
                item.map((k, v) => MapEntry(k, v)),
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
              totalRestored++;
            }
          }
        }
      } finally {
        await txn.execute('PRAGMA foreign_keys = ON');
      }
    });

    return totalRestored;
  }

  /// Copies the raw SQLite `.db` file to a shareable temporary location.
  Future<File> exportSqliteFile() async {
    final dbPath = await _dbHelper.getDatabaseFilePath();
    final source = File(dbPath);
    if (!await source.exists()) {
      throw StateError('ไม่พบไฟล์ฐานข้อมูล');
    }
    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final dest = File(p.join(dir.path, 'satang_ledger_$ts.db'));
    return source.copy(dest.path);
  }

  /// Replaces the local SQLite database file from a backup `.db` file.
  Future<void> importSqliteFile(File dbBackupFile) async {
    if (!await dbBackupFile.exists()) {
      throw StateError('ไม่พบไฟล์ฐานข้อมูลที่เลือก');
    }
    // Validate SQLite header magic bytes ("SQLite format 3\0").
    final header = await dbBackupFile.openRead(0, 16).first;
    final headerStr = utf8.decode(header.take(15).toList(), allowMalformed: true);
    if (headerStr != 'SQLite format 3') {
      throw const FormatException('ไฟล์ที่เลือกไม่ใช่ฐานข้อมูล SQLite ที่ถูกต้อง');
    }

    final destPath = await _dbHelper.getDatabaseFilePath();
    await _dbHelper.close();
    await dbBackupFile.copy(destPath);
    await _dbHelper.database;
  }

  /// Writes arbitrary text content (Markdown/JSON/CSV) to a temporary file for sharing.
  Future<File> writeExportTempFile({
    required String content,
    required String prefix,
    required String extension,
  }) async {
    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final file = File(p.join(dir.path, '${prefix}_$ts.$extension'));
    await file.writeAsString(content);
    return file;
  }
}

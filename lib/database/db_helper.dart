import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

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

class DbHelper {
  DbHelper({
    Database? testDatabase,
    String? customDbPath,
  })  : _db = testDatabase,
        _customDbPath = customDbPath;

  static const int schemaVersion = 4;
  static const String dbFileName = 'satang_ledger.db';

  Database? _db;
  final String? _customDbPath;
  Completer<Database>? _openingCompleter;

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    if (_openingCompleter != null) return _openingCompleter!.future;

    _openingCompleter = Completer<Database>();
    try {
      final path = _customDbPath ?? p.join(await getDatabasesPath(), dbFileName);
      final db = await openDatabase(
        path,
        version: schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await createSchema(db);
          await seedDefaults(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await seedMissingDefaultCategories(db);
          }
          if (oldVersion < 3) {
            await mergeLegacyRenamedDefaultCategories(db);
          }
          if (oldVersion < 4) {
            await migrateToV4(db);
          }
        },
      );
      _db = db;
      _openingCompleter!.complete(db);
      return db;
    } catch (e, st) {
      _openingCompleter!.completeError(e, st);
      rethrow;
    } finally {
      _openingCompleter = null;
    }
  }

  Future<String> getDatabaseFilePath() async {
    return _customDbPath ?? p.join(await getDatabasesPath(), dbFileName);
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  /// Creates the full normalized SQLite schema (9 tables + performance & idempotency indexes).
  static Future<void> createSchema(DatabaseExecutor db) async {
    await db.execute('PRAGMA foreign_keys = ON');

    await db.execute('''
      CREATE TABLE wallets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        wallet_type TEXT NOT NULL CHECK (wallet_type IN ('cash','bank','ewallet','credit')),
        initial_balance_satang INTEGER NOT NULL DEFAULT 0,
        color INTEGER NOT NULL,
        icon TEXT NOT NULL,
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0,1)),
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        type TEXT NOT NULL CHECK (type IN ('income','expense')),
        color INTEGER NOT NULL,
        icon TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        color INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE recurring_rules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        type TEXT NOT NULL CHECK (type IN ('income','expense')),
        amount_satang INTEGER NOT NULL CHECK (amount_satang >= 0),
        total_principal_satang INTEGER,
        note TEXT NOT NULL DEFAULT '',
        category_id INTEGER NOT NULL,
        wallet_id INTEGER NOT NULL,
        interval_type TEXT NOT NULL CHECK (
          interval_type IN (
            'daily','workday','custom_days','weekly',
            'custom_weeks','monthly','custom_months','yearly'
          )
        ),
        interval_value INTEGER NOT NULL DEFAULT 1,
        start_at INTEGER NOT NULL,
        end_at INTEGER,
        total_occurrences INTEGER,
        is_installment INTEGER NOT NULL DEFAULT 0 CHECK (is_installment IN (0,1)),
        reminder_offset_minutes INTEGER,
        is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
        FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE RESTRICT,
        FOREIGN KEY (wallet_id) REFERENCES wallets(id) ON DELETE RESTRICT
      )
    ''');

    await db.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        type TEXT NOT NULL CHECK (type IN ('income','expense')),
        amount_satang INTEGER NOT NULL CHECK (amount_satang >= 0),
        note TEXT NOT NULL DEFAULT '',
        category_id INTEGER NOT NULL,
        wallet_id INTEGER NOT NULL,
        transaction_at INTEGER NOT NULL,
        scheduled_date TEXT,
        status TEXT NOT NULL DEFAULT 'posted' CHECK (status IN ('posted','scheduled','cancelled')),
        recurring_rule_id INTEGER,
        installment_group_id TEXT,
        installment_index INTEGER,
        installment_total INTEGER,
        is_early_payoff INTEGER NOT NULL DEFAULT 0 CHECK (is_early_payoff IN (0,1)),
        payoff_discount_satang INTEGER NOT NULL DEFAULT 0 CHECK (payoff_discount_satang >= 0),
        reminder_at INTEGER,
        import_batch_id TEXT,
        dedup_hash TEXT,
        deleted_at INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(recurring_rule_id, scheduled_date),
        FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE RESTRICT,
        FOREIGN KEY (wallet_id) REFERENCES wallets(id) ON DELETE RESTRICT,
        FOREIGN KEY (recurring_rule_id) REFERENCES recurring_rules(id) ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE transaction_tags (
        transaction_id INTEGER NOT NULL,
        tag_id INTEGER NOT NULL,
        PRIMARY KEY (transaction_id, tag_id),
        FOREIGN KEY (transaction_id) REFERENCES transactions(id) ON DELETE CASCADE,
        FOREIGN KEY (tag_id) REFERENCES tags(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE filter_presets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        query_text TEXT NOT NULL DEFAULT '',
        type_filter TEXT NOT NULL DEFAULT 'all' CHECK (type_filter IN ('all','income','expense')),
        wallet_ids_json TEXT NOT NULL DEFAULT '[]',
        category_ids_json TEXT NOT NULL DEFAULT '[]',
        tag_ids_json TEXT NOT NULL DEFAULT '[]',
        tag_logic TEXT NOT NULL DEFAULT 'OR' CHECK (tag_logic IN ('AND','OR')),
        recurrence_filter TEXT NOT NULL DEFAULT 'all' CHECK (recurrence_filter IN ('all','recurring','installment','single')),
        date_scope TEXT NOT NULL DEFAULT 'month' CHECK (date_scope IN ('all','week','month','year','custom')),
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE budgets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        scope_type TEXT NOT NULL CHECK (scope_type IN ('overall','category','tag')),
        scope_id INTEGER,
        limit_satang INTEGER NOT NULL CHECK (limit_satang > 0),
        cycle_type TEXT NOT NULL CHECK (cycle_type IN ('monthly','custom')),
        start_date INTEGER,
        end_date INTEGER,
        is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
        deleted_at INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS auto_rules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        match_keyword TEXT NOT NULL,
        target_type TEXT NOT NULL DEFAULT 'all' CHECK (target_type IN ('all','income','expense')),
        category_id INTEGER,
        tag_ids_json TEXT NOT NULL DEFAULT '[]',
        priority INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
        created_at INTEGER NOT NULL,
        FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS import_batches (
        id TEXT PRIMARY KEY,
        label TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        imported_count INTEGER NOT NULL DEFAULT 0,
        skipped_dup_count INTEGER NOT NULL DEFAULT 0,
        is_rolled_back INTEGER NOT NULL DEFAULT 0 CHECK (is_rolled_back IN (0,1))
      )
    ''');

    await db.execute('''
      CREATE TABLE app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    // Indexes for fast filtering, aggregation, and junction lookups
    await db.execute(
      'CREATE INDEX idx_tx_date ON transactions (transaction_at DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_tx_status_date ON transactions (status, transaction_at DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_tx_category ON transactions (category_id)',
    );
    await db.execute(
      'CREATE INDEX idx_tx_wallet ON transactions (wallet_id)',
    );
    await db.execute(
      'CREATE INDEX idx_tx_installment_group ON transactions (installment_group_id)',
    );
    await db.execute(
      'CREATE INDEX idx_tx_recurring_rule ON transactions (recurring_rule_id)',
    );
    await db.execute(
      'CREATE INDEX idx_tt_tx ON transaction_tags (transaction_id)',
    );
    await db.execute(
      'CREATE INDEX idx_tt_tag ON transaction_tags (tag_id)',
    );
    await db.execute(
      'CREATE INDEX idx_cat_type_order ON categories (type, sort_order)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_deleted_at ON transactions (deleted_at)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_dedup_hash ON transactions (dedup_hash)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_import_batch ON transactions (import_batch_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_budget_deleted_at ON budgets (deleted_at)',
    );
  }

  /// Safe v4 schema migration adding soft-delete trash, import batches, dedup hash, and auto-rules.
  static Future<void> migrateToV4(DatabaseExecutor db) async {
    Future<void> addColumnIfMissing(String table, String column, String def) async {
      final info = await db.rawQuery('PRAGMA table_info($table)');
      final exists = info.any((r) => r['name'] == column);
      if (!exists) {
        await db.execute('ALTER TABLE $table ADD COLUMN $column $def');
      }
    }

    await addColumnIfMissing('transactions', 'import_batch_id', 'TEXT');
    await addColumnIfMissing('transactions', 'dedup_hash', 'TEXT');
    await addColumnIfMissing('transactions', 'deleted_at', 'INTEGER');
    await addColumnIfMissing('budgets', 'deleted_at', 'INTEGER');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS auto_rules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        match_keyword TEXT NOT NULL,
        target_type TEXT NOT NULL DEFAULT 'all' CHECK (target_type IN ('all','income','expense')),
        category_id INTEGER,
        tag_ids_json TEXT NOT NULL DEFAULT '[]',
        priority INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0,1)),
        created_at INTEGER NOT NULL,
        FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS import_batches (
        id TEXT PRIMARY KEY,
        label TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        imported_count INTEGER NOT NULL DEFAULT 0,
        skipped_dup_count INTEGER NOT NULL DEFAULT 0,
        is_rolled_back INTEGER NOT NULL DEFAULT 0 CHECK (is_rolled_back IN (0,1))
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_deleted_at ON transactions (deleted_at)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_dedup_hash ON transactions (dedup_hash)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tx_import_batch ON transactions (import_batch_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_budget_deleted_at ON budgets (deleted_at)',
    );
  }

  static const List<(String, int, String)> defaultExpenseCategories = [
    ('อาหาร', 0xFF14B8A6, 'food'),
    ('เครื่องดื่ม', 0xFF06B6D4, 'coffee'),
    ('ขนม', 0xFFF59E0B, 'bakery'),
    ('เดินทาง', 0xFFEAB308, 'train'),
    ('ฝากเงิน/ออมเงิน', 0xFF64748B, 'savings'),
    ('บิล/ค่าสาธารณูปโภค', 0xFF0D9488, 'utilities'),
    ('ที่พัก/บ้าน', 0xFFA16207, 'home'),
    ('ความบันเทิง', 0xFFEA580C, 'theater'),
    ('รถ/น้ำมัน', 0xFF2563EB, 'car'),
    ('ท่องเที่ยว', 0xFFE11D48, 'travel'),
    ('ครอบครัว/ส่วนตัว', 0xFF0EA5E9, 'person'),
    ('ซื้อสินค้า/ช้อปปิ้ง', 0xFFC026D3, 'shopping'),
    ('การดูแลสุขภาพ', 0xFFEF4444, 'health'),
    ('การศึกษา', 0xFF3B82F6, 'education'),
    ('สินค้าทั่วไป', 0xFFF97316, 'grocery'),
    ('ของขวัญ', 0xFF16A34A, 'gift'),
    ('กีฬา & งานอดิเรก', 0xFF10B981, 'sports'),
    ('ความสวยงาม', 0xFF9333EA, 'flower'),
    ('สัตว์เลี้ยง', 0xFF92400E, 'pet'),
    ('ทำงาน', 0xFF475569, 'salary'),
    ('ค่าสมาชิก/แอป', 0xFF6366F1, 'subscription'),
    ('ประกัน/ภาษี', 0xFF1D4ED8, 'shield'),
    ('อื่นๆ', 0xFF475569, 'other'),
  ];

  static const List<(String, int, String)> defaultIncomeCategories = [
    ('เงินเดือน', 0xFF16A34A, 'salary'),
    ('ฟรีแลนซ์', 0xFF0D9488, 'freelance'),
    ('โบนัส', 0xFF65A30D, 'bonus'),
    ('ลงทุน/ปันผล', 0xFF2563EB, 'invest'),
    ('ขายของ', 0xFF10B981, 'store'),
    ('เงินคืน/ของขวัญ', 0xFFD97706, 'refund'),
    ('รายรับอื่นๆ', 0xFF475569, 'other'),
  ];

  /// Safely merges v1 default category names into their v2 counterparts so users
  /// who upgraded from v1 don't see near-duplicate rows (e.g. เครื่องดื่ม/คาเฟ่ vs เครื่องดื่ม).
  /// Updates transactions, recurring_rules, and budgets atomically without deleting any user data.
  static Future<int> mergeLegacyRenamedDefaultCategories(Database db) async {
    const legacyToNew = <String, String>{
      'เครื่องดื่ม/คาเฟ่': 'เครื่องดื่ม',
      'ที่พัก/บิลบ้าน': 'ที่พัก/บ้าน',
      'น้ำมัน/รถ': 'รถ/น้ำมัน',
      'ช้อปปิ้ง': 'ซื้อสินค้า/ช้อปปิ้ง',
      'สุขภาพ': 'การดูแลสุขภาพ',
      'บันเทิง/สมาชิก': 'ความบันเทิง',
    };

    var mergedCount = 0;
    await db.transaction((txn) async {
      for (final entry in legacyToNew.entries) {
        final oldRows = await txn.query(
          'categories',
          where: "type = 'expense' AND name = ?",
          whereArgs: [entry.key],
          limit: 1,
        );
        final newRows = await txn.query(
          'categories',
          where: "type = 'expense' AND name = ?",
          whereArgs: [entry.value],
          limit: 1,
        );
        if (oldRows.isEmpty || newRows.isEmpty) continue;

        final oldId = oldRows.first['id'] as int;
        final newId = newRows.first['id'] as int;
        if (oldId == newId) continue;

        await txn.update(
          'transactions',
          {'category_id': newId},
          where: 'category_id = ?',
          whereArgs: [oldId],
        );
        await txn.update(
          'recurring_rules',
          {'category_id': newId},
          where: 'category_id = ?',
          whereArgs: [oldId],
        );
        await txn.update(
          'budgets',
          {'scope_id': newId},
          where: "scope_type = 'category' AND scope_id = ?",
          whereArgs: [oldId],
        );
        await txn.delete('categories', where: 'id = ?', whereArgs: [oldId]);
        mergedCount++;
      }
    });
    return mergedCount;
  }

  /// Inserts missing default categories safely without touching or duplicating existing user rows.
  static Future<int> seedMissingDefaultCategories(DatabaseExecutor db) async {
    final existingRows = await db.query('categories', columns: ['name', 'type']);
    final existingKeys = existingRows
        .map((r) => '${r['type']}:${(r['name'] as String).toLowerCase()}')
        .toSet();
    final maxOrderRows = await db.rawQuery(
      'SELECT type, COALESCE(MAX(sort_order), -1) AS max_order FROM categories GROUP BY type',
    );
    var nextExpenseOrder = 0;
    var nextIncomeOrder = 0;
    for (final row in maxOrderRows) {
      final maxOrder = (row['max_order'] as int?) ?? -1;
      if (row['type'] == 'expense') nextExpenseOrder = maxOrder + 1;
      if (row['type'] == 'income') nextIncomeOrder = maxOrder + 1;
    }

    var inserted = 0;
    for (final c in defaultExpenseCategories) {
      final key = 'expense:${c.$1.toLowerCase()}';
      if (existingKeys.contains(key)) continue;
      await db.insert('categories', {
        'name': c.$1,
        'type': 'expense',
        'color': c.$2,
        'icon': c.$3,
        'sort_order': nextExpenseOrder++,
      });
      existingKeys.add(key);
      inserted++;
    }
    for (final c in defaultIncomeCategories) {
      final key = 'income:${c.$1.toLowerCase()}';
      if (existingKeys.contains(key)) continue;
      await db.insert('categories', {
        'name': c.$1,
        'type': 'income',
        'color': c.$2,
        'icon': c.$3,
        'sort_order': nextIncomeOrder++,
      });
      existingKeys.add(key);
      inserted++;
    }
    return inserted;
  }

  /// Inserts practical Thai default wallets, categories, tags, and app settings.
  static Future<void> seedDefaults(DatabaseExecutor db) async {
    final now = DateTime.now().millisecondsSinceEpoch;

    final wallets = [
      ('เงินสด', 'cash', 0, 0xFF16A34A, 'cash'),
      ('บัญชีธนาคาร', 'bank', 0, 0xFF2563EB, 'bank'),
      ('อีวอลเล็ต', 'ewallet', 0, 0xFF0EA5E9, 'ewallet'),
      ('บัตรเครดิต', 'credit', 0, 0xFF9333EA, 'credit'),
    ];
    for (final w in wallets) {
      await db.insert('wallets', {
        'name': w.$1,
        'wallet_type': w.$2,
        'initial_balance_satang': w.$3,
        'color': w.$4,
        'icon': w.$5,
        'is_archived': 0,
        'created_at': now,
      });
    }

    for (var i = 0; i < defaultExpenseCategories.length; i++) {
      final c = defaultExpenseCategories[i];
      await db.insert('categories', {
        'name': c.$1,
        'type': 'expense',
        'color': c.$2,
        'icon': c.$3,
        'sort_order': i,
      });
    }

    for (var i = 0; i < defaultIncomeCategories.length; i++) {
      final c = defaultIncomeCategories[i];
      await db.insert('categories', {
        'name': c.$1,
        'type': 'income',
        'color': c.$2,
        'icon': c.$3,
        'sort_order': i,
      });
    }

    final tags = [
      ('ทำงาน', 0xFF2563EB),
      ('จำเป็น', 0xFF16A34A),
      ('ส่วนตัว', 0xFF9333EA),
      ('ครอบครัว', 0xFFE11D48),
      ('รถ', 0xFFEA580C),
      ('ซ่อมบำรุง', 0xFFD97706),
    ];
    for (final t in tags) {
      await db.insert(
        'tags',
        {'name': t.$1, 'color': t.$2},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    final defaultSettings = {
      'currency_symbol': '฿',
      'theme_mode': 'dark',
      'week_start_day': '1', // 1 = Monday, 7 = Sunday
      'month_start_day': '1', // 1..28
      'default_reminder_time': '09:00',
    };
    for (final entry in defaultSettings.entries) {
      await db.insert(
        'app_settings',
        {'key': entry.key, 'value': entry.value},
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
  }

  // ==================== Settings ====================

  Future<Map<String, String>> getAllSettings() async {
    final db = await database;
    final rows = await db.query('app_settings');
    return {
      for (final row in rows) row['key'] as String: row['value'] as String,
    };
  }

  Future<void> setSetting(String key, String value) async {
    final db = await database;
    await db.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ==================== Wallets ====================

  Future<List<Wallet>> getWallets({bool includeArchived = false}) async {
    final db = await database;
    final rows = await db.query(
      'wallets',
      where: includeArchived ? null : 'is_archived = 0',
      orderBy: 'is_archived ASC, id ASC',
    );
    return rows.map(Wallet.fromMap).toList();
  }

  Future<int> insertWallet(Wallet wallet) async {
    final db = await database;
    return db.insert('wallets', wallet.toMap());
  }

  Future<void> updateWallet(Wallet wallet) async {
    final db = await database;
    await db.update(
      'wallets',
      wallet.toMap(),
      where: 'id = ?',
      whereArgs: [wallet.id],
    );
  }

  /// Returns current posted balance per wallet id: initial + income - expense.
  /// Strictly ignores scheduled and cancelled transactions.
  Future<Map<int, int>> getWalletBalancesSatang() async {
    final db = await database;
    final wallets = await getWallets(includeArchived: true);
    final balances = <int, int>{
      for (final w in wallets)
        if (w.id != null) w.id!: w.initialBalanceSatang,
    };

    final rows = await db.rawQuery('''
      SELECT wallet_id,
             COALESCE(SUM(CASE WHEN type = 'income' THEN amount_satang ELSE -amount_satang END), 0) AS delta_satang
      FROM transactions
      WHERE status = 'posted' AND deleted_at IS NULL
      GROUP BY wallet_id
    ''');

    for (final row in rows) {
      final walletId = row['wallet_id'] as int;
      final delta = (row['delta_satang'] as int?) ?? 0;
      balances[walletId] = (balances[walletId] ?? 0) + delta;
    }
    return balances;
  }

  // ==================== Categories ====================

  Future<List<CategoryModel>> getCategories({TransactionType? type}) async {
    final db = await database;
    final rows = await db.query(
      'categories',
      where: type != null ? 'type = ?' : null,
      whereArgs: type != null ? [type.dbValue] : null,
      orderBy: 'type ASC, sort_order ASC, id ASC',
    );
    return rows.map(CategoryModel.fromMap).toList();
  }

  Future<int> insertCategory(CategoryModel category) async {
    final db = await database;
    return db.insert('categories', category.toMap());
  }

  Future<void> updateCategory(CategoryModel category) async {
    final db = await database;
    await db.update(
      'categories',
      category.toMap(),
      where: 'id = ?',
      whereArgs: [category.id],
    );
  }

  Future<void> reorderCategories(List<CategoryModel> ordered) async {
    final db = await database;
    await db.transaction((txn) async {
      for (var i = 0; i < ordered.length; i++) {
        final cat = ordered[i];
        if (cat.id == null) continue;
        await txn.update(
          'categories',
          {'sort_order': i},
          where: 'id = ?',
          whereArgs: [cat.id],
        );
      }
    });
  }

  Future<bool> deleteCategoryIfUnused(int categoryId) async {
    final db = await database;
    final txCount = Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM transactions WHERE category_id = ?',
            [categoryId],
          ),
        ) ??
        0;
    final ruleCount = Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM recurring_rules WHERE category_id = ?',
            [categoryId],
          ),
        ) ??
        0;
    if (txCount > 0 || ruleCount > 0) return false;
    await db.delete('categories', where: 'id = ?', whereArgs: [categoryId]);
    return true;
  }

  // ==================== Tags ====================

  Future<List<TagModel>> getTags() async {
    final db = await database;
    final rows = await db.query('tags', orderBy: 'name COLLATE NOCASE ASC');
    return rows.map(TagModel.fromMap).toList();
  }

  Future<int> insertTag(TagModel tag) async {
    final db = await database;
    final normalized = normalizeTagName(tag.name);
    final existing = await db.query(
      'tags',
      where: 'name = ?',
      whereArgs: [normalized],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      return existing.first['id'] as int;
    }
    return db.insert('tags', {'name': normalized, 'color': tag.color});
  }

  Future<void> updateTag(TagModel tag) async {
    final db = await database;
    await db.update(
      'tags',
      {'name': normalizeTagName(tag.name), 'color': tag.color},
      where: 'id = ?',
      whereArgs: [tag.id],
    );
  }

  Future<void> deleteTag(int tagId) async {
    final db = await database;
    await db.delete('tags', where: 'id = ?', whereArgs: [tagId]);
  }

  /// Atomically merges [sourceTagId] into [targetTagId] across transactions & budgets,
  /// deduplicating existing transaction_tags pairs.
  Future<void> mergeTags({
    required int sourceTagId,
    required int targetTagId,
  }) async {
    if (sourceTagId == targetTagId) return;
    final db = await database;
    await db.transaction((txn) async {
      await txn.rawInsert('''
        INSERT OR IGNORE INTO transaction_tags (transaction_id, tag_id)
        SELECT transaction_id, ? FROM transaction_tags WHERE tag_id = ?
      ''', [targetTagId, sourceTagId]);

      await txn.update(
        'budgets',
        {'scope_id': targetTagId},
        where: 'scope_type = ? AND scope_id = ?',
        whereArgs: ['tag', sourceTagId],
      );

      await txn.delete('tags', where: 'id = ?', whereArgs: [sourceTagId]);
    });
  }

  static String normalizeTagName(String raw) {
    final trimmed = raw.trim();
    return trimmed.startsWith('#') ? trimmed.substring(1).trim() : trimmed;
  }

  // ==================== Filter Presets ====================

  Future<List<FilterPreset>> getFilterPresets() async {
    final db = await database;
    final rows = await db.query(
      'filter_presets',
      orderBy: 'sort_order ASC, id ASC',
    );
    return rows.map(FilterPreset.fromMap).toList();
  }

  Future<int> insertFilterPreset(FilterPreset preset) async {
    final db = await database;
    return db.insert('filter_presets', preset.toMap());
  }

  Future<void> updateFilterPreset(FilterPreset preset) async {
    final db = await database;
    await db.update(
      'filter_presets',
      preset.toMap(),
      where: 'id = ?',
      whereArgs: [preset.id],
    );
  }

  Future<void> deleteFilterPreset(int id) async {
    final db = await database;
    await db.delete('filter_presets', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> reorderFilterPresets(List<FilterPreset> ordered) async {
    final db = await database;
    await db.transaction((txn) async {
      for (var i = 0; i < ordered.length; i++) {
        final preset = ordered[i];
        if (preset.id == null) continue;
        await txn.update(
          'filter_presets',
          {'sort_order': i},
          where: 'id = ?',
          whereArgs: [preset.id],
        );
      }
    });
  }

  // ==================== Recurring Rules ====================

  Future<List<RecurringRule>> getActiveRecurringRules() async {
    final db = await database;
    final rows = await db.query(
      'recurring_rules',
      where: 'is_active = 1',
      orderBy: 'id ASC',
    );
    return rows.map(RecurringRule.fromMap).toList();
  }

  Future<RecurringRule?> getRecurringRuleById(int id) async {
    final db = await database;
    final rows = await db.query(
      'recurring_rules',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return RecurringRule.fromMap(rows.first);
  }

  Future<int> insertRecurringRule(RecurringRule rule) async {
    final db = await database;
    return db.insert('recurring_rules', rule.toMap());
  }

  Future<List<RecurringRule>> getAllRecurringRules({
    bool includeInstallments = false,
  }) async {
    final db = await database;
    final rows = await db.query(
      'recurring_rules',
      where: includeInstallments ? null : 'is_installment = 0',
      orderBy: 'is_active DESC, id DESC',
    );
    return rows.map(RecurringRule.fromMap).toList();
  }

  Future<List<RecurringRuleSummary>> getRecurringRuleSummaries({
    bool includeInstallments = false,
  }) async {
    final db = await database;
    final rules = await getAllRecurringRules(
      includeInstallments: includeInstallments,
    );
    if (rules.isEmpty) return const [];

    final categories = await getCategories();
    final wallets = await getWallets(includeArchived: true);
    final catMap = {for (final c in categories) c.id!: c};
    final walletMap = {for (final w in wallets) w.id!: w};

    final summaries = <RecurringRuleSummary>[];
    for (final rule in rules) {
      final ruleId = rule.id;
      if (ruleId == null) continue;

      final statsRows = await db.rawQuery('''
        SELECT
          COALESCE(SUM(CASE WHEN status = 'posted' THEN 1 ELSE 0 END), 0) AS posted_cnt,
          COALESCE(SUM(CASE WHEN status = 'scheduled' THEN 1 ELSE 0 END), 0) AS scheduled_cnt,
          MIN(CASE WHEN status = 'scheduled' THEN transaction_at ELSE NULL END) AS next_at
        FROM transactions
        WHERE recurring_rule_id = ? AND deleted_at IS NULL
      ''', [ruleId]);

      final stats = statsRows.first;
      final tagRows = await db.rawQuery('''
        SELECT DISTINCT tt.tag_id
        FROM transaction_tags tt
        INNER JOIN transactions t ON t.id = tt.transaction_id
        WHERE t.recurring_rule_id = ? AND t.deleted_at IS NULL
      ''', [ruleId]);

      final cat = catMap[rule.categoryId];
      final wallet = walletMap[rule.walletId];

      summaries.add(
        RecurringRuleSummary(
          rule: rule,
          categoryName: cat?.name ?? '-',
          categoryColor: cat?.color ?? 0xFF6366F1,
          categoryIcon: cat?.icon ?? 'category',
          walletName: wallet?.name ?? '-',
          postedCount: (stats['posted_cnt'] as int?) ?? 0,
          scheduledCount: (stats['scheduled_cnt'] as int?) ?? 0,
          nextScheduledAt: stats['next_at'] as int?,
          tagIds: tagRows.map((r) => r['tag_id'] as int).toList(),
        ),
      );
    }
    return summaries;
  }

  Future<void> setRecurringRuleActive(int ruleId, bool isActive) async {
    final db = await database;
    await db.update(
      'recurring_rules',
      {'is_active': isActive ? 1 : 0},
      where: 'id = ?',
      whereArgs: [ruleId],
    );
  }

  /// Atomically updates a recurring rule and optionally syncs all remaining
  /// future `scheduled` rows of that rule (without modifying historical `posted` rows).
  /// If interval type/value changes while [applyToScheduledRows] is true, old future
  /// `scheduled` rows are cleared so the next sync regenerates clean dates with no ghosts.
  Future<({List<int> updatedIds, List<int> cancelledIds, bool intervalChanged})>
      updateRecurringRuleAndFuture({
    required RecurringRule updatedRule,
    required List<int> tagIds,
    required bool applyToScheduledRows,
  }) async {
    final ruleId = updatedRule.id;
    if (ruleId == null) {
      throw ArgumentError('RecurringRule.id must not be null when updating');
    }
    final db = await database;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final updatedTxIds = <int>[];
    final cancelledIds = <int>[];
    var intervalChanged = false;

    await db.transaction((txn) async {
      final oldRows = await txn.query(
        'recurring_rules',
        columns: ['interval_type', 'interval_value'],
        where: 'id = ?',
        whereArgs: [ruleId],
        limit: 1,
      );
      if (oldRows.isNotEmpty) {
        final oldType = oldRows.first['interval_type'] as String?;
        final oldVal = oldRows.first['interval_value'] as int?;
        intervalChanged = oldType != updatedRule.intervalType.dbValue ||
            oldVal != updatedRule.intervalValue;
      }

      await txn.update(
        'recurring_rules',
        updatedRule.toMap(),
        where: 'id = ?',
        whereArgs: [ruleId],
      );

      if (!applyToScheduledRows) return;

      if (intervalChanged) {
        final rows = await txn.query(
          'transactions',
          columns: ['id'],
          where: "recurring_rule_id = ? AND status = 'scheduled'",
          whereArgs: [ruleId],
        );
        cancelledIds.addAll(rows.map((r) => r['id'] as int));
        await txn.delete(
          'transactions',
          where: "recurring_rule_id = ? AND status = 'scheduled'",
          whereArgs: [ruleId],
        );
        return;
      }

      final scheduledRows = await txn.query(
        'transactions',
        columns: ['id', 'transaction_at'],
        where: "recurring_rule_id = ? AND status = 'scheduled'",
        whereArgs: [ruleId],
        orderBy: 'transaction_at ASC, id ASC',
      );

      for (final row in scheduledRows) {
        final txId = row['id'] as int;
        final txAt = row['transaction_at'] as int;
        final reminderAt = updatedRule.reminderOffsetMinutes != null
            ? txAt - (updatedRule.reminderOffsetMinutes! * 60 * 1000)
            : null;
        await txn.update(
          'transactions',
          {
            'type': updatedRule.type.dbValue,
            'amount_satang': updatedRule.amountSatang,
            'note': updatedRule.note.trim(),
            'category_id': updatedRule.categoryId,
            'wallet_id': updatedRule.walletId,
            'reminder_at': reminderAt,
            'updated_at': nowMs,
          },
          where: 'id = ?',
          whereArgs: [txId],
        );
        await txn.delete(
          'transaction_tags',
          where: 'transaction_id = ?',
          whereArgs: [txId],
        );
        for (final tagId in tagIds.toSet()) {
          await txn.insert(
            'transaction_tags',
            {'transaction_id': txId, 'tag_id': tagId},
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        updatedTxIds.add(txId);
      }
    });

    return (
      updatedIds: updatedTxIds,
      cancelledIds: cancelledIds,
      intervalChanged: intervalChanged,
    );
  }

  /// Deletes all remaining `scheduled` future transactions of a rule in one atomic operation.
  /// Returns deleted transaction IDs so caller can cancel their local notifications.
  Future<List<int>> deleteFutureTransactionsForRule(
    int ruleId, {
    bool deactivateRule = true,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'transactions',
        columns: ['id'],
        where: "recurring_rule_id = ? AND status = 'scheduled'",
        whereArgs: [ruleId],
      );
      final ids = rows.map((r) => r['id'] as int).toList(growable: false);
      if (ids.isNotEmpty) {
        await txn.delete(
          'transactions',
          where: "recurring_rule_id = ? AND status = 'scheduled'",
          whereArgs: [ruleId],
        );
      }
      if (deactivateRule) {
        await txn.update(
          'recurring_rules',
          {'is_active': 0},
          where: 'id = ?',
          whereArgs: [ruleId],
        );
      }
      return ids;
    });
  }

  /// Deletes a recurring rule and either only its `scheduled` rows or ALL rows (including posted).
  Future<List<int>> deleteRecurringRuleWithTransactions(
    int ruleId, {
    required bool includePosted,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final whereClause = includePosted
          ? 'recurring_rule_id = ?'
          : "recurring_rule_id = ? AND status = 'scheduled'";
      final rows = await txn.query(
        'transactions',
        columns: ['id'],
        where: whereClause,
        whereArgs: [ruleId],
      );
      final ids = rows.map((r) => r['id'] as int).toList(growable: false);
      if (ids.isNotEmpty) {
        await txn.delete(
          'transactions',
          where: whereClause,
          whereArgs: [ruleId],
        );
      }
      await txn.delete('recurring_rules', where: 'id = ?', whereArgs: [ruleId]);
      return ids;
    });
  }

  /// Atomically bulk-deletes multiple transactions by ID (hard delete for permanent purge).
  Future<int> deleteTransactionsByIds(List<int> ids) async {
    if (ids.isEmpty) return 0;
    final db = await database;
    return db.transaction((txn) async {
      var deleted = 0;
      for (var i = 0; i < ids.length; i += 400) {
        final chunk = ids.sublist(i, (i + 400).clamp(0, ids.length));
        final ph = List.filled(chunk.length, '?').join(',');
        deleted += await txn.rawDelete(
          'DELETE FROM transactions WHERE id IN ($ph)',
          chunk,
        );
      }
      return deleted;
    });
  }

  // ==================== Soft Delete Trash (10-day retention) ====================

  Future<void> softDeleteTransaction(int id) async {
    final db = await database;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await db.update(
      'transactions',
      {'deleted_at': nowMs, 'updated_at': nowMs},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> softDeleteTransactionsByIds(List<int> ids) async {
    if (ids.isEmpty) return 0;
    final db = await database;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return db.transaction((txn) async {
      var updated = 0;
      for (var i = 0; i < ids.length; i += 400) {
        final chunk = ids.sublist(i, (i + 400).clamp(0, ids.length));
        final ph = List.filled(chunk.length, '?').join(',');
        updated += await txn.rawUpdate(
          'UPDATE transactions SET deleted_at = ?, updated_at = ? WHERE id IN ($ph) AND deleted_at IS NULL',
          [nowMs, nowMs, ...chunk],
        );
      }
      return updated;
    });
  }

  Future<void> restoreTransaction(int id) async {
    final db = await database;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await db.update(
      'transactions',
      {'deleted_at': null, 'updated_at': nowMs},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> restoreTransactionsByIds(List<int> ids) async {
    if (ids.isEmpty) return;
    final db = await database;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      for (var i = 0; i < ids.length; i += 400) {
        final chunk = ids.sublist(i, (i + 400).clamp(0, ids.length));
        final ph = List.filled(chunk.length, '?').join(',');
        await txn.rawUpdate(
          'UPDATE transactions SET deleted_at = NULL, updated_at = ? WHERE id IN ($ph)',
          [nowMs, ...chunk],
        );
      }
    });
  }

  Future<List<TransactionRecord>> getTrashedTransactions() async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      where: 'deleted_at IS NOT NULL',
      orderBy: 'deleted_at DESC, id DESC',
    );
    return _hydrateTransactions(db, rows);
  }

  Future<void> softDeleteBudget(int id) async {
    final db = await database;
    await db.update(
      'budgets',
      {'deleted_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> restoreBudget(int id) async {
    final db = await database;
    await db.update(
      'budgets',
      {'deleted_at': null},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<BudgetModel>> getTrashedBudgets() async {
    final db = await database;
    final rows = await db.query(
      'budgets',
      where: 'deleted_at IS NOT NULL',
      orderBy: 'deleted_at DESC, id DESC',
    );
    return rows.map(BudgetModel.fromMap).toList();
  }

  /// Permanently purges transactions and budgets whose deleted_at is older than [retentionDays].
  Future<({int transactionsPurged, int budgetsPurged})> purgeExpiredTrash({
    int retentionDays = 10,
    DateTime? nowOverride,
  }) async {
    final db = await database;
    final cutoffMs = (nowOverride ?? DateTime.now())
        .subtract(Duration(days: retentionDays))
        .millisecondsSinceEpoch;
    final txPurged = await db.delete(
      'transactions',
      where: 'deleted_at IS NOT NULL AND deleted_at < ?',
      whereArgs: [cutoffMs],
    );
    final budgetPurged = await db.delete(
      'budgets',
      where: 'deleted_at IS NOT NULL AND deleted_at < ?',
      whereArgs: [cutoffMs],
    );
    return (transactionsPurged: txPurged, budgetsPurged: budgetPurged);
  }

  Future<void> emptyAllTrash() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('transactions', where: 'deleted_at IS NOT NULL');
      await txn.delete('budgets', where: 'deleted_at IS NOT NULL');
    });
  }

  // ==================== Auto-Rules & Import Batches ====================

  Future<List<AutoRule>> getAutoRules({bool activeOnly = false}) async {
    final db = await database;
    final rows = await db.query(
      'auto_rules',
      where: activeOnly ? 'is_active = 1' : null,
      orderBy: 'priority DESC, id ASC',
    );
    return rows.map(AutoRule.fromMap).toList();
  }

  Future<int> insertAutoRule(AutoRule rule) async {
    final db = await database;
    return db.insert('auto_rules', rule.toMap());
  }

  Future<void> updateAutoRule(AutoRule rule) async {
    final db = await database;
    await db.update(
      'auto_rules',
      rule.toMap(),
      where: 'id = ?',
      whereArgs: [rule.id],
    );
  }

  Future<void> deleteAutoRule(int id) async {
    final db = await database;
    await db.delete('auto_rules', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<ImportBatch>> getImportBatches({int limit = 20}) async {
    final db = await database;
    final rows = await db.query(
      'import_batches',
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(ImportBatch.fromMap).toList();
  }

  Future<Set<String>> getExistingDedupHashes() async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT dedup_hash FROM transactions WHERE dedup_hash IS NOT NULL AND deleted_at IS NULL',
    );
    return rows
        .map((r) => r['dedup_hash'] as String?)
        .whereType<String>()
        .toSet();
  }

  /// Atomically rolls back an entire import batch by removing all its transactions
  /// and marking the batch as rolled back. Returns deleted transaction IDs for notification cleanup.
  Future<List<int>> rollbackImportBatch(String batchId) async {
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'transactions',
        columns: ['id'],
        where: 'import_batch_id = ?',
        whereArgs: [batchId],
      );
      final ids = rows.map((r) => r['id'] as int).toList(growable: false);
      if (ids.isNotEmpty) {
        await txn.delete(
          'transactions',
          where: 'import_batch_id = ?',
          whereArgs: [batchId],
        );
      }
      await txn.update(
        'import_batches',
        {'is_rolled_back': 1},
        where: 'id = ?',
        whereArgs: [batchId],
      );
      return ids;
    });
  }

  // ==================== Transactions & Queries ====================

  Future<int> insertTransactionWithTags(
    TransactionRecord record,
    List<int> tagIds,
  ) async {
    final db = await database;
    return db.transaction((txn) async {
      final id = await txn.insert('transactions', record.toMap());
      for (final tagId in tagIds.toSet()) {
        await txn.insert(
          'transaction_tags',
          {'transaction_id': id, 'tag_id': tagId},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      return id;
    });
  }

  Future<void> updateTransactionWithTags(
    TransactionRecord record,
    List<int> tagIds,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update(
        'transactions',
        record.toMap(),
        where: 'id = ?',
        whereArgs: [record.id],
      );
      await txn.delete(
        'transaction_tags',
        where: 'transaction_id = ?',
        whereArgs: [record.id],
      );
      for (final tagId in tagIds.toSet()) {
        await txn.insert(
          'transaction_tags',
          {'transaction_id': record.id, 'tag_id': tagId},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  Future<void> updateTransactionStatus(
    int id,
    TransactionStatus status,
  ) async {
    final db = await database;
    await db.update(
      'transactions',
      {
        'status': status.dbValue,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteTransaction(int id) async {
    final db = await database;
    await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
  }

  Future<TransactionRecord?> getTransactionById(
    int id, {
    bool includeDeleted = false,
  }) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      where: includeDeleted ? 'id = ?' : 'id = ? AND deleted_at IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final hydrated = await _hydrateTransactions(db, rows);
    return hydrated.first;
  }

  /// Builds dynamic SQL WHERE clause for [TransactionFilter].
  /// Always excludes cancelled records unless [includeCancelled] is explicitly true.
  static ({String whereSql, List<Object?> args}) buildFilterWhere(
    TransactionFilter filter,
  ) {
    final clauses = <String>['t.deleted_at IS NULL'];
    final args = <Object?>[];

    if (!filter.includeCancelled) {
      clauses.add("t.status != 'cancelled'");
    }

    if (filter.startAt != null) {
      clauses.add('t.transaction_at >= ?');
      args.add(filter.startAt);
    }
    if (filter.endAt != null) {
      clauses.add('t.transaction_at <= ?');
      args.add(filter.endAt);
    }

    if (filter.feedTabMode != null && filter.todayCutoffMs != null) {
      if (filter.feedTabMode == FeedTabMode.upToToday) {
        clauses.add("t.transaction_at <= ? AND t.status != 'scheduled'");
        args.add(filter.todayCutoffMs);
      } else {
        clauses.add("(t.transaction_at > ? OR t.status = 'scheduled')");
        args.add(filter.todayCutoffMs);
      }
    }

    if (filter.typeFilter != null) {
      clauses.add('t.type = ?');
      args.add(filter.typeFilter!.dbValue);
    }

    final q = filter.queryText.trim();
    if (q.isNotEmpty) {
      clauses.add('t.note LIKE ?');
      args.add('%$q%');
    }

    if (filter.walletIds.isNotEmpty) {
      final ph = List.filled(filter.walletIds.length, '?').join(',');
      clauses.add('t.wallet_id IN ($ph)');
      args.addAll(filter.walletIds);
    }

    if (filter.categoryIds.isNotEmpty) {
      final ph = List.filled(filter.categoryIds.length, '?').join(',');
      clauses.add('t.category_id IN ($ph)');
      args.addAll(filter.categoryIds);
    }

    switch (filter.recurrenceFilter) {
      case RecurrenceFilter.all:
        break;
      case RecurrenceFilter.recurring:
        clauses.add(
          't.recurring_rule_id IS NOT NULL AND t.installment_group_id IS NULL',
        );
        break;
      case RecurrenceFilter.installment:
        clauses.add('t.installment_group_id IS NOT NULL');
        break;
      case RecurrenceFilter.single:
        clauses.add(
          't.recurring_rule_id IS NULL AND t.installment_group_id IS NULL',
        );
        break;
    }

    if (filter.tagIds.isNotEmpty) {
      final uniqueTagIds = filter.tagIds.toSet().toList();
      final ph = List.filled(uniqueTagIds.length, '?').join(',');
      if (filter.tagLogic == TagFilterLogic.and && uniqueTagIds.length > 1) {
        // AND mode: transaction MUST contain ALL selected tags.
        clauses.add('''
          t.id IN (
            SELECT tt.transaction_id
            FROM transaction_tags tt
            WHERE tt.tag_id IN ($ph)
            GROUP BY tt.transaction_id
            HAVING COUNT(DISTINCT tt.tag_id) = ?
          )
        ''');
        args.addAll(uniqueTagIds);
        args.add(uniqueTagIds.length);
      } else {
        // OR mode (or single tag): transaction contains ANY selected tag.
        clauses.add('''
          EXISTS (
            SELECT 1
            FROM transaction_tags tt
            WHERE tt.transaction_id = t.id
              AND tt.tag_id IN ($ph)
          )
        ''');
        args.addAll(uniqueTagIds);
      }
    }

    return (
      whereSql: clauses.isEmpty ? '1 = 1' : clauses.join(' AND '),
      args: args,
    );
  }

  Future<List<TransactionRecord>> queryTransactions(
    TransactionFilter filter, {
    int? limit,
    bool ascending = false,
  }) async {
    final db = await database;
    final built = buildFilterWhere(filter);
    final limitSql = limit != null ? 'LIMIT $limit' : '';
    final orderDir = ascending ? 'ASC' : 'DESC';
    final rows = await db.rawQuery(
      '''
      SELECT t.*
      FROM transactions t
      WHERE ${built.whereSql}
      ORDER BY t.transaction_at $orderDir, t.id $orderDir
      $limitSql
      ''',
      built.args,
    );
    return _hydrateTransactions(db, rows);
  }

  /// Computes exact integer cashflow summary for the given filter (cancelled always excluded).
  Future<CashflowSummary> queryCashflowSummary(TransactionFilter filter) async {
    final db = await database;
    final sanitized = filter.copyWith(includeCancelled: false);
    final built = buildFilterWhere(sanitized);
    final rows = await db.rawQuery(
      '''
      SELECT
        COALESCE(SUM(CASE WHEN t.type = 'income' THEN t.amount_satang ELSE 0 END), 0) AS income_satang,
        COALESCE(SUM(CASE WHEN t.type = 'expense' THEN t.amount_satang ELSE 0 END), 0) AS expense_satang,
        COUNT(DISTINCT t.id) AS tx_count
      FROM transactions t
      WHERE ${built.whereSql}
      ''',
      built.args,
    );
    final row = rows.first;
    return CashflowSummary(
      incomeSatang: (row['income_satang'] as int?) ?? 0,
      expenseSatang: (row['expense_satang'] as int?) ?? 0,
      transactionCount: (row['tx_count'] as int?) ?? 0,
    );
  }

  Future<List<TransactionRecord>> getTransactionsByInstallmentGroup(
    String groupId,
  ) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      where: 'installment_group_id = ? AND deleted_at IS NULL',
      whereArgs: [groupId],
      orderBy: 'is_early_payoff ASC, COALESCE(installment_index, 999999) ASC, transaction_at ASC, id ASC',
    );
    return _hydrateTransactions(db, rows);
  }

  Future<List<String>> getAllInstallmentGroupIds() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT installment_group_id, MIN(transaction_at) AS first_at
      FROM transactions
      WHERE installment_group_id IS NOT NULL AND deleted_at IS NULL
      GROUP BY installment_group_id
      ORDER BY first_at DESC
    ''');
    return rows.map((r) => r['installment_group_id'] as String).toList();
  }

  Future<List<TransactionRecord>> getScheduledTransactionsDue(int nowMs) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      where: "status = 'scheduled' AND transaction_at <= ? AND deleted_at IS NULL",
      whereArgs: [nowMs],
      orderBy: 'transaction_at ASC',
    );
    return _hydrateTransactions(db, rows);
  }

  Future<List<TransactionRecord>> getUpcomingScheduledWithReminders(
    int nowMs,
  ) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      where:
          "status = 'scheduled' AND reminder_at IS NOT NULL AND reminder_at > ? AND deleted_at IS NULL",
      whereArgs: [nowMs],
      orderBy: 'reminder_at ASC',
    );
    return _hydrateTransactions(db, rows);
  }

  /// Promotes all scheduled transactions with transaction_at <= [nowMs] to posted.
  Future<int> autoPostDueTransactions(int nowMs) async {
    final db = await database;
    return db.update(
      'transactions',
      {'status': 'posted', 'updated_at': nowMs},
      where: "status = 'scheduled' AND transaction_at <= ? AND deleted_at IS NULL",
      whereArgs: [nowMs],
    );
  }

  // ==================== Budgets ====================

  Future<List<BudgetModel>> getBudgets({bool activeOnly = false}) async {
    final db = await database;
    final rows = await db.query(
      'budgets',
      where: activeOnly
          ? 'is_active = 1 AND deleted_at IS NULL'
          : 'deleted_at IS NULL',
      orderBy: "CASE scope_type WHEN 'overall' THEN 0 WHEN 'category' THEN 1 ELSE 2 END, id ASC",
    );
    return rows.map(BudgetModel.fromMap).toList();
  }

  Future<int> insertBudget(BudgetModel budget) async {
    final db = await database;
    return db.insert('budgets', budget.toMap());
  }

  Future<void> updateBudget(BudgetModel budget) async {
    final db = await database;
    await db.update(
      'budgets',
      budget.toMap(),
      where: 'id = ?',
      whereArgs: [budget.id],
    );
  }

  Future<void> deleteBudget(int id) async {
    final db = await database;
    await db.delete('budgets', where: 'id = ?', whereArgs: [id]);
  }

  Future<({int postedSatang, int scheduledSatang})> queryBudgetUsage({
    required BudgetModel budget,
    required int startMs,
    required int endMs,
  }) async {
    final db = await database;
    final args = <Object?>[startMs, endMs];
    final extra = StringBuffer();

    if (budget.scopeType == BudgetScopeType.category && budget.scopeId != null) {
      extra.write(' AND t.category_id = ?');
      args.add(budget.scopeId);
    } else if (budget.scopeType == BudgetScopeType.tag && budget.scopeId != null) {
      extra.write('''
        AND EXISTS (
          SELECT 1 FROM transaction_tags tt
          WHERE tt.transaction_id = t.id AND tt.tag_id = ?
        )
      ''');
      args.add(budget.scopeId);
    }

    final rows = await db.rawQuery('''
      SELECT
        COALESCE(SUM(CASE WHEN t.status = 'posted' THEN t.amount_satang ELSE 0 END), 0) AS posted_satang,
        COALESCE(SUM(CASE WHEN t.status = 'scheduled' THEN t.amount_satang ELSE 0 END), 0) AS scheduled_satang
      FROM transactions t
      WHERE t.type = 'expense'
        AND t.status != 'cancelled'
        AND t.deleted_at IS NULL
        AND t.transaction_at >= ?
        AND t.transaction_at <= ?
        ${extra.toString()}
    ''', args);

    final row = rows.first;
    return (
      postedSatang: (row['posted_satang'] as int?) ?? 0,
      scheduledSatang: (row['scheduled_satang'] as int?) ?? 0,
    );
  }

  // ==================== Hydration ====================

  Future<List<TransactionRecord>> _hydrateTransactions(
    Database db,
    List<Map<String, Object?>> rows,
  ) async {
    if (rows.isEmpty) return const [];

    final categories = await getCategories();
    final wallets = await getWallets(includeArchived: true);
    final tags = await getTags();

    final catMap = {for (final c in categories) c.id!: c};
    final walletMap = {for (final w in wallets) w.id!: w};
    final tagMap = {for (final t in tags) t.id!: t};

    final txIds = rows.map((r) => r['id'] as int).toList();
    final txTags = <int, List<TagModel>>{};

    // SQLite default max bind parameter limit is 999; batch safely in chunks of 400.
    for (var i = 0; i < txIds.length; i += 400) {
      final chunk = txIds.sublist(i, (i + 400).clamp(0, txIds.length));
      final ph = List.filled(chunk.length, '?').join(',');
      final linkRows = await db.rawQuery(
        'SELECT transaction_id, tag_id FROM transaction_tags WHERE transaction_id IN ($ph)',
        chunk,
      );
      for (final lr in linkRows) {
        final txId = lr['transaction_id'] as int;
        final tagId = lr['tag_id'] as int;
        final tag = tagMap[tagId];
        if (tag != null) {
          txTags.putIfAbsent(txId, () => []).add(tag);
        }
      }
    }

    return rows.map((row) {
      final id = row['id'] as int;
      final list = txTags[id] ?? const <TagModel>[];
      if (list.length > 1) {
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      }
      return TransactionRecord.fromMap(
        row,
        category: catMap[row['category_id'] as int],
        wallet: walletMap[row['wallet_id'] as int],
        tags: list,
      );
    }).toList();
  }
}

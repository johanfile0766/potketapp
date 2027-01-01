import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/db_helper.dart';
import '../models/app_icons.dart';
import '../models/auto_rule.dart';
import '../models/bulk_import_models.dart';
import '../models/category.dart';
import '../models/enums.dart';
import '../models/money_utils.dart';
import '../models/tag.dart';

class BulkImportService {
  BulkImportService(this._dbHelper);

  final DbHelper _dbHelper;
  static const _uuid = Uuid();

  static const String sampleTransactionsTemplate = '''
2026-12-29 12:30 | expense | 120.50 | อาหาร | เงินสด | #ข้าวเที่ยง,#ทำงาน | ข้าวมันไก่
2026-12-29 08:15 | expense | 65 | เครื่องดื่ม | อีวอลเล็ต | #ทำงาน | กาแฟเย็น
2026-12-28 18:00 | income | 35000.00 | เงินเดือน | บัญชีธนาคาร | #จำเป็น | เงินเดือนธันวาคม
2026-12-27 10:00, expense, 450.25, รถ/น้ำมัน, บัตรเครดิต, "#รถ,#ซ่อมบำรุง", เปลี่ยนถ่ายน้ำมัน
''';

  static const String sampleWalletsTemplate = '''
เงินสดสำรอง | cash | 2500.00
SCB ออมทรัพย์ | bank | 15000.00
PromptPay Wallet | ewallet | 1200.50
KTC Platinum | credit | 0
''';

  /// Stable deterministic dedup fingerprint: date-minute + type + amount_satang + category + wallet + note.
  static String computeDedupHash({
    required DateTime transactionAt,
    required TransactionType type,
    required int amountSatang,
    String categoryName = '',
    required String walletName,
    required String note,
  }) {
    final dtKey = DateFormat('yyyy-MM-dd HH:mm').format(transactionAt);
    final raw =
        '$dtKey|${type.dbValue}|$amountSatang|${categoryName.trim().toLowerCase()}|${walletName.trim().toLowerCase()}|${note.trim().toLowerCase()}';
    // FNV-1a 64-bit style deterministic hex hash (zero extra package dependency, fast & stable).
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    for (final code in raw.codeUnits) {
      h1 ^= code;
      h1 = (h1 * 0x01000193) & 0xFFFFFFFF;
      h2 ^= (code + (h1 & 0xFF));
      h2 = (h2 * 0x85EBCA6B) & 0xFFFFFFFF;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}_${raw.length}';
  }

  /// Parses multi-line pasted text into validated rows, applies Auto-Rules,
  /// and flags duplicate rows using [computeDedupHash] against DB & current batch.
  Future<BulkParseResult> parseText({
    required String rawText,
    required BulkImportMode mode,
  }) async {
    final existingWallets = await _dbHelper.getWallets(includeArchived: true);
    final existingCategories = await _dbHelper.getCategories();
    final existingTags = await _dbHelper.getTags();
    final activeRules = await _dbHelper.getAutoRules(activeOnly: true);
    final existingHashes = await _dbHelper.getExistingDedupHashes();

    final walletNameSet = existingWallets.map((w) => w.name.toLowerCase()).toSet();
    final categoryKeys = existingCategories
        .map((c) => '${c.type.dbValue}:${c.name.toLowerCase()}')
        .toSet();
    final tagNameSet = existingTags.map((t) => t.name.toLowerCase()).toSet();

    return parseTextWithExisting(
      rawText: rawText,
      mode: mode,
      existingWalletNames: walletNameSet,
      existingCategoryKeys: categoryKeys,
      existingTagNames: tagNameSet,
      existingCategories: existingCategories,
      existingTags: existingTags,
      autoRules: activeRules,
      existingDedupHashes: existingHashes,
    );
  }

  /// Pure parser exposed for deterministic unit testing.
  static BulkParseResult parseTextWithExisting({
    required String rawText,
    required BulkImportMode mode,
    required Set<String> existingWalletNames,
    required Set<String> existingCategoryKeys,
    required Set<String> existingTagNames,
    List<CategoryModel> existingCategories = const [],
    List<TagModel> existingTags = const [],
    List<AutoRule> autoRules = const [],
    Set<String> existingDedupHashes = const {},
  }) {
    final lines = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

    if (mode == BulkImportMode.wallets) {
      final rows = <BulkWalletRow>[];
      for (var i = 0; i < lines.length; i++) {
        final lineNumber = i + 1;
        final rawLine = lines[i].trim();
        if (rawLine.isEmpty) continue;

        final fields = splitFields(rawLine);
        if (_looksLikeHeader(fields, mode)) continue;

        rows.add(
          _parseWalletRow(
            lineNumber: lineNumber,
            rawLine: rawLine,
            fields: fields,
            existingWalletNames: existingWalletNames,
          ),
        );
      }
      return BulkParseResult(mode: mode, walletRows: rows);
    } else {
      final rows = <BulkTransactionRow>[];
      final seenHashes = <String>{...existingDedupHashes};
      final catById = {for (final c in existingCategories) if (c.id != null) c.id!: c};
      final tagById = {for (final t in existingTags) if (t.id != null) t.id!: t};
      final sortedRules = [...autoRules]
        ..sort((a, b) {
          final p = b.priority.compareTo(a.priority);
          return p != 0 ? p : (a.id ?? 0).compareTo(b.id ?? 0);
        });

      for (var i = 0; i < lines.length; i++) {
        final lineNumber = i + 1;
        final rawLine = lines[i].trim();
        if (rawLine.isEmpty) continue;

        final fields = splitFields(rawLine);
        if (_looksLikeHeader(fields, mode)) continue;

        rows.add(
          _parseTransactionRow(
            lineNumber: lineNumber,
            rawLine: rawLine,
            fields: fields,
            existingWalletNames: existingWalletNames,
            existingCategoryKeys: existingCategoryKeys,
            existingTagNames: existingTagNames,
            catById: catById,
            tagById: tagById,
            sortedRules: sortedRules,
            seenHashes: seenHashes,
          ),
        );
      }
      return BulkParseResult(mode: mode, transactionRows: rows);
    }
  }

  static BulkTransactionRow _parseTransactionRow({
    required int lineNumber,
    required String rawLine,
    required List<String> fields,
    required Set<String> existingWalletNames,
    required Set<String> existingCategoryKeys,
    required Set<String> existingTagNames,
    required Map<int, CategoryModel> catById,
    required Map<int, TagModel> tagById,
    required List<AutoRule> sortedRules,
    required Set<String> seenHashes,
  }) {
    if (fields.length < 5) {
      return BulkTransactionRow(
        lineNumber: lineNumber,
        rawLine: rawLine,
        error: 'ข้อมูลไม่ครบ (ต้องมีอย่างน้อย 5 ช่อง: วันที่ | ประเภท | จำนวนเงิน | หมวด | กระเป๋า)',
      );
    }

    final dt = parseFlexibleDateTime(fields[0]);
    if (dt == null) {
      return BulkTransactionRow(
        lineNumber: lineNumber,
        rawLine: rawLine,
        error: 'วันที่ผิดรูปแบบ: "${fields[0]}" (ตัวอย่าง: 2026-12-29 12:30)',
      );
    }

    final type = _parseTransactionType(fields[1]);
    if (type == null) {
      return BulkTransactionRow(
        lineNumber: lineNumber,
        rawLine: rawLine,
        error: 'ประเภทไม่ถูกต้อง: "${fields[1]}" (ใช้ income/expense หรือ รับ/จ่าย)',
      );
    }

    final amountSatang = MoneyUtils.parseToSatang(
      fields[2],
      allowNegative: false,
      allowZero: false,
    );
    if (amountSatang == null) {
      return BulkTransactionRow(
        lineNumber: lineNumber,
        rawLine: rawLine,
        error: 'จำนวนเงินไม่ถูกต้องหรือเป็นค่าติดลบ/ศูนย์: "${fields[2]}"',
      );
    }

    var categoryName = fields[3].trim();
    final walletName = fields[4].trim();
    if (walletName.isEmpty) {
      return BulkTransactionRow(
        lineNumber: lineNumber,
        rawLine: rawLine,
        error: 'กรุณาระบุชื่อกระเป๋าเงิน',
      );
    }

    final rawTags = fields.length >= 6 ? fields[5].trim() : '';
    final note = fields.length >= 7 ? fields.sublist(6).join(' | ').trim() : '';

    final tagNames = rawTags.isEmpty
        ? <String>[]
        : rawTags
            .split(RegExp(r'[,;\s]+'))
            .map(DbHelper.normalizeTagName)
            .where((t) => t.isNotEmpty)
            .toSet()
            .toList();

    // Apply matching Auto-Rules (fill missing category and append matching #tags)
    String? matchedRuleName;
    for (final rule in sortedRules) {
      if (!rule.matches(note: note, txType: type.dbValue)) continue;
      matchedRuleName ??= rule.name;
      if (categoryName.isEmpty && rule.categoryId != null) {
        final cat = catById[rule.categoryId!];
        if (cat != null && cat.type == type) {
          categoryName = cat.name;
        }
      }
      for (final tagId in rule.tagIds) {
        final tag = tagById[tagId];
        if (tag != null &&
            !tagNames.any((n) => n.toLowerCase() == tag.name.toLowerCase())) {
          tagNames.add(tag.name);
        }
      }
    }

    if (categoryName.isEmpty) {
      return BulkTransactionRow(
        lineNumber: lineNumber,
        rawLine: rawLine,
        error: 'กรุณาระบุชื่อหมวดหมู่ (หรือตั้ง Auto-Rule ให้จับคำในโน้ต)',
      );
    }

    final dedupHash = computeDedupHash(
      transactionAt: dt,
      type: type,
      amountSatang: amountSatang,
      categoryName: categoryName,
      walletName: walletName,
      note: note,
    );
    final isDuplicate = !seenHashes.add(dedupHash);

    final missingCategory =
        !existingCategoryKeys.contains('${type.dbValue}:${categoryName.toLowerCase()}');
    final missingWallet = !existingWalletNames.contains(walletName.toLowerCase());
    final missingTags = tagNames
        .where((t) => !existingTagNames.contains(t.toLowerCase()))
        .toList();

    return BulkTransactionRow(
      lineNumber: lineNumber,
      rawLine: rawLine,
      transactionAt: dt,
      type: type,
      amountSatang: amountSatang,
      categoryName: categoryName,
      walletName: walletName,
      tagNames: tagNames,
      note: note,
      missingCategory: missingCategory,
      missingWallet: missingWallet,
      missingTags: missingTags,
      dedupHash: dedupHash,
      isDuplicate: isDuplicate,
      autoMatchedRuleName: matchedRuleName,
    );
  }

  static BulkWalletRow _parseWalletRow({
    required int lineNumber,
    required String rawLine,
    required List<String> fields,
    required Set<String> existingWalletNames,
  }) {
    if (fields.length < 2) {
      return BulkWalletRow(
        lineNumber: lineNumber,
        rawLine: rawLine,
        error: 'ข้อมูลไม่ครบ (รูปแบบ: ชื่อกระเป๋า | ประเภท | ยอดยกมา)',
      );
    }

    final name = fields[0].trim();
    if (name.isEmpty) {
      return BulkWalletRow(
        lineNumber: lineNumber,
        rawLine: rawLine,
        error: 'กรุณาระบุชื่อกระเป๋าเงิน',
      );
    }

    final walletType = _parseWalletType(fields[1]);
    if (walletType == null) {
      return BulkWalletRow(
        lineNumber: lineNumber,
        rawLine: rawLine,
        error: 'ประเภทกระเป๋าไม่ถูกต้อง: "${fields[1]}" (ใช้ cash/bank/ewallet/credit)',
      );
    }

    final balanceRaw = fields.length >= 3 ? fields[2].trim() : '0';
    final balanceSatang = balanceRaw.isEmpty
        ? 0
        : MoneyUtils.parseToSatang(balanceRaw, allowNegative: true, allowZero: true);
    if (balanceSatang == null) {
      return BulkWalletRow(
        lineNumber: lineNumber,
        rawLine: rawLine,
        error: 'ยอดยกมาไม่ถูกต้อง: "$balanceRaw"',
      );
    }

    return BulkWalletRow(
      lineNumber: lineNumber,
      rawLine: rawLine,
      name: name,
      walletType: walletType,
      initialBalanceSatang: balanceSatang,
      alreadyExists: existingWalletNames.contains(name.toLowerCase()),
    );
  }

  /// Atomically commits valid non-duplicate rows inside ONE SQLite transaction,
  /// linking transactions to an `import_batches` record so the whole batch can be rolled back in 1 tap.
  Future<BulkImportCommitResult> commitImport({
    required BulkParseResult parseResult,
    bool autoCreateMissing = true,
    String? batchLabel,
  }) async {
    final db = await _dbHelper.database;
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    var importedCount = 0;
    var skippedCount = 0;
    var skippedDupCount = 0;
    var createdWallets = 0;
    var createdCategories = 0;
    var createdTags = 0;
    String? createdBatchId;

    await db.transaction((txn) async {
      if (parseResult.mode == BulkImportMode.wallets) {
        final existingRows = await txn.query('wallets', columns: ['name']);
        final existingNames = existingRows
            .map((r) => (r['name'] as String).toLowerCase())
            .toSet();

        for (final row in parseResult.walletRows) {
          if (!row.isValid) {
            skippedCount++;
            continue;
          }
          final lower = row.name!.toLowerCase();
          if (existingNames.contains(lower)) {
            skippedCount++;
            skippedDupCount++;
            continue;
          }
          await txn.insert('wallets', {
            'name': row.name!,
            'wallet_type': row.walletType!.dbValue,
            'initial_balance_satang': row.initialBalanceSatang ?? 0,
            'color': AppIcons.palette[createdWallets % AppIcons.palette.length],
            'icon': row.walletType!.dbValue,
            'is_archived': 0,
            'created_at': nowMs,
          });
          existingNames.add(lower);
          importedCount++;
          createdWallets++;
        }
        return;
      }

      // Transaction import mode with batch tracking + dedup hash enforcement
      createdBatchId = _uuid.v4();
      final walletRows = await txn.query('wallets');
      final walletByName = <String, int>{
        for (final r in walletRows)
          (r['name'] as String).toLowerCase(): r['id'] as int,
      };

      final categoryRows = await txn.query('categories');
      final categoryByKey = <String, int>{
        for (final r in categoryRows)
          '${r['type']}:${(r['name'] as String).toLowerCase()}': r['id'] as int,
      };

      final tagRows = await txn.query('tags');
      final tagByName = <String, int>{
        for (final r in tagRows)
          (r['name'] as String).toLowerCase(): r['id'] as int,
      };

      final hashRows = await txn.rawQuery(
        'SELECT dedup_hash FROM transactions WHERE dedup_hash IS NOT NULL AND deleted_at IS NULL',
      );
      final existingHashes = hashRows
          .map((r) => r['dedup_hash'] as String?)
          .whereType<String>()
          .toSet();

      for (final row in parseResult.transactionRows) {
        if (!row.isValid) {
          skippedCount++;
          continue;
        }
        final hash = row.dedupHash ??
            computeDedupHash(
              transactionAt: row.transactionAt!,
              type: row.type!,
              amountSatang: row.amountSatang!,
              categoryName: row.categoryName ?? '',
              walletName: row.walletName!,
              note: row.note,
            );
        if (row.isDuplicate || existingHashes.contains(hash)) {
          skippedCount++;
          skippedDupCount++;
          continue;
        }

        final typeKey = row.type!.dbValue;
        final catLookup = '$typeKey:${row.categoryName!.toLowerCase()}';
        var categoryId = categoryByKey[catLookup];
        if (categoryId == null) {
          if (!autoCreateMissing) {
            skippedCount++;
            continue;
          }
          categoryId = await txn.insert('categories', {
            'name': row.categoryName!,
            'type': typeKey,
            'color': AppIcons.palette[createdCategories % AppIcons.palette.length],
            'icon': 'category',
            'sort_order': 999 + createdCategories,
          });
          categoryByKey[catLookup] = categoryId;
          createdCategories++;
        }

        final walletLookup = row.walletName!.toLowerCase();
        var walletId = walletByName[walletLookup];
        if (walletId == null) {
          if (!autoCreateMissing) {
            skippedCount++;
            continue;
          }
          walletId = await txn.insert('wallets', {
            'name': row.walletName!,
            'wallet_type': WalletType.cash.dbValue,
            'initial_balance_satang': 0,
            'color': AppIcons.palette[(createdWallets + 3) % AppIcons.palette.length],
            'icon': 'wallet',
            'is_archived': 0,
            'created_at': nowMs,
          });
          walletByName[walletLookup] = walletId;
          createdWallets++;
        }

        final status = row.transactionAt!.millisecondsSinceEpoch <= nowMs
            ? TransactionStatus.posted.dbValue
            : TransactionStatus.scheduled.dbValue;

        final txId = await txn.insert('transactions', {
          'type': typeKey,
          'amount_satang': row.amountSatang!,
          'note': row.note,
          'category_id': categoryId,
          'wallet_id': walletId,
          'transaction_at': row.transactionAt!.millisecondsSinceEpoch,
          'scheduled_date': null,
          'status': status,
          'recurring_rule_id': null,
          'installment_group_id': null,
          'installment_index': null,
          'installment_total': null,
          'is_early_payoff': 0,
          'payoff_discount_satang': 0,
          'reminder_at': null,
          'import_batch_id': createdBatchId,
          'dedup_hash': hash,
          'deleted_at': null,
          'created_at': nowMs,
          'updated_at': nowMs,
        });
        existingHashes.add(hash);

        for (final tagName in row.tagNames) {
          final lowerTag = tagName.toLowerCase();
          var tagId = tagByName[lowerTag];
          if (tagId == null) {
            if (!autoCreateMissing) continue;
            tagId = await txn.insert('tags', {
              'name': tagName,
              'color': AppIcons.palette[(createdTags + 6) % AppIcons.palette.length],
            });
            tagByName[lowerTag] = tagId;
            createdTags++;
          }
          await txn.insert(
            'transaction_tags',
            {'transaction_id': txId, 'tag_id': tagId},
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }

        importedCount++;
      }

      if (importedCount > 0) {
        await txn.insert('import_batches', {
          'id': createdBatchId,
          'label': batchLabel ??
              'นำเข้า ${DateFormat('d MMM HH:mm').format(DateTime.now())}',
          'created_at': nowMs,
          'imported_count': importedCount,
          'skipped_dup_count': skippedDupCount,
          'is_rolled_back': 0,
        });
      } else {
        createdBatchId = null;
      }
    });

    return BulkImportCommitResult(
      batchId: createdBatchId,
      importedCount: importedCount,
      skippedCount: skippedCount,
      skippedDuplicateCount: skippedDupCount,
      createdWallets: createdWallets,
      createdCategories: createdCategories,
      createdTags: createdTags,
    );
  }

  /// Splits a line using auto-detected delimiter (`|`, `\t`, or quoted CSV `,`).
  static List<String> splitFields(String line) {
    if (line.contains('|')) {
      return line.split('|').map((s) => s.trim()).toList();
    }
    if (line.contains('\t')) {
      return line.split('\t').map((s) => s.trim()).toList();
    }
    final result = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        result.add(buf.toString().trim());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    result.add(buf.toString().trim());
    return result;
  }

  static bool _looksLikeHeader(List<String> fields, BulkImportMode mode) {
    if (fields.isEmpty) return false;
    final first = fields[0].toLowerCase();
    if (mode == BulkImportMode.transactions) {
      return first == 'date' || first == 'datetime' || first == 'วันที่' || first == 'วันที่เวลา';
    }
    return first == 'name' || first == 'wallet' || first == 'ชื่อ' || first == 'ชื่อกระเป๋า';
  }

  static DateTime? parseFlexibleDateTime(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;

    final isoMatch = RegExp(
      r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:[T\s]+(\d{1,2}):(\d{2})(?::(\d{2}))?)?$',
    ).firstMatch(s);
    if (isoMatch != null) {
      final year = int.parse(isoMatch.group(1)!);
      final month = int.parse(isoMatch.group(2)!);
      final day = int.parse(isoMatch.group(3)!);
      final hour = int.tryParse(isoMatch.group(4) ?? '12') ?? 12;
      final minute = int.tryParse(isoMatch.group(5) ?? '0') ?? 0;
      final second = int.tryParse(isoMatch.group(6) ?? '0') ?? 0;
      return _validateDate(year, month, day, hour, minute, second);
    }

    final dmyMatch = RegExp(
      r'^(\d{1,2})[-/](\d{1,2})[-/](\d{4})(?:\s+(\d{1,2}):(\d{2}))?$',
    ).firstMatch(s);
    if (dmyMatch != null) {
      final day = int.parse(dmyMatch.group(1)!);
      final month = int.parse(dmyMatch.group(2)!);
      final year = int.parse(dmyMatch.group(3)!);
      final hour = int.tryParse(dmyMatch.group(4) ?? '12') ?? 12;
      final minute = int.tryParse(dmyMatch.group(5) ?? '0') ?? 0;
      return _validateDate(year, month, day, hour, minute, 0);
    }

    return null;
  }

  static DateTime? _validateDate(
    int year,
    int month,
    int day,
    int hour,
    int minute,
    int second,
  ) {
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59 || second < 0 || second > 59) {
      return null;
    }
    final dt = DateTime(year, month, day, hour, minute, second);
    if (dt.year != year || dt.month != month || dt.day != day) return null;
    return dt;
  }

  static TransactionType? _parseTransactionType(String raw) {
    final s = raw.trim().toLowerCase();
    if (s == 'income' || s == 'in' || s == 'รายรับ' || s == 'รับ' || s == '+') {
      return TransactionType.income;
    }
    if (s == 'expense' || s == 'out' || s == 'รายจ่าย' || s == 'จ่าย' || s == '-') {
      return TransactionType.expense;
    }
    return null;
  }

  static WalletType? _parseWalletType(String raw) {
    final s = raw.trim().toLowerCase();
    if (s == 'cash' || s == 'เงินสด') return WalletType.cash;
    if (s == 'bank' || s == 'ธนาคาร') return WalletType.bank;
    if (s == 'ewallet' || s == 'e-wallet' || s == 'อีวอลเล็ต' || s == 'วอลเล็ต') {
      return WalletType.ewallet;
    }
    if (s == 'credit' || s == 'card' || s == 'บัตรเครดิต') {
      return WalletType.credit;
    }
    return null;
  }
}

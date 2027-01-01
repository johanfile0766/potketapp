import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/db_helper.dart';
import '../models/enums.dart';
import '../models/money_utils.dart';

class InstallmentScheduleItem {
  const InstallmentScheduleItem({
    required this.index,
    required this.total,
    required this.dateTime,
    required this.scheduledDateKey,
    required this.amountSatang,
  });

  final int index;
  final int total;
  final DateTime dateTime;
  final String scheduledDateKey;
  final int amountSatang;
}

class RecurrenceService {
  RecurrenceService(this._dbHelper);

  final DbHelper _dbHelper;
  static const _uuid = Uuid();

  /// Formats a local [DateTime] into stable `YYYY-MM-DD` idempotency key.
  static String dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Exact days in month handling Gregorian leap years (e.g. Feb 2024 = 29).
  static int daysInMonth(int year, int month) {
    final nextMonth = month == 12 ? DateTime(year + 1, 1, 1) : DateTime(year, month + 1, 1);
    return nextMonth.subtract(const Duration(days: 1)).day;
  }

  /// Advances month by [monthsToAdd] while strictly preserving [anchorDay] via clamping.
  /// Example: anchorDay = 31 -> Jan 31, Feb 28/29, Mar 31, Apr 30, May 31.
  static DateTime addMonthsClamped(DateTime anchor, int monthsToAdd) {
    final totalMonths = (anchor.year * 12) + (anchor.month - 1) + monthsToAdd;
    final targetYear = totalMonths ~/ 12;
    final targetMonth = (totalMonths % 12) + 1;
    final maxDay = daysInMonth(targetYear, targetMonth);
    final targetDay = math.min(anchor.day, maxDay);
    return DateTime(
      targetYear,
      targetMonth,
      targetDay,
      anchor.hour,
      anchor.minute,
      anchor.second,
      anchor.millisecond,
    );
  }

  /// Generates occurrence timestamps starting from [startAt] (inclusive).
  /// Stops when either [maxOccurrences] is reached or date passes [endAt] (inclusive day).
  static List<DateTime> generateOccurrences({
    required DateTime startAt,
    required RecurrenceIntervalType intervalType,
    required int intervalValue,
    DateTime? endAt,
    int? maxOccurrences,
  }) {
    final safeValue = intervalValue.clamp(
      intervalType.minValue,
      intervalType.maxValue,
    );
    final endDayBoundary = endAt != null
        ? DateTime(endAt.year, endAt.month, endAt.day, 23, 59, 59, 999)
        : null;

    final results = <DateTime>[];
    var step = 0;
    const hardCap = 2000;

    DateTime current = startAt;
    if (intervalType == RecurrenceIntervalType.workday) {
      while (current.weekday == DateTime.saturday ||
          current.weekday == DateTime.sunday) {
        current = current.add(const Duration(days: 1));
      }
    }

    while (results.length < hardCap) {
      final DateTime candidate;
      if (step == 0) {
        candidate = current;
      } else {
        switch (intervalType) {
          case RecurrenceIntervalType.daily:
            candidate = _addCalendarDays(current, 1);
            break;
          case RecurrenceIntervalType.workday:
            var next = _addCalendarDays(results.last, 1);
            while (next.weekday == DateTime.saturday ||
                next.weekday == DateTime.sunday) {
              next = _addCalendarDays(next, 1);
            }
            candidate = next;
            break;
          case RecurrenceIntervalType.customDays:
            candidate = _addCalendarDays(current, step * safeValue);
            break;
          case RecurrenceIntervalType.weekly:
            candidate = _addCalendarDays(current, step * 7);
            break;
          case RecurrenceIntervalType.customWeeks:
            candidate = _addCalendarDays(current, step * 7 * safeValue);
            break;
          case RecurrenceIntervalType.monthly:
            candidate = addMonthsClamped(current, step);
            break;
          case RecurrenceIntervalType.customMonths:
            candidate = addMonthsClamped(current, step * safeValue);
            break;
          case RecurrenceIntervalType.yearly:
            candidate = addMonthsClamped(current, step * 12);
            break;
        }
      }

      if (endDayBoundary != null && candidate.isAfter(endDayBoundary)) {
        break;
      }
      results.add(candidate);
      step++;

      if (maxOccurrences != null && results.length >= maxOccurrences) {
        break;
      }
    }

    return results;
  }

  /// Builds a preview schedule for split/installment payments.
  /// Remainder satang from integer division is strictly assigned to the last installment.
  static List<InstallmentScheduleItem> buildInstallmentSchedule({
    required int totalSatang,
    required DateTime startAt,
    required RecurrenceIntervalType intervalType,
    required int intervalValue,
    int? count,
    DateTime? endAt,
  }) {
    final dates = generateOccurrences(
      startAt: startAt,
      intervalType: intervalType,
      intervalValue: intervalValue,
      endAt: endAt,
      maxOccurrences: count,
    );
    if (dates.isEmpty) {
      throw ArgumentError('ไม่สามารถคำนวณงวดผ่อนได้ กรุณาตรวจสอบวันที่เริ่มต้นและวันสิ้นสุด');
    }

    final splitAmounts = MoneyUtils.splitInstallments(totalSatang, dates.length);
    return List<InstallmentScheduleItem>.generate(
      dates.length,
      (i) => InstallmentScheduleItem(
        index: i + 1,
        total: dates.length,
        dateTime: dates[i],
        scheduledDateKey: dateKey(dates[i]),
        amountSatang: splitAmounts[i],
      ),
      growable: false,
    );
  }

  /// Creates a recurring rule and materializes occurrences idempotently.
  /// Returns newly created transaction IDs (used to schedule local notifications).
  Future<List<int>> createRecurringTransaction({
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
    DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final db = await _dbHelper.database;

    final horizonEnd = endAt ?? now.add(const Duration(days: 365));
    final dates = generateOccurrences(
      startAt: startAt,
      intervalType: intervalType,
      intervalValue: intervalValue,
      endAt: horizonEnd,
      maxOccurrences: totalOccurrences,
    );

    final createdIds = <int>[];
    await db.transaction((txn) async {
      final ruleId = await txn.insert('recurring_rules', {
        'type': type.dbValue,
        'amount_satang': amountSatang,
        'total_principal_satang': null,
        'note': note.trim(),
        'category_id': categoryId,
        'wallet_id': walletId,
        'interval_type': intervalType.dbValue,
        'interval_value': intervalValue.clamp(
          intervalType.minValue,
          intervalType.maxValue,
        ),
        'start_at': startAt.millisecondsSinceEpoch,
        'end_at': endAt?.millisecondsSinceEpoch,
        'total_occurrences': totalOccurrences,
        'is_installment': 0,
        'reminder_offset_minutes': reminderOffsetMinutes,
        'is_active': 1,
      });

      for (final dt in dates) {
        final key = dateKey(dt);
        final status = dt.millisecondsSinceEpoch <= nowMs
            ? TransactionStatus.posted.dbValue
            : TransactionStatus.scheduled.dbValue;
        final reminderAt = reminderOffsetMinutes != null
            ? dt.millisecondsSinceEpoch - (reminderOffsetMinutes * 60 * 1000)
            : null;

        final insertedId = await txn.insert(
          'transactions',
          {
            'type': type.dbValue,
            'amount_satang': amountSatang,
            'note': note.trim(),
            'category_id': categoryId,
            'wallet_id': walletId,
            'transaction_at': dt.millisecondsSinceEpoch,
            'scheduled_date': key,
            'status': status,
            'recurring_rule_id': ruleId,
            'installment_group_id': null,
            'installment_index': null,
            'installment_total': null,
            'is_early_payoff': 0,
            'payoff_discount_satang': 0,
            'reminder_at': reminderAt,
            'created_at': nowMs,
            'updated_at': nowMs,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (insertedId > 0) {
          createdIds.add(insertedId);
          for (final tagId in tagIds.toSet()) {
            await txn.insert(
              'transaction_tags',
              {'transaction_id': insertedId, 'tag_id': tagId},
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        }
      }
    });

    return createdIds;
  }

  /// Creates an installment/split payment plan atomically with exact satang distribution.
  Future<({String groupId, List<int> transactionIds})> createInstallmentPlan({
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
    DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final schedule = buildInstallmentSchedule(
      totalSatang: totalSatang,
      startAt: startAt,
      intervalType: intervalType,
      intervalValue: intervalValue,
      count: count,
      endAt: endAt,
    );

    final groupId = _uuid.v4();
    final db = await _dbHelper.database;
    final createdIds = <int>[];

    await db.transaction((txn) async {
      final baseAmount = schedule.first.amountSatang;
      final ruleId = await txn.insert('recurring_rules', {
        'type': type.dbValue,
        'amount_satang': baseAmount,
        'total_principal_satang': totalSatang,
        'note': note.trim(),
        'category_id': categoryId,
        'wallet_id': walletId,
        'interval_type': intervalType.dbValue,
        'interval_value': intervalValue.clamp(
          intervalType.minValue,
          intervalType.maxValue,
        ),
        'start_at': startAt.millisecondsSinceEpoch,
        'end_at': schedule.last.dateTime.millisecondsSinceEpoch,
        'total_occurrences': schedule.length,
        'is_installment': 1,
        'reminder_offset_minutes': reminderOffsetMinutes,
        'is_active': 1,
      });

      for (final item in schedule) {
        final status = item.dateTime.millisecondsSinceEpoch <= nowMs
            ? TransactionStatus.posted.dbValue
            : TransactionStatus.scheduled.dbValue;
        final reminderAt = reminderOffsetMinutes != null
            ? item.dateTime.millisecondsSinceEpoch -
                (reminderOffsetMinutes * 60 * 1000)
            : null;

        final insertedId = await txn.insert(
          'transactions',
          {
            'type': type.dbValue,
            'amount_satang': item.amountSatang,
            'note': note.trim(),
            'category_id': categoryId,
            'wallet_id': walletId,
            'transaction_at': item.dateTime.millisecondsSinceEpoch,
            'scheduled_date': item.scheduledDateKey,
            'status': status,
            'recurring_rule_id': ruleId,
            'installment_group_id': groupId,
            'installment_index': item.index,
            'installment_total': item.total,
            'is_early_payoff': 0,
            'payoff_discount_satang': 0,
            'reminder_at': reminderAt,
            'created_at': nowMs,
            'updated_at': nowMs,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (insertedId > 0) {
          createdIds.add(insertedId);
          for (final tagId in tagIds.toSet()) {
            await txn.insert(
              'transaction_tags',
              {'transaction_id': insertedId, 'tag_id': tagId},
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        }
      }
    });

    return (groupId: groupId, transactionIds: createdIds);
  }

  /// Atomically converts an existing single transaction into a recurring rule
  /// (deleting the original single row and generating occurrences in one DB transaction).
  Future<List<int>> convertSingleToRecurring({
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
    DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final db = await _dbHelper.database;

    final horizonEnd = endAt ?? now.add(const Duration(days: 365));
    final dates = generateOccurrences(
      startAt: startAt,
      intervalType: intervalType,
      intervalValue: intervalValue,
      endAt: horizonEnd,
      maxOccurrences: totalOccurrences,
    );
    if (dates.isEmpty) {
      throw ArgumentError(
        'ไม่สามารถสร้างรอบทำซ้ำได้ กรุณาตรวจสอบวันที่เริ่มต้นและวันสิ้นสุด',
      );
    }

    final createdIds = <int>[];
    await db.transaction((txn) async {
      final existingRows = await txn.query(
        'transactions',
        columns: ['id', 'recurring_rule_id', 'installment_group_id'],
        where: 'id = ?',
        whereArgs: [existingTransactionId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        throw StateError('ไม่พบรายการเดิมที่ต้องการแปลง');
      }
      final existing = existingRows.first;
      if (existing['recurring_rule_id'] != null ||
          existing['installment_group_id'] != null) {
        throw StateError('รายการนี้เป็นรายการทำซ้ำหรือผ่อนชำระอยู่แล้ว');
      }

      await txn.delete(
        'transactions',
        where: 'id = ?',
        whereArgs: [existingTransactionId],
      );

      final ruleId = await txn.insert('recurring_rules', {
        'type': type.dbValue,
        'amount_satang': amountSatang,
        'total_principal_satang': null,
        'note': note.trim(),
        'category_id': categoryId,
        'wallet_id': walletId,
        'interval_type': intervalType.dbValue,
        'interval_value': intervalValue.clamp(
          intervalType.minValue,
          intervalType.maxValue,
        ),
        'start_at': startAt.millisecondsSinceEpoch,
        'end_at': endAt?.millisecondsSinceEpoch,
        'total_occurrences': totalOccurrences,
        'is_installment': 0,
        'reminder_offset_minutes': reminderOffsetMinutes,
        'is_active': 1,
      });

      for (final dt in dates) {
        final key = dateKey(dt);
        final status = dt.millisecondsSinceEpoch <= nowMs
            ? TransactionStatus.posted.dbValue
            : TransactionStatus.scheduled.dbValue;
        final reminderAt = reminderOffsetMinutes != null
            ? dt.millisecondsSinceEpoch - (reminderOffsetMinutes * 60 * 1000)
            : null;

        final insertedId = await txn.insert(
          'transactions',
          {
            'type': type.dbValue,
            'amount_satang': amountSatang,
            'note': note.trim(),
            'category_id': categoryId,
            'wallet_id': walletId,
            'transaction_at': dt.millisecondsSinceEpoch,
            'scheduled_date': key,
            'status': status,
            'recurring_rule_id': ruleId,
            'installment_group_id': null,
            'installment_index': null,
            'installment_total': null,
            'is_early_payoff': 0,
            'payoff_discount_satang': 0,
            'reminder_at': reminderAt,
            'created_at': nowMs,
            'updated_at': nowMs,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (insertedId > 0) {
          createdIds.add(insertedId);
          for (final tagId in tagIds.toSet()) {
            await txn.insert(
              'transaction_tags',
              {'transaction_id': insertedId, 'tag_id': tagId},
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        }
      }
    });

    return createdIds;
  }

  /// Atomically converts an existing single transaction into an installment plan
  /// (deleting the original single row and inserting all N installments in one DB transaction).
  Future<({String groupId, List<int> transactionIds})>
      convertSingleToInstallmentPlan({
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
    DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final schedule = buildInstallmentSchedule(
      totalSatang: totalSatang,
      startAt: startAt,
      intervalType: intervalType,
      intervalValue: intervalValue,
      count: count,
      endAt: endAt,
    );

    final groupId = _uuid.v4();
    final db = await _dbHelper.database;
    final createdIds = <int>[];

    await db.transaction((txn) async {
      final existingRows = await txn.query(
        'transactions',
        columns: ['id', 'recurring_rule_id', 'installment_group_id'],
        where: 'id = ?',
        whereArgs: [existingTransactionId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        throw StateError('ไม่พบรายการเดิมที่ต้องการแปลง');
      }
      final existing = existingRows.first;
      if (existing['recurring_rule_id'] != null ||
          existing['installment_group_id'] != null) {
        throw StateError('รายการนี้เป็นรายการทำซ้ำหรือผ่อนชำระอยู่แล้ว');
      }

      await txn.delete(
        'transactions',
        where: 'id = ?',
        whereArgs: [existingTransactionId],
      );

      final baseAmount = schedule.first.amountSatang;
      final ruleId = await txn.insert('recurring_rules', {
        'type': type.dbValue,
        'amount_satang': baseAmount,
        'total_principal_satang': totalSatang,
        'note': note.trim(),
        'category_id': categoryId,
        'wallet_id': walletId,
        'interval_type': intervalType.dbValue,
        'interval_value': intervalValue.clamp(
          intervalType.minValue,
          intervalType.maxValue,
        ),
        'start_at': startAt.millisecondsSinceEpoch,
        'end_at': schedule.last.dateTime.millisecondsSinceEpoch,
        'total_occurrences': schedule.length,
        'is_installment': 1,
        'reminder_offset_minutes': reminderOffsetMinutes,
        'is_active': 1,
      });

      for (final item in schedule) {
        final status = item.dateTime.millisecondsSinceEpoch <= nowMs
            ? TransactionStatus.posted.dbValue
            : TransactionStatus.scheduled.dbValue;
        final reminderAt = reminderOffsetMinutes != null
            ? item.dateTime.millisecondsSinceEpoch -
                (reminderOffsetMinutes * 60 * 1000)
            : null;

        final insertedId = await txn.insert(
          'transactions',
          {
            'type': type.dbValue,
            'amount_satang': item.amountSatang,
            'note': note.trim(),
            'category_id': categoryId,
            'wallet_id': walletId,
            'transaction_at': item.dateTime.millisecondsSinceEpoch,
            'scheduled_date': item.scheduledDateKey,
            'status': status,
            'recurring_rule_id': ruleId,
            'installment_group_id': groupId,
            'installment_index': item.index,
            'installment_total': item.total,
            'is_early_payoff': 0,
            'payoff_discount_satang': 0,
            'reminder_at': reminderAt,
            'created_at': nowMs,
            'updated_at': nowMs,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (insertedId > 0) {
          createdIds.add(insertedId);
          for (final tagId in tagIds.toSet()) {
            await txn.insert(
              'transaction_tags',
              {'transaction_id': insertedId, 'tag_id': tagId},
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        }
      }
    });

    return (groupId: groupId, transactionIds: createdIds);
  }

  /// Idempotent startup sync:
  /// 1. Generates any missing occurrences for active recurring rules up to [horizonDays] ahead.
  ///    Uses UNIQUE(recurring_rule_id, scheduled_date) + ConflictAlgorithm.ignore so reopening
  ///    the app NEVER duplicates rows.
  /// 2. Auto-posts scheduled transactions whose timestamp has passed.
  Future<({int generatedCount, int postedCount})> syncRecurringRules({
    DateTime? nowOverride,
    int horizonDays = 90,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final db = await _dbHelper.database;
    final activeRules = await _dbHelper.getActiveRecurringRules();

    var generatedCount = 0;

    for (final rule in activeRules) {
      if (rule.id == null) continue;
      // Installment plans generate all N rows upfront; only ensure active non-installment rules stay materialized.
      if (rule.isInstallment) continue;

      final startDt = DateTime.fromMillisecondsSinceEpoch(rule.startAt);
      final ruleEndDt =
          rule.endAt != null ? DateTime.fromMillisecondsSinceEpoch(rule.endAt!) : null;
      final horizonDt = now.add(Duration(days: horizonDays));
      final effectiveEnd = (ruleEndDt != null && ruleEndDt.isBefore(horizonDt))
          ? ruleEndDt
          : horizonDt;

      final dates = generateOccurrences(
        startAt: startDt,
        intervalType: rule.intervalType,
        intervalValue: rule.intervalValue,
        endAt: effectiveEnd,
        maxOccurrences: rule.totalOccurrences,
      );

      // Copy tags from the first existing transaction of this rule if any.
      final templateTagRows = await db.rawQuery('''
        SELECT DISTINCT tt.tag_id
        FROM transaction_tags tt
        INNER JOIN transactions t ON t.id = tt.transaction_id
        WHERE t.recurring_rule_id = ? AND t.deleted_at IS NULL
      ''', [rule.id]);
      final tagIds = templateTagRows.map((r) => r['tag_id'] as int).toList();

      await db.transaction((txn) async {
        for (final dt in dates) {
          final key = dateKey(dt);
          final status = dt.millisecondsSinceEpoch <= nowMs
              ? TransactionStatus.posted.dbValue
              : TransactionStatus.scheduled.dbValue;
          final reminderAt = rule.reminderOffsetMinutes != null
              ? dt.millisecondsSinceEpoch - (rule.reminderOffsetMinutes! * 60 * 1000)
              : null;

          final insertedId = await txn.insert(
            'transactions',
            {
              'type': rule.type.dbValue,
              'amount_satang': rule.amountSatang,
              'note': rule.note,
              'category_id': rule.categoryId,
              'wallet_id': rule.walletId,
              'transaction_at': dt.millisecondsSinceEpoch,
              'scheduled_date': key,
              'status': status,
              'recurring_rule_id': rule.id,
              'installment_group_id': null,
              'installment_index': null,
              'installment_total': null,
              'is_early_payoff': 0,
              'payoff_discount_satang': 0,
              'reminder_at': reminderAt,
              'created_at': nowMs,
              'updated_at': nowMs,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          if (insertedId > 0) {
            generatedCount++;
            for (final tagId in tagIds) {
              await txn.insert(
                'transaction_tags',
                {'transaction_id': insertedId, 'tag_id': tagId},
                conflictAlgorithm: ConflictAlgorithm.ignore,
              );
            }
          }
        }
      });
    }

    final postedCount = await _dbHelper.autoPostDueTransactions(nowMs);
    return (generatedCount: generatedCount, postedCount: postedCount);
  }

  static DateTime _addCalendarDays(DateTime anchor, int days) {
    return DateTime(
      anchor.year,
      anchor.month,
      anchor.day + days,
      anchor.hour,
      anchor.minute,
      anchor.second,
      anchor.millisecond,
    );
  }
}

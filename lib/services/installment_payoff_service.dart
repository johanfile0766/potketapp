import 'package:sqflite/sqflite.dart';

import '../database/db_helper.dart';
import '../models/enums.dart';
import '../models/money_utils.dart';
import '../models/transaction_record.dart';

class InstallmentPayoffService {
  InstallmentPayoffService(this._dbHelper);

  final DbHelper _dbHelper;

  Future<InstallmentPlanSummary?> getPlanSummary(String groupId) async {
    final rows = await _dbHelper.getTransactionsByInstallmentGroup(groupId);
    if (rows.isEmpty) return null;
    return buildSummary(groupId, rows);
  }

  Future<List<InstallmentPlanSummary>> getAllPlanSummaries() async {
    final groupIds = await _dbHelper.getAllInstallmentGroupIds();
    final summaries = <InstallmentPlanSummary>[];
    for (final groupId in groupIds) {
      final summary = await getPlanSummary(groupId);
      if (summary != null) summaries.add(summary);
    }
    return summaries;
  }

  static InstallmentPlanSummary buildSummary(
    String groupId,
    List<TransactionRecord> transactions,
  ) {
    final regularItems =
        transactions.where((t) => !t.isEarlyPayoff).toList();
    final payoffItems =
        transactions.where((t) => t.isEarlyPayoff).toList();

    final postedRegular = regularItems
        .where((t) => t.status == TransactionStatus.posted)
        .toList();
    final scheduledRegular = regularItems
        .where((t) => t.status == TransactionStatus.scheduled)
        .toList();
    final cancelledRegular = regularItems
        .where((t) => t.status == TransactionStatus.cancelled)
        .toList();

    final postedPayoff = payoffItems
        .where((t) => t.status == TransactionStatus.posted)
        .toList();

    final totalPrincipal = regularItems.fold<int>(
      0,
      (sum, t) => sum + t.amountSatang,
    );
    final paidRegularSatang = postedRegular.fold<int>(
      0,
      (sum, t) => sum + t.amountSatang,
    );
    final paidPayoffSatang = postedPayoff.fold<int>(
      0,
      (sum, t) => sum + t.amountSatang,
    );
    final remainingSatang = scheduledRegular.fold<int>(
      0,
      (sum, t) => sum + t.amountSatang,
    );
    final discountSatang = postedPayoff.fold<int>(
      0,
      (sum, t) => sum + t.payoffDiscountSatang,
    );

    final template = regularItems.isNotEmpty
        ? regularItems.first
        : transactions.first;

    return InstallmentPlanSummary(
      groupId: groupId,
      title: template.note.trim().isNotEmpty
          ? template.note.trim()
          : (template.category?.name ?? 'แผนผ่อนชำระ'),
      type: template.type,
      totalCount: template.installmentTotal ?? regularItems.length,
      postedCount: postedRegular.length,
      scheduledCount: scheduledRegular.length,
      cancelledCount: cancelledRegular.length,
      totalPrincipalSatang: totalPrincipal,
      paidSatang: paidRegularSatang + paidPayoffSatang,
      remainingSatang: remainingSatang,
      discountSatang: discountSatang,
      isEarlyPaidOff: postedPayoff.isNotEmpty,
      categoryId: template.categoryId,
      walletId: template.walletId,
      recurringRuleId: template.recurringRuleId,
      transactions: transactions,
    );
  }

  /// Executes Early Payoff strictly inside ONE atomic SQLite transaction:
  /// 1. Converts all remaining `scheduled` installments to `cancelled` (preserves history & posted rows).
  /// 2. Deactivates linked `recurring_rules` (`is_active = 0`).
  /// 3. Inserts 1 new `posted` transaction for `remaining - discount` with `is_early_payoff = 1`,
  ///    copying category and tags from the original installment plan.
  /// Returns cancelled transaction IDs so the caller can cancel their local notifications.
  Future<EarlyPayoffResult> executeEarlyPayoff({
    required String installmentGroupId,
    required int discountSatang,
    required DateTime payoffDate,
    required int walletId,
    String? customNote,
    String currencySymbol = '฿',
  }) async {
    final db = await _dbHelper.database;
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    return db.transaction((txn) async {
      final allRows = await txn.query(
        'transactions',
        where: 'installment_group_id = ? AND deleted_at IS NULL',
        whereArgs: [installmentGroupId],
        orderBy: 'COALESCE(installment_index, 999999) ASC, transaction_at ASC, id ASC',
      );

      if (allRows.isEmpty) {
        throw StateError('ไม่พบแผนผ่อนชำระที่ระบุ');
      }

      final scheduledRows = allRows
          .where(
            (r) =>
                r['status'] == TransactionStatus.scheduled.dbValue &&
                (r['is_early_payoff'] as int? ?? 0) == 0,
          )
          .toList();

      if (scheduledRows.isEmpty) {
        throw StateError('ไม่มีงวดคงเหลือให้ปิดยอดก่อนกำหนด');
      }

      final remainingSatang = scheduledRows.fold<int>(
        0,
        (sum, r) => sum + ((r['amount_satang'] as int?) ?? 0),
      );

      if (discountSatang < 0 || discountSatang > remainingSatang) {
        throw ArgumentError(
          'ส่วนลดต้องอยู่ระหว่าง 0 ถึง ${MoneyUtils.formatSatang(remainingSatang, symbol: currencySymbol)}',
        );
      }

      final payoffSatang = remainingSatang - discountSatang;
      final cancelledIds =
          scheduledRows.map((r) => r['id'] as int).toList(growable: false);

      final templateRow = allRows.firstWhere(
        (r) => (r['is_early_payoff'] as int? ?? 0) == 0,
        orElse: () => allRows.first,
      );
      final templateId = templateRow['id'] as int;
      final ruleId = templateRow['recurring_rule_id'] as int?;
      final categoryId = templateRow['category_id'] as int;
      final type = templateRow['type'] as String;
      final baseNote = (templateRow['note'] as String? ?? '').trim();

      final indices = scheduledRows
          .map((r) => r['installment_index'] as int?)
          .whereType<int>()
          .toList()
        ..sort();
      final totalCount =
          (templateRow['installment_total'] as int?) ?? allRows.length;
      final closedRangeLabel = indices.isNotEmpty
          ? (indices.first == indices.last
              ? '${indices.first}/$totalCount'
              : '${indices.first}–${indices.last}/$totalCount')
          : '${scheduledRows.length} งวด';

      // Step 1: Mark all remaining scheduled rows as cancelled (preserve history, never touch posted rows).
      final placeholders = List.filled(cancelledIds.length, '?').join(',');
      await txn.rawUpdate(
        '''
        UPDATE transactions
        SET status = 'cancelled', updated_at = ?
        WHERE id IN ($placeholders) AND status = 'scheduled'
        ''',
        [nowMs, ...cancelledIds],
      );

      // Step 2: Deactivate recurring rule to prevent regenerating cancelled installments on app restart.
      if (ruleId != null) {
        await txn.update(
          'recurring_rules',
          {'is_active': 0},
          where: 'id = ?',
          whereArgs: [ruleId],
        );
      }

      // Copy tags from template installment transaction.
      final templateTags = await txn.query(
        'transaction_tags',
        columns: ['tag_id'],
        where: 'transaction_id = ?',
        whereArgs: [templateId],
      );
      final tagIds = templateTags.map((r) => r['tag_id'] as int).toList();

      final discountText = discountSatang > 0
          ? ' (ส่วนลด ${MoneyUtils.formatSatang(discountSatang, symbol: currencySymbol)})'
          : '';
      final notePrefix = baseNote.isNotEmpty ? '$baseNote — ' : '';
      final payoffNote = (customNote != null && customNote.trim().isNotEmpty)
          ? customNote.trim()
          : '${notePrefix}ปิดยอดก่อนกำหนด งวด $closedRangeLabel$discountText';

      // Step 3: Insert single posted early payoff transaction.
      final payoffTxId = await txn.insert('transactions', {
        'type': type,
        'amount_satang': payoffSatang,
        'note': payoffNote,
        'category_id': categoryId,
        'wallet_id': walletId,
        'transaction_at': payoffDate.millisecondsSinceEpoch,
        'scheduled_date': null,
        'status': TransactionStatus.posted.dbValue,
        'recurring_rule_id': null,
        'installment_group_id': installmentGroupId,
        'installment_index': null,
        'installment_total': totalCount,
        'is_early_payoff': 1,
        'payoff_discount_satang': discountSatang,
        'reminder_at': null,
        'created_at': nowMs,
        'updated_at': nowMs,
      });

      for (final tagId in tagIds.toSet()) {
        await txn.insert(
          'transaction_tags',
          {'transaction_id': payoffTxId, 'tag_id': tagId},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }

      return EarlyPayoffResult(
        payoffTransactionId: payoffTxId,
        cancelledTransactionIds: cancelledIds,
        remainingSatang: remainingSatang,
        discountSatang: discountSatang,
        payoffSatang: payoffSatang,
        closedRangeLabel: closedRangeLabel,
      );
    });
  }
}

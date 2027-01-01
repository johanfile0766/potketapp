import 'dart:convert';

import 'package:intl/intl.dart';

import '../database/db_helper.dart';
import '../models/analytics_models.dart';
import '../models/budget.dart';
import '../models/enums.dart';
import '../models/filter_preset.dart';
import '../models/money_utils.dart';
import '../models/transaction_record.dart';
import 'analytics_service.dart';
import 'installment_payoff_service.dart';

class AiExportOptions {
  const AiExportOptions({
    required this.format,
    required this.scope,
    this.customStart,
    this.customEnd,
    this.preset,
    this.includeCashflowDelta = true,
    this.includeBreakdowns = true,
    this.includeBudgets = true,
    this.includeInstallments = true,
    this.includeRawTransactions = true,
    this.maskWallets = false,
    this.stripNotes = false,
    this.currencySymbol = '฿',
  });

  final AiExportFormat format;
  final DateScope scope;
  final DateTime? customStart;
  final DateTime? customEnd;
  final FilterPreset? preset;
  final bool includeCashflowDelta;
  final bool includeBreakdowns;
  final bool includeBudgets;
  final bool includeInstallments;
  final bool includeRawTransactions;
  final bool maskWallets;
  final bool stripNotes;
  final String currencySymbol;
}

class AiExportOutput {
  const AiExportOutput({
    required this.content,
    required this.format,
    required this.transactionCount,
    required this.charCount,
    required this.estimatedTokens,
  });

  final String content;
  final AiExportFormat format;
  final int transactionCount;
  final int charCount;
  final int estimatedTokens;
}

class AiExportService {
  AiExportService(
    this._dbHelper,
    this._analyticsService,
    this._installmentService,
  );

  final DbHelper _dbHelper;
  final AnalyticsService _analyticsService;
  final InstallmentPayoffService _installmentService;

  Future<AiExportOutput> generate({
    required AiExportOptions options,
    DateTime? anchorDate,
    int weekStartDay = DateTime.monday,
    int monthStartDay = 1,
  }) async {
    final anchor = anchorDate ?? DateTime.now();
    final effectiveScope = options.preset?.dateScope ?? options.scope;
    final range = AnalyticsService.resolveRange(
      scope: effectiveScope,
      anchorDate: anchor,
      weekStartDay: weekStartDay,
      monthStartDay: monthStartDay,
      customStart: options.customStart,
      customEnd: options.customEnd,
    );

    final baseFilter = options.preset?.toTransactionFilter() ??
        TransactionFilter(dateScope: effectiveScope);
    final filter = baseFilter.copyWith(
      dateScope: effectiveScope,
      startAt: range?.startMs,
      endAt: range?.endMs,
      includeCancelled: false,
    );

    final transactions = await _dbHelper.queryTransactions(filter);
    final cashflow = await _dbHelper.queryCashflowSummary(filter);

    final expenseSnap = (options.includeCashflowDelta || options.includeBreakdowns)
        ? await _analyticsService.buildSnapshot(
            scope: effectiveScope,
            type: TransactionType.expense,
            anchorDate: anchor,
            comparisonMode: effectiveScope == DateScope.all
                ? ComparisonMode.none
                : ComparisonMode.previousPeriod,
            fairComparisonMode: FairComparisonMode.fullPeriod,
            weekStartDay: weekStartDay,
            monthStartDay: monthStartDay,
            customStart: options.customStart,
            customEnd: options.customEnd,
          )
        : null;

    final incomeSnap = (options.includeCashflowDelta || options.includeBreakdowns)
        ? await _analyticsService.buildSnapshot(
            scope: effectiveScope,
            type: TransactionType.income,
            anchorDate: anchor,
            comparisonMode: effectiveScope == DateScope.all
                ? ComparisonMode.none
                : ComparisonMode.previousPeriod,
            fairComparisonMode: FairComparisonMode.fullPeriod,
            weekStartDay: weekStartDay,
            monthStartDay: monthStartDay,
            customStart: options.customStart,
            customEnd: options.customEnd,
          )
        : null;

    final budgetProgressList = <BudgetProgress>[];
    if (options.includeBudgets) {
      final budgets = await _dbHelper.getBudgets(activeOnly: true);
      final categories = await _dbHelper.getCategories();
      final tags = await _dbHelper.getTags();
      final catMap = {for (final c in categories) c.id!: c};
      final tagMap = {for (final t in tags) t.id!: t};
      final monthRange = AnalyticsService.resolveRange(
        scope: DateScope.month,
        anchorDate: anchor,
        monthStartDay: monthStartDay,
      )!;

      for (final b in budgets) {
        final bStart = b.cycleType == BudgetCycleType.custom && b.startDate != null
            ? DateTime.fromMillisecondsSinceEpoch(b.startDate!)
            : monthRange.start;
        final bEnd = b.cycleType == BudgetCycleType.custom && b.endDate != null
            ? DateTime.fromMillisecondsSinceEpoch(b.endDate!)
            : monthRange.end;
        final usage = await _dbHelper.queryBudgetUsage(
          budget: b,
          startMs: bStart.millisecondsSinceEpoch,
          endMs: bEnd.millisecondsSinceEpoch,
        );
        final label = switch (b.scopeType) {
          BudgetScopeType.overall => 'งบรวมทั้งหมด',
          BudgetScopeType.category => catMap[b.scopeId]?.name ?? 'หมวดหมู่',
          BudgetScopeType.tag => '#${tagMap[b.scopeId]?.name ?? 'แท็ก'}',
        };
        final daysLeft = bEnd.difference(anchor).inDays + 1;
        budgetProgressList.add(
          BudgetProgress(
            budget: b,
            label: label,
            color: 0xFF2563EB,
            postedSatang: usage.postedSatang,
            scheduledSatang: usage.scheduledSatang,
            periodStart: bStart,
            periodEnd: bEnd,
            daysRemaining: daysLeft < 1 ? 1 : daysLeft,
          ),
        );
      }
    }

    final installments = options.includeInstallments
        ? (await _installmentService.getAllPlanSummaries())
            .where((p) => p.scheduledCount > 0)
            .toList()
        : const <InstallmentPlanSummary>[];

    // Privacy Masking map: Wallet A, Wallet B, ...
    final walletAliasMap = <int, String>{};
    if (options.maskWallets) {
      final walletIds = transactions.map((t) => t.walletId).toSet().toList()..sort();
      for (var i = 0; i < walletIds.length; i++) {
        walletAliasMap[walletIds[i]] = 'Wallet ${_alphaLabel(i)}';
      }
    }

    final content = switch (options.format) {
      AiExportFormat.markdown => buildMarkdownBundle(
          options: options,
          rangeLabel: range?.label ?? 'ทั้งหมด (Max)',
          cashflow: cashflow,
          expenseSnap: expenseSnap,
          incomeSnap: incomeSnap,
          budgets: budgetProgressList,
          installments: installments,
          transactions: transactions,
          walletAliasMap: walletAliasMap,
        ),
      AiExportFormat.json => buildCompactJson(
          options: options,
          rangeLabel: range?.label ?? 'ทั้งหมด (Max)',
          cashflow: cashflow,
          expenseSnap: expenseSnap,
          incomeSnap: incomeSnap,
          budgets: budgetProgressList,
          installments: installments,
          transactions: transactions,
          walletAliasMap: walletAliasMap,
        ),
      AiExportFormat.csv => buildCsv(
          options: options,
          transactions: transactions,
          walletAliasMap: walletAliasMap,
        ),
    };

    final chars = content.length;
    // Rough multilingual Thai+English heuristic (~3 chars/token for mixed Markdown/JSON).
    final estimatedTokens = (chars / 3).ceil();

    return AiExportOutput(
      content: content,
      format: options.format,
      transactionCount: transactions.length,
      charCount: chars,
      estimatedTokens: estimatedTokens,
    );
  }

  static String buildMarkdownBundle({
    required AiExportOptions options,
    required String rangeLabel,
    required CashflowSummary cashflow,
    AnalyticsSnapshot? expenseSnap,
    AnalyticsSnapshot? incomeSnap,
    required List<BudgetProgress> budgets,
    required List<InstallmentPlanSummary> installments,
    required List<TransactionRecord> transactions,
    required Map<int, String> walletAliasMap,
  }) {
    final sym = options.currencySymbol;
    final buf = StringBuffer()
      ..writeln('# Personal Finance AI Analysis Bundle')
      ..writeln('- **Period:** $rangeLabel')
      ..writeln('- **Currency:** $sym (amounts formatted cleanly from integer satang)')
      ..writeln('- **Privacy Masking:** wallets=${options.maskWallets}, strip_notes=${options.stripNotes}')
      ..writeln('- **Transactions Included:** ${transactions.length}')
      ..writeln()
      ..writeln('## Schema Notes')
      ..writeln('- All `cancelled` transactions (e.g. closed installments) are excluded.')
      ..writeln('- Tag breakdown sums every transaction per tag; Grand Total uses `DISTINCT transaction.id` (no double counting).')
      ..writeln('- Early payoff records have `is_early_payoff=true` and record the discount received.')
      ..writeln();

    if (options.includeCashflowDelta) {
      buf
        ..writeln('## 1. Cashflow Summary')
        ..writeln('| Metric | Current | Delta vs Prev |')
        ..writeln('| --- | ---: | --- |')
        ..writeln(
          '| รายรับ (Income) | ${MoneyUtils.formatSatang(cashflow.incomeSatang, symbol: sym)} | ${_formatDeltaText(incomeSnap?.grandTotalDelta, sym)} |',
        )
        ..writeln(
          '| รายจ่าย (Expense) | ${MoneyUtils.formatSatang(cashflow.expenseSatang, symbol: sym)} | ${_formatDeltaText(expenseSnap?.grandTotalDelta, sym)} |',
        )
        ..writeln(
          '| สุทธิ (Net) | ${MoneyUtils.formatSatang(cashflow.netSatang, symbol: sym, showSign: true)} | - |',
        )
        ..writeln();
    }

    if (options.includeBreakdowns && expenseSnap != null) {
      buf
        ..writeln('## 2. Expense Breakdown by Category')
        ..writeln('| Category | Amount | Share % | Tx Count | Delta |')
        ..writeln('| --- | ---: | ---: | ---: | --- |');
      for (final c in expenseSnap.categories) {
        buf.writeln(
          '| ${c.name} | ${MoneyUtils.formatSatang(c.amountSatang, symbol: sym)} | ${c.sharePercentUi.toStringAsFixed(1)}% | ${c.transactionCount} | ${_formatDeltaText(c.delta, sym)} |',
        );
      }
      buf.writeln();

      if (expenseSnap.tags.isNotEmpty) {
        buf
          ..writeln('### Expense Breakdown by Tag (Distinct Grand Total: ${MoneyUtils.formatSatang(expenseSnap.currentGrandTotalSatang, symbol: sym)})')
          ..writeln('| Tag | Amount | Tx Count | Delta |')
          ..writeln('| --- | ---: | ---: | --- |');
        for (final t in expenseSnap.tags) {
          buf.writeln(
            '| #${t.name} | ${MoneyUtils.formatSatang(t.amountSatang, symbol: sym)} | ${t.transactionCount} | ${_formatDeltaText(t.delta, sym)} |',
          );
        }
        buf.writeln();
      }
    }

    if (options.includeBudgets && budgets.isNotEmpty) {
      buf
        ..writeln('## 3. Budget Status')
        ..writeln('| Scope | Limit | Posted | Scheduled | Remaining | Daily Safe |')
        ..writeln('| --- | ---: | ---: | ---: | ---: | ---: |');
      for (final b in budgets) {
        buf.writeln(
          '| ${b.label} | ${MoneyUtils.formatSatang(b.budget.limitSatang, symbol: sym)} | ${MoneyUtils.formatSatang(b.postedSatang, symbol: sym)} | ${MoneyUtils.formatSatang(b.scheduledSatang, symbol: sym)} | ${MoneyUtils.formatSatang(b.remainingSatang, symbol: sym)} | ${MoneyUtils.formatSatang(b.dailyAllowanceSatang, symbol: sym)} |',
        );
      }
      buf.writeln();
    }

    if (options.includeInstallments && installments.isNotEmpty) {
      buf
        ..writeln('## 4. Remaining Installment Plans')
        ..writeln('| Plan | Progress | Remaining |')
        ..writeln('| --- | --- | ---: |');
      for (final p in installments) {
        final label = options.stripNotes ? 'Installment Plan' : p.title;
        buf.writeln(
          '| $label | ${p.postedCount}/${p.totalCount} posted (${p.scheduledCount} left) | ${MoneyUtils.formatSatang(p.remainingSatang, symbol: sym)} |',
        );
      }
      buf.writeln();
    }

    if (options.includeRawTransactions && transactions.isNotEmpty) {
      final fmt = DateFormat('yyyy-MM-dd HH:mm');
      buf
        ..writeln('## 5. Raw Transactions')
        ..writeln('| DateTime | Type | Amount | Category | Wallet | Tags | Status | Note |')
        ..writeln('| --- | --- | ---: | --- | --- | --- | --- | --- |');
      for (final tx in transactions) {
        final walletLabel = options.maskWallets
            ? (walletAliasMap[tx.walletId] ?? 'Wallet')
            : (tx.wallet?.name ?? '-');
        final noteLabel = options.stripNotes ? '' : tx.note.replaceAll('|', '/');
        final tagsLabel = tx.tags.map((t) => '#${t.name}').join(' ');
        final badge = tx.isEarlyPayoff
            ? 'early_payoff'
            : (tx.installmentBadge.isNotEmpty ? tx.installmentBadge : tx.status.dbValue);
        buf.writeln(
          '| ${fmt.format(DateTime.fromMillisecondsSinceEpoch(tx.transactionAt))} | ${tx.type.dbValue} | ${MoneyUtils.toPlainDecimal(tx.amountSatang)} | ${tx.category?.name ?? '-'} | $walletLabel | $tagsLabel | $badge | $noteLabel |',
        );
      }
      buf.writeln();
    }

    buf
      ..writeln('## Suggested Questions for AI')
      ..writeln('1. ช่วยวิเคราะห์ 3 หมวดหมู่ที่รายจ่ายพุ่งขึ้นมากที่สุดเทียบช่วงก่อน และเสนอจุดที่ลดค่าใช้จ่ายได้จริง')
      ..writeln('2. จากภาระงวดผ่อนและรายการ scheduled คงเหลือ ควรกันเงินสำรองเดือนละเท่าไรและวางแผนปิดยอดก้อนไหนก่อน?')
      ..writeln('3. ตรวจสอบงบประมาณที่เกินหรือใกล้เต็ม 100% พร้อมเสนอสัดส่วนงบใหม่ที่สมดุลขึ้นสำหรับเดือนหน้า');

    return buf.toString();
  }

  static String buildCompactJson({
    required AiExportOptions options,
    required String rangeLabel,
    required CashflowSummary cashflow,
    AnalyticsSnapshot? expenseSnap,
    AnalyticsSnapshot? incomeSnap,
    required List<BudgetProgress> budgets,
    required List<InstallmentPlanSummary> installments,
    required List<TransactionRecord> transactions,
    required Map<int, String> walletAliasMap,
  }) {
    final map = <String, Object?>{
      'period': rangeLabel,
      'masked_wallets': options.maskWallets,
      'notes_stripped': options.stripNotes,
      if (options.includeCashflowDelta)
        'cashflow': {
          'income': MoneyUtils.toPlainDecimal(cashflow.incomeSatang),
          'expense': MoneyUtils.toPlainDecimal(cashflow.expenseSatang),
          'net': MoneyUtils.toPlainDecimal(cashflow.netSatang),
          'income_prev': incomeSnap != null
              ? MoneyUtils.toPlainDecimal(incomeSnap.previousGrandTotalSatang)
              : null,
          'expense_prev': expenseSnap != null
              ? MoneyUtils.toPlainDecimal(expenseSnap.previousGrandTotalSatang)
              : null,
        },
      if (options.includeBreakdowns && expenseSnap != null)
        'expense_categories': expenseSnap.categories
            .map((c) => {
                  'name': c.name,
                  'amount': MoneyUtils.toPlainDecimal(c.amountSatang),
                  'share_pct': double.parse(c.sharePercentUi.toStringAsFixed(1)),
                  'count': c.transactionCount,
                  'prev': MoneyUtils.toPlainDecimal(c.previousSatang),
                })
            .toList(),
      if (options.includeBreakdowns && expenseSnap != null)
        'expense_tags': {
          'distinct_grand_total':
              MoneyUtils.toPlainDecimal(expenseSnap.currentGrandTotalSatang),
          'items': expenseSnap.tags
              .map((t) => {
                    'tag': t.name,
                    'amount': MoneyUtils.toPlainDecimal(t.amountSatang),
                    'count': t.transactionCount,
                  })
              .toList(),
        },
      if (options.includeBudgets)
        'budgets': budgets
            .map((b) => {
                  'label': b.label,
                  'limit': MoneyUtils.toPlainDecimal(b.budget.limitSatang),
                  'posted': MoneyUtils.toPlainDecimal(b.postedSatang),
                  'scheduled': MoneyUtils.toPlainDecimal(b.scheduledSatang),
                  'remaining': MoneyUtils.toPlainDecimal(b.remainingSatang),
                  'daily_safe': MoneyUtils.toPlainDecimal(b.dailyAllowanceSatang),
                })
            .toList(),
      if (options.includeInstallments)
        'installments': installments
            .map((p) => {
                  'title': options.stripNotes ? 'Installment Plan' : p.title,
                  'posted': p.postedCount,
                  'scheduled': p.scheduledCount,
                  'total': p.totalCount,
                  'remaining': MoneyUtils.toPlainDecimal(p.remainingSatang),
                })
            .toList(),
      if (options.includeRawTransactions)
        'transactions': transactions.map((tx) {
          final walletLabel = options.maskWallets
              ? (walletAliasMap[tx.walletId] ?? 'Wallet')
              : (tx.wallet?.name ?? '');
          return {
            'at': DateTime.fromMillisecondsSinceEpoch(tx.transactionAt)
                .toIso8601String(),
            'type': tx.type.dbValue,
            'amount': MoneyUtils.toPlainDecimal(tx.amountSatang),
            'cat': tx.category?.name ?? '',
            'wallet': walletLabel,
            'tags': tx.tags.map((t) => t.name).toList(),
            'status': tx.status.dbValue,
            if (tx.installmentBadge.isNotEmpty) 'inst': tx.installmentBadge,
            if (tx.isEarlyPayoff) 'early_payoff': true,
            if (!options.stripNotes && tx.note.isNotEmpty) 'note': tx.note,
          };
        }).toList(),
    };
    return jsonEncode(map);
  }

  static String buildCsv({
    required AiExportOptions options,
    required List<TransactionRecord> transactions,
    required Map<int, String> walletAliasMap,
  }) {
    final buf = StringBuffer()
      ..writeln('datetime,type,amount,category,wallet,tags,status,installment,early_payoff,note');
    final fmt = DateFormat('yyyy-MM-dd HH:mm');
    for (final tx in transactions) {
      final walletLabel = options.maskWallets
          ? (walletAliasMap[tx.walletId] ?? 'Wallet')
          : (tx.wallet?.name ?? '');
      final noteLabel = options.stripNotes ? '' : tx.note;
      final tagsLabel = tx.tags.map((t) => '#${t.name}').join(',');
      final row = [
        fmt.format(DateTime.fromMillisecondsSinceEpoch(tx.transactionAt)),
        tx.type.dbValue,
        MoneyUtils.toPlainDecimal(tx.amountSatang),
        tx.category?.name ?? '',
        walletLabel,
        tagsLabel,
        tx.status.dbValue,
        tx.installmentBadge,
        tx.isEarlyPayoff ? '1' : '0',
        noteLabel,
      ].map(_csvEscape).join(',');
      buf.writeln(row);
    }
    return buf.toString();
  }

  static String _csvEscape(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String _formatDeltaText(DeltaMetric? delta, String symbol) {
    if (delta == null) return '-';
    if (delta.isNew) {
      return 'ใหม่ (${MoneyUtils.formatSatang(delta.diffSatang, symbol: symbol, showSign: true)})';
    }
    final pct = delta.percentChangeUi ?? 0.0;
    final arrow = delta.isIncrease
        ? '▲'
        : (delta.isDecrease ? '▼' : '—');
    final pctText = '${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(1)}%';
    return '$arrow $pctText (${MoneyUtils.formatSatang(delta.diffSatang, symbol: symbol, showSign: true)})';
  }

  static String _alphaLabel(int index) {
    const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    if (index < letters.length) return letters[index];
    return 'W${index + 1}';
  }
}

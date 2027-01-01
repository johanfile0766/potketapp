import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../database/db_helper.dart';
import '../models/enums.dart';
import '../models/money_utils.dart';
import '../models/transaction_record.dart';
import '../providers/analytics_provider.dart';
import '../providers/app_settings_provider.dart';
import '../providers/budget_provider.dart';
import '../providers/finance_provider.dart';
import 'early_payoff_screen.dart';
import 'recurring_rules_screen.dart';
import 'transaction_form_screen.dart';

class TransactionDetailScreen extends StatefulWidget {
  const TransactionDetailScreen({super.key, required this.transactionId});

  final int transactionId;

  @override
  State<TransactionDetailScreen> createState() =>
      _TransactionDetailScreenState();
}

class _TransactionDetailScreenState extends State<TransactionDetailScreen> {
  TransactionRecord? _record;
  InstallmentPlanSummary? _plan;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = context.read<DbHelper>();
    final finance = context.read<FinanceProvider>();
    final record = await db.getTransactionById(widget.transactionId);
    InstallmentPlanSummary? plan;
    if (record?.installmentGroupId != null) {
      plan = await finance.installmentService
          .getPlanSummary(record!.installmentGroupId!);
    }
    if (mounted) {
      setState(() {
        _record = record;
        _plan = plan;
        _loading = false;
      });
    }
  }

  Future<void> _refreshAll() async {
    await _load();
    if (!mounted) return;
    await Future.wait([
      context.read<AnalyticsProvider>().refresh(),
      context.read<BudgetProvider>().refresh(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final sym = context.watch<AppSettingsProvider>().currencySymbol;
    final finance = context.read<FinanceProvider>();

    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final tx = _record;
    if (tx == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('รายละเอียดรายการ')),
        body: const Center(child: Text('ไม่พบรายการนี้')),
      );
    }

    final isIncome = tx.type == TransactionType.income;
    final dtFmt = DateFormat('EEEE d MMM yyyy • HH:mm', 'th');

    return Scaffold(
      appBar: AppBar(
        title: const Text('รายละเอียดรายการ'),
        actions: [
          IconButton(
            tooltip: 'แก้ไข',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final result = await Navigator.of(context).push<Object?>(
                MaterialPageRoute<Object?>(
                  builder: (_) => TransactionFormScreen(existing: tx),
                ),
              );
              if (result == 'converted') {
                if (mounted) Navigator.of(context).pop();
                return;
              }
              if (result == true) await _refreshAll();
            },
          ),
          IconButton(
            tooltip: 'ลบรายการ',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('ลบรายการ'),
                  content: const Text(
                    'ต้องการย้ายรายการนี้ไปถังขยะหรือไม่? (กู้คืนได้ภายใน 10 วัน)',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('ยกเลิก'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('ลบ'),
                    ),
                  ],
                ),
              );
              if (ok == true && tx.id != null) {
                final deletedId = tx.id!;
                final messenger = ScaffoldMessenger.of(context);
                final analytics = context.read<AnalyticsProvider>();
                final budgets = context.read<BudgetProvider>();
                await finance.deleteTransaction(deletedId);
                await Future.wait([analytics.refresh(), budgets.refresh()]);
                messenger.showSnackBar(
                  SnackBar(
                    content: const Text('ย้ายรายการไปถังขยะแล้ว (กู้คืนได้ 10 วัน)'),
                    action: SnackBarAction(
                      label: 'เลิกทำ',
                      onPressed: () async {
                        await finance.restoreTransaction(deletedId);
                        await Future.wait([analytics.refresh(), budgets.refresh()]);
                      },
                    ),
                  ),
                );
                if (mounted) Navigator.of(context).pop();
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Chip(
                        label: Text(tx.type.labelTh),
                        visualDensity: VisualDensity.compact,
                      ),
                      const SizedBox(width: 6),
                      Chip(
                        label: Text(tx.status.labelTh),
                        visualDensity: VisualDensity.compact,
                      ),
                      if (tx.isEarlyPayoff) ...[
                        const SizedBox(width: 6),
                        const Chip(
                          label: Text('ปิดยอดก่อนกำหนด'),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${isIncome ? '+' : '-'}${MoneyUtils.formatSatang(tx.amountSatang, symbol: sym)}',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: isIncome
                              ? const Color(0xFF16A34A)
                              : const Color(0xFFDC2626),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                  if (tx.isEarlyPayoff && tx.payoffDiscountSatang > 0)
                    Text(
                      'ส่วนลดปิดยอดที่ได้รับ: ${MoneyUtils.formatSatang(tx.payoffDiscountSatang, symbol: sym)}',
                      style: const TextStyle(
                        color: Color(0xFF0D9488),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  const Divider(height: 24),
                  _DetailRow('หมวดหมู่', tx.category?.name ?? '-'),
                  _DetailRow('กระเป๋าเงิน', tx.wallet?.name ?? '-'),
                  _DetailRow(
                    'วันที่เวลา',
                    dtFmt.format(DateTime.fromMillisecondsSinceEpoch(tx.transactionAt)),
                  ),
                  if (tx.installmentBadge.isNotEmpty)
                    _DetailRow('งวดผ่อน', tx.installmentBadge),
                  if (tx.note.isNotEmpty) _DetailRow('โน้ต', tx.note),
                  if (tx.tags.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: tx.tags
                            .map((t) => Chip(
                                  label: Text('#${t.name}'),
                                  visualDensity: VisualDensity.compact,
                                ))
                            .toList(),
                      ),
                    ),
                ],
              ),
            ),
          ),

          if (tx.status == TransactionStatus.scheduled) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () async {
                      await finance.markTransactionStatus(
                        tx.id!,
                        TransactionStatus.posted,
                      );
                      await _refreshAll();
                    },
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('ยืนยันจ่ายแล้ว'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await finance.markTransactionStatus(
                        tx.id!,
                        TransactionStatus.cancelled,
                      );
                      await _refreshAll();
                    },
                    icon: const Icon(Icons.skip_next_outlined),
                    label: const Text('ข้ามรอบนี้'),
                  ),
                ),
              ],
            ),
          ],

          if (_plan != null) ...[
            const SizedBox(height: 16),
            Card(
              elevation: 0,
              color: Theme.of(context)
                  .colorScheme
                  .secondaryContainer
                  .withValues(alpha: 0.45),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'สรุปแผนผ่อนชำระ: ${_plan!.title}',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    _DetailRow('จ่ายแล้ว (Posted)', '${_plan!.postedCount}/${_plan!.totalCount} งวด'),
                    _DetailRow('คงเหลือ (Scheduled)', '${_plan!.scheduledCount} งวด'),
                    _DetailRow('ยกเลิกแล้ว (Cancelled)', '${_plan!.cancelledCount} งวด'),
                    _DetailRow(
                      'ยอดคงเหลือ',
                      MoneyUtils.formatSatang(_plan!.remainingSatang, symbol: sym),
                    ),
                    if (_plan!.canEarlyPayoff) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () async {
                            final done = await Navigator.of(context).push<bool>(
                              MaterialPageRoute<bool>(
                                builder: (_) => EarlyPayoffScreen(
                                  installmentGroupId: _plan!.groupId,
                                ),
                              ),
                            );
                            if (done == true) await _refreshAll();
                          },
                          icon: const Icon(Icons.flash_on_outlined),
                          label: const Text('ปิดยอดผ่อนก่อนกำหนด (Early Payoff)'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ] else if (tx.recurringRuleId != null) ...[
            const SizedBox(height: 16),
            Card(
              elevation: 0,
              color: Theme.of(context)
                  .colorScheme
                  .primaryContainer
                  .withValues(alpha: 0.4),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'จัดการรายการทำซ้ำชุดนี้',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'แก้ไขยอด/โน้ต/หมวดทั้งชุด หรือลบรายการอนาคตทั้งหมดได้ในแตะเดียว',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => RecurringRulesScreen(
                                  initialRuleId: tx.recurringRuleId,
                                ),
                              ),
                            );
                            await _refreshAll();
                          },
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('แก้ไขกฎทำซ้ำ'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('ลบรายการอนาคตทั้งหมด?'),
                                content: const Text(
                                  'จะลบงวดรอจ่ายในอนาคตทั้งหมดของกฎนี้และหยุดสร้างรอบอัตโนมัติ (เก็บประวัติที่ผ่านมาไว้)',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('ยกเลิก'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('ลบอนาคตทั้งหมด'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true && mounted) {
                              final deleted = await finance.deleteRecurringFuture(
                                tx.recurringRuleId!,
                                deactivateRule: true,
                              );
                              if (mounted) {
                                await _refreshAll();
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('ลบรายการอนาคตแล้ว $deleted รายการ'),
                                    ),
                                  );
                                }
                              }
                            }
                          },
                          icon: const Icon(Icons.event_busy_outlined, size: 18),
                          label: const Text('ลบอนาคตทั้งหมด'),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFFDC2626),
                          ),
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('ลบรายการทำซ้ำทั้งชุด?'),
                                content: const Text(
                                  'จะลบกฎทำซ้ำและรายการทั้งหมดที่ผูกกับกฎนี้รวมประวัติที่ผ่านมา',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('ยกเลิก'),
                                  ),
                                  FilledButton(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFFDC2626),
                                    ),
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('ลบทั้งชุด'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true && mounted) {
                              await finance.deleteRecurringRuleAll(
                                tx.recurringRuleId!,
                                includePosted: true,
                              );
                              if (mounted) {
                                await Future.wait([
                                  context.read<AnalyticsProvider>().refresh(),
                                  context.read<BudgetProvider>().refresh(),
                                ]);
                                if (mounted) Navigator.of(context).pop();
                              }
                            }
                          },
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: const Text('ลบทั้งชุด'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

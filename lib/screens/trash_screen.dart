import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/app_icons.dart';
import '../models/enums.dart';
import '../models/money_utils.dart';
import '../providers/analytics_provider.dart';
import '../providers/app_settings_provider.dart';
import '../providers/budget_provider.dart';
import '../providers/finance_provider.dart';

class TrashScreen extends StatelessWidget {
  const TrashScreen({super.key});

  static int _daysLeft(int? deletedAtMs) {
    if (deletedAtMs == null) return 10;
    final expiresAt = DateTime.fromMillisecondsSinceEpoch(deletedAtMs)
        .add(const Duration(days: 10));
    final now = DateTime.now();
    if (!expiresAt.isAfter(now)) return 0;
    final diff = expiresAt.difference(now).inDays + 1;
    return diff.clamp(0, 10);
  }

  Future<void> _refreshAll(BuildContext context) async {
    await Future.wait([
      context.read<AnalyticsProvider>().refresh(),
      context.read<BudgetProvider>().refresh(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final sym = context.watch<AppSettingsProvider>().currencySymbol;
    final trashedTx = finance.trashedTransactions;
    final trashedBudgets = finance.trashedBudgets;
    final isEmpty = trashedTx.isEmpty && trashedBudgets.isEmpty;
    final fmt = DateFormat('d MMM yyyy', 'th');

    return Scaffold(
      appBar: AppBar(
        title: const Text('ถังขยะ (กู้คืนได้ 10 วัน)'),
        actions: [
          if (!isEmpty)
            TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('ล้างถังขยะทั้งหมด?'),
                    content: const Text(
                      'รายการและงบประมาณทั้งหมดในถังขยะจะถูกลบถาวร ไม่สามารถกู้คืนได้',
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
                        child: const Text('ลบถาวร'),
                      ),
                    ],
                  ),
                );
                if (ok == true && context.mounted) {
                  await finance.emptyAllTrash();
                  if (context.mounted) await _refreshAll(context);
                }
              },
              child: const Text(
                'ล้างทั้งหมด',
                style: TextStyle(color: Color(0xFFFF6B6B)),
              ),
            ),
        ],
      ),
      body: isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.delete_outline,
                    size: 56,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(height: 12),
                  const Text('ถังขยะว่างเปล่า'),
                  const SizedBox(height: 4),
                  Text(
                    'รายการหรืองบที่ลบจะเก็บไว้ให้กู้คืนได้ 10 วันก่อนลบทิ้งถาวร',
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (trashedTx.isNotEmpty) ...[
                  Text(
                    'รายการธุรกรรม (${trashedTx.length})',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  ...trashedTx.map((tx) {
                    final days = _daysLeft(tx.deletedAt);
                    final isIncome = tx.type == TransactionType.income;
                    return Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Color(tx.category?.color ?? 0xFF6366F1)
                              .withValues(alpha: 0.16),
                          child: AppIcons.buildGlyph(
                            tx.category?.icon ?? 'category',
                            color: Color(tx.category?.color ?? 0xFF6366F1),
                            size: 18,
                          ),
                        ),
                        title: Text(
                          tx.note.trim().isNotEmpty
                              ? tx.note.trim()
                              : (tx.category?.name ?? 'รายการ'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${fmt.format(DateTime.fromMillisecondsSinceEpoch(tx.transactionAt))} • ${isIncome ? '+' : '-'}${MoneyUtils.formatSatang(tx.amountSatang, symbol: sym)} • เหลือ $days วัน',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        trailing: Wrap(
                          spacing: 2,
                          children: [
                            IconButton(
                              tooltip: 'กู้คืน',
                              icon: const Icon(
                                Icons.restore_from_trash,
                                color: Color(0xFF2DD4BF),
                              ),
                              onPressed: () async {
                                await finance.restoreTransaction(tx.id!);
                                if (context.mounted) await _refreshAll(context);
                              },
                            ),
                            IconButton(
                              tooltip: 'ลบถาวร',
                              icon: const Icon(
                                Icons.delete_forever_outlined,
                                color: Color(0xFFFF6B6B),
                              ),
                              onPressed: () async {
                                await finance.permanentlyDeleteTransaction(tx.id!);
                                if (context.mounted) await _refreshAll(context);
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 16),
                ],
                if (trashedBudgets.isNotEmpty) ...[
                  Text(
                    'งบประมาณ (${trashedBudgets.length})',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  ...trashedBudgets.map((b) {
                    final days = _daysLeft(b.deletedAt);
                    return Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.savings_outlined),
                        ),
                        title: Text(b.scopeType.labelTh),
                        subtitle: Text(
                          'วงเงิน ${MoneyUtils.formatSatang(b.limitSatang, symbol: sym)} • เหลือ $days วัน',
                        ),
                        trailing: Wrap(
                          spacing: 2,
                          children: [
                            IconButton(
                              tooltip: 'กู้คืน',
                              icon: const Icon(
                                Icons.restore_from_trash,
                                color: Color(0xFF2DD4BF),
                              ),
                              onPressed: () async {
                                await finance.restoreBudget(b.id!);
                                if (context.mounted) await _refreshAll(context);
                              },
                            ),
                            IconButton(
                              tooltip: 'ลบถาวร',
                              icon: const Icon(
                                Icons.delete_forever_outlined,
                                color: Color(0xFFFF6B6B),
                              ),
                              onPressed: () async {
                                await finance.permanentlyDeleteBudget(b.id!);
                                if (context.mounted) await _refreshAll(context);
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ],
            ),
    );
  }
}

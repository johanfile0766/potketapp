import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/budget.dart';
import '../models/enums.dart';
import '../models/money_utils.dart';
import '../providers/app_settings_provider.dart';
import '../providers/budget_provider.dart';
import '../providers/finance_provider.dart';
import '../widgets/budget_card.dart';

class BudgetsScreen extends StatelessWidget {
  const BudgetsScreen({super.key});

  Future<void> _openBudgetDialog(
    BuildContext context, {
    BudgetModel? existing,
  }) async {
    final finance = context.read<FinanceProvider>();
    final budgetProvider = context.read<BudgetProvider>();
    final settings = context.read<AppSettingsProvider>();

    var scopeType = existing?.scopeType ?? BudgetScopeType.overall;
    int? scopeId = existing?.scopeId;
    var cycleType = existing?.cycleType ?? BudgetCycleType.monthly;
    DateTime customStart = existing?.startDate != null
        ? DateTime.fromMillisecondsSinceEpoch(existing!.startDate!)
        : DateTime(DateTime.now().year, DateTime.now().month, 1);
    DateTime customEnd = existing?.endDate != null
        ? DateTime.fromMillisecondsSinceEpoch(existing!.endDate!)
        : DateTime.now().add(const Duration(days: 30));

    final amountCtrl = TextEditingController(
      text: existing != null ? MoneyUtils.toPlainDecimal(existing.limitSatang) : '',
    );

    final expenseCats = finance.categoriesByType(TransactionType.expense);
    final tags = finance.tags;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final fmt = DateFormat('d MMM yyyy', 'th');
          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              16 + MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    existing == null ? 'ตั้งงบประมาณใหม่' : 'แก้ไขงบประมาณ',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<BudgetScopeType>(
                    initialValue: scopeType,
                    decoration: const InputDecoration(
                      labelText: 'ระดับงบประมาณ',
                      border: OutlineInputBorder(),
                    ),
                    items: BudgetScopeType.values
                        .map((s) => DropdownMenuItem(value: s, child: Text(s.labelTh)))
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        scopeType = v;
                        if (v == BudgetScopeType.category && expenseCats.isNotEmpty) {
                          scopeId = expenseCats.first.id;
                        } else if (v == BudgetScopeType.tag && tags.isNotEmpty) {
                          scopeId = tags.first.id;
                        } else {
                          scopeId = null;
                        }
                      });
                    },
                  ),
                  if (scopeType == BudgetScopeType.category && expenseCats.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: scopeId ?? expenseCats.first.id,
                      decoration: const InputDecoration(
                        labelText: 'หมวดหมู่รายจ่าย',
                        border: OutlineInputBorder(),
                      ),
                      items: expenseCats
                          .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                          .toList(),
                      onChanged: (v) => setState(() => scopeId = v),
                    ),
                  ],
                  if (scopeType == BudgetScopeType.tag && tags.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: scopeId ?? tags.first.id,
                      decoration: const InputDecoration(
                        labelText: 'แท็ก',
                        border: OutlineInputBorder(),
                      ),
                      items: tags
                          .map((t) => DropdownMenuItem(value: t.id, child: Text('#${t.name}')))
                          .toList(),
                      onChanged: (v) => setState(() => scopeId = v),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'วงเงินงบ (${settings.currencySymbol})',
                      border: const OutlineInputBorder(),
                      hintText: 'เช่น 10000.00',
                    ),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<BudgetCycleType>(
                    segments: BudgetCycleType.values
                        .map((c) => ButtonSegment(value: c, label: Text(c.labelTh)))
                        .toList(),
                    selected: {cycleType},
                    onSelectionChanged: (s) => setState(() => cycleType = s.first),
                  ),
                  if (cycleType == BudgetCycleType.custom) ...[
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final range = await showDateRangePicker(
                          context: ctx,
                          firstDate: DateTime(2015),
                          lastDate: DateTime(2040),
                          initialDateRange: DateTimeRange(
                            start: customStart,
                            end: customEnd,
                          ),
                        );
                        if (range != null) {
                          setState(() {
                            customStart = range.start;
                            customEnd = DateTime(
                              range.end.year,
                              range.end.month,
                              range.end.day,
                              23,
                              59,
                              59,
                              999,
                            );
                          });
                        }
                      },
                      icon: const Icon(Icons.date_range),
                      label: Text('${fmt.format(customStart)} – ${fmt.format(customEnd)}'),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () async {
                        final limitSatang = MoneyUtils.parseToSatang(
                          amountCtrl.text,
                          allowNegative: false,
                          allowZero: false,
                        );
                        if (limitSatang == null) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(content: Text('กรุณากรอกวงเงินให้ถูกต้อง')),
                          );
                          return;
                        }
                        await budgetProvider.saveBudget(
                          BudgetModel(
                            id: existing?.id,
                            scopeType: scopeType,
                            scopeId: scopeType == BudgetScopeType.overall ? null : scopeId,
                            limitSatang: limitSatang,
                            cycleType: cycleType,
                            startDate: cycleType == BudgetCycleType.custom
                                ? customStart.millisecondsSinceEpoch
                                : null,
                            endDate: cycleType == BudgetCycleType.custom
                                ? customEnd.millisecondsSinceEpoch
                                : null,
                            isActive: true,
                          ),
                        );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      },
                      child: const Text('บันทึกงบประมาณ'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    amountCtrl.dispose();
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('บันทึกงบประมาณแล้ว')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final budgetProvider = context.watch<BudgetProvider>();
    final sym = context.watch<AppSettingsProvider>().currencySymbol;

    return Scaffold(
      appBar: AppBar(
        title: const Text('งบประมาณ'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => budgetProvider.refresh(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => budgetProvider.refresh(),
        child: budgetProvider.loading
            ? const Center(child: CircularProgressIndicator())
            : budgetProvider.progressList.isEmpty
                ? ListView(
                    children: const [
                      SizedBox(height: 120),
                      Icon(Icons.pie_chart_outline, size: 56, color: Colors.grey),
                      SizedBox(height: 12),
                      Center(child: Text('ยังไม่ได้ตั้งงบประมาณ')),
                      SizedBox(height: 4),
                      Center(
                        child: Text(
                          'ตั้งงบรวม รายหมวด หรือรายแท็กเพื่อคุมค่าใช้จ่าย',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                    itemCount: budgetProvider.progressList.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final p = budgetProvider.progressList[i];
                      return BudgetCard(
                        progress: p,
                        currencySymbol: sym,
                        onEdit: () => _openBudgetDialog(context, existing: p.budget),
                        onDelete: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('ลบงบประมาณ'),
                              content: Text('ต้องการลบงบ "${p.label}" หรือไม่?'),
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
                          if (ok == true && p.budget.id != null) {
                            final deletedId = p.budget.id!;
                            final messenger = ScaffoldMessenger.of(context);
                            final finance = context.read<FinanceProvider>();
                            await budgetProvider.deleteBudget(deletedId);
                            await finance.refreshTrash();
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text('ย้ายงบ "${p.label}" ไปถังขยะแล้ว (10 วัน)'),
                                action: SnackBarAction(
                                  label: 'เลิกทำ',
                                  onPressed: () async {
                                    await budgetProvider.restoreBudget(deletedId);
                                    await finance.refreshTrash();
                                  },
                                ),
                              ),
                            );
                          }
                        },
                      );
                    },
                  ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openBudgetDialog(context),
        icon: const Icon(Icons.add),
        label: const Text('ตั้งงบใหม่'),
      ),
    );
  }
}

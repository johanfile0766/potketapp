import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/app_icons.dart';
import '../models/enums.dart';
import '../models/money_utils.dart';
import '../models/recurring_rule.dart';
import '../providers/analytics_provider.dart';
import '../providers/app_settings_provider.dart';
import '../providers/budget_provider.dart';
import '../providers/finance_provider.dart';
import '../widgets/amount_keypad_sheet.dart';

/// Dedicated screen to view, edit, pause/resume, delete future occurrences,
/// or delete an entire recurring rule in one tap.
class RecurringRulesScreen extends StatelessWidget {
  const RecurringRulesScreen({super.key, this.initialRuleId});

  final int? initialRuleId;

  Future<void> _refreshAll(BuildContext context) async {
    await Future.wait([
      context.read<AnalyticsProvider>().refresh(),
      context.read<BudgetProvider>().refresh(),
    ]);
  }

  static Future<void> openEditRuleSheet(
    BuildContext context,
    RecurringRuleSummary summary,
  ) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _EditRecurringRuleSheet(summary: summary),
    );
    if (saved == true && context.mounted) {
      await Future.wait([
        context.read<AnalyticsProvider>().refresh(),
        context.read<BudgetProvider>().refresh(),
      ]);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('อัปเดตกฎทำซ้ำแล้ว')),
        );
      }
    }
  }

  Future<void> _confirmDeleteFuture(
    BuildContext context,
    RecurringRuleSummary s,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ลบรายการอนาคตทั้งหมด?'),
        content: Text(
          'จะลบรายการรอจ่ายในอนาคต ${s.scheduledCount} รายการ และหยุดกฎทำซ้ำนี้ชั่วคราว\n(รายการ posted ที่ผ่านมาจะยังเก็บไว้)',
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
    if (ok == true && context.mounted && s.rule.id != null) {
      final deleted = await context.read<FinanceProvider>().deleteRecurringFuture(
            s.rule.id!,
            deactivateRule: true,
          );
      if (context.mounted) {
        await _refreshAll(context);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('ลบรายการอนาคตแล้ว $deleted รายการ')),
          );
        }
      }
    }
  }

  Future<void> _confirmDeleteAll(
    BuildContext context,
    RecurringRuleSummary s,
  ) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ลบกฎทำซ้ำนี้'),
        content: Text(
          'เลือกรูปแบบการลบสำหรับ "${s.rule.note.isNotEmpty ? s.rule.note : s.categoryName}"',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'future_only'),
            child: const Text('ลบกฎ + อนาคต (เก็บประวัติ)'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(ctx, 'all'),
            child: const Text('ลบทั้งชุดรวมประวัติ'),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted || s.rule.id == null) return;
    final deleted = await context.read<FinanceProvider>().deleteRecurringRuleAll(
          s.rule.id!,
          includePosted: choice == 'all',
        );
    if (context.mounted) {
      await _refreshAll(context);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ลบกฎทำซ้ำและรายการที่เกี่ยวข้อง $deleted รายการแล้ว')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final sym = context.watch<AppSettingsProvider>().currencySymbol;
    final rules = finance.recurringRuleSummaries;
    final fmt = DateFormat('d MMM yyyy', 'th');

    return Scaffold(
      appBar: AppBar(title: const Text('จัดการรายการทำซ้ำ')),
      body: rules.isEmpty
          ? const Center(child: Text('ยังไม่มีกฎรายการทำซ้ำ'))
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: rules.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final s = rules[i];
                final r = s.rule;
                final highlight = initialRuleId != null && r.id == initialRuleId;
                final isIncome = r.type == TransactionType.income;
                final color = Color(s.categoryColor);

                return Card(
                  elevation: 0,
                  color: highlight
                      ? Theme.of(context)
                          .colorScheme
                          .primaryContainer
                          .withValues(alpha: 0.45)
                      : Theme.of(context).colorScheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: highlight
                        ? BorderSide(
                            color: Theme.of(context).colorScheme.primary,
                            width: 1.5,
                          )
                        : BorderSide.none,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: color.withValues(alpha: 0.14),
                              child: AppIcons.buildGlyph(
                                s.categoryIcon,
                                color: color,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    r.note.trim().isNotEmpty
                                        ? r.note.trim()
                                        : s.categoryName,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    '${r.intervalType.describe(r.intervalValue)} • ${s.walletName}',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '${isIncome ? '+' : '-'}${MoneyUtils.formatSatang(r.amountSatang, symbol: sym)}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: isIncome
                                    ? const Color(0xFF16A34A)
                                    : const Color(0xFFDC2626),
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            Chip(
                              label: Text(r.isActive ? 'กำลังทำงาน' : 'หยุดชั่วคราว'),
                              visualDensity: VisualDensity.compact,
                            ),
                            Chip(
                              label: Text('ผ่านแล้ว ${s.postedCount}'),
                              visualDensity: VisualDensity.compact,
                            ),
                            Chip(
                              label: Text('รอจ่าย ${s.scheduledCount}'),
                              visualDensity: VisualDensity.compact,
                            ),
                            if (s.nextScheduledAt != null)
                              Chip(
                                label: Text(
                                  'ถัดไป: ${fmt.format(DateTime.fromMillisecondsSinceEpoch(s.nextScheduledAt!))}',
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () => openEditRuleSheet(context, s),
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('แก้ไข'),
                            ),
                            OutlinedButton.icon(
                              onPressed: r.id == null
                                  ? null
                                  : () => finance.toggleRecurringRuleActive(
                                        r.id!,
                                        !r.isActive,
                                      ),
                              icon: Icon(
                                r.isActive ? Icons.pause_outlined : Icons.play_arrow,
                                size: 16,
                              ),
                              label: Text(r.isActive ? 'หยุดชั่วคราว' : 'เปิดต่อ'),
                            ),
                            if (s.scheduledCount > 0)
                              OutlinedButton.icon(
                                onPressed: () => _confirmDeleteFuture(context, s),
                                icon: const Icon(Icons.event_busy_outlined, size: 16),
                                label: Text('ลบอนาคต (${s.scheduledCount})'),
                              ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFDC2626),
                              ),
                              onPressed: () => _confirmDeleteAll(context, s),
                              icon: const Icon(Icons.delete_outline, size: 16),
                              label: const Text('ลบทั้งชุด'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class _EditRecurringRuleSheet extends StatefulWidget {
  const _EditRecurringRuleSheet({required this.summary});

  final RecurringRuleSummary summary;

  @override
  State<_EditRecurringRuleSheet> createState() =>
      _EditRecurringRuleSheetState();
}

class _EditRecurringRuleSheetState extends State<_EditRecurringRuleSheet> {
  late TransactionType _type;
  late int _amountSatang;
  late final TextEditingController _noteCtrl;
  late int _categoryId;
  late int _walletId;
  late RecurrenceIntervalType _intervalType;
  late int _intervalValue;
  late bool _isActive;
  late ReminderOffsetOption _reminderOption;
  late final Set<int> _selectedTagIds;
  bool _applyToScheduled = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final r = widget.summary.rule;
    _type = r.type;
    _amountSatang = r.amountSatang;
    _noteCtrl = TextEditingController(text: r.note);
    _categoryId = r.categoryId;
    _walletId = r.walletId;
    _intervalType = r.intervalType;
    _intervalValue = r.intervalValue;
    _isActive = r.isActive;
    _reminderOption = ReminderOffsetOption.fromMinutes(r.reminderOffsetMinutes);
    _selectedTagIds = widget.summary.tagIds.toSet();
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || _amountSatang <= 0) return;
    setState(() => _saving = true);
    final finance = context.read<FinanceProvider>();
    try {
      await finance.updateRecurringRuleAndFuture(
        updatedRule: widget.summary.rule.copyWith(
          type: _type,
          amountSatang: _amountSatang,
          note: _noteCtrl.text.trim(),
          categoryId: _categoryId,
          walletId: _walletId,
          intervalType: _intervalType,
          intervalValue: _intervalValue,
          reminderOffsetMinutes: _reminderOption.minutes,
          clearReminderOffset: _reminderOption.minutes == null,
          isActive: _isActive,
        ),
        tagIds: _selectedTagIds.toList(),
        applyToScheduledRows: _applyToScheduled,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('บันทึกไม่สำเร็จ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final sym = context.watch<AppSettingsProvider>().currencySymbol;
    final cats = finance.categoriesByType(_type);
    if (!cats.any((c) => c.id == _categoryId)) {
      _categoryId = cats.first.id!;
    }
    final wallets = finance.allWallets;
    if (!wallets.any((w) => w.id == _walletId)) {
      _walletId = wallets.first.id!;
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'แก้ไขกฎทำซ้ำ',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<TransactionType>(
              segments: const [
                ButtonSegment(value: TransactionType.expense, label: Text('รายจ่าย')),
                ButtonSegment(value: TransactionType.income, label: Text('รายรับ')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: () async {
                final val = await AmountKeypadSheet.show(
                  context,
                  initialSatang: _amountSatang,
                  currencySymbol: sym,
                  title: 'จำนวนเงินต่อรอบ',
                );
                if (val != null) setState(() => _amountSatang = val);
              },
              borderRadius: BorderRadius.circular(12),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'จำนวนเงินต่อรอบ',
                  border: OutlineInputBorder(),
                ),
                child: Row(
                  children: [
                    Text(
                      MoneyUtils.formatSatang(_amountSatang, symbol: sym),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const Spacer(),
                    const Icon(Icons.dialpad, size: 18),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'โน้ต / ชื่อรายการ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<int>(
              initialValue: _categoryId,
              decoration: const InputDecoration(
                labelText: 'หมวดหมู่',
                border: OutlineInputBorder(),
              ),
              items: cats
                  .map((c) => DropdownMenuItem(value: c.id, child: Text(c.name)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _categoryId = v);
              },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<int>(
              initialValue: _walletId,
              decoration: const InputDecoration(
                labelText: 'กระเป๋าเงิน',
                border: OutlineInputBorder(),
              ),
              items: wallets
                  .map((w) => DropdownMenuItem(value: w.id, child: Text(w.name)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _walletId = v);
              },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<RecurrenceIntervalType>(
              initialValue: _intervalType,
              decoration: const InputDecoration(
                labelText: 'รอบการทำซ้ำ (เปลี่ยนแล้วจะสร้างรอบใหม่แทน)',
                border: OutlineInputBorder(),
              ),
              items: RecurrenceIntervalType.values
                  .map((i) => DropdownMenuItem(value: i, child: Text(i.labelTh)))
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _intervalType = v;
                  _intervalValue = v.minValue;
                });
              },
            ),
            if (_intervalType.hasCustomValue) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(_intervalType.describe(_intervalValue)),
                  Expanded(
                    child: Slider(
                      value: _intervalValue.toDouble(),
                      min: _intervalType.minValue.toDouble(),
                      max: _intervalType.maxValue.toDouble(),
                      divisions: _intervalType.maxValue - _intervalType.minValue,
                      label: '$_intervalValue',
                      onChanged: (v) => setState(() => _intervalValue = v.round()),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            DropdownButtonFormField<ReminderOffsetOption>(
              initialValue: _reminderOption,
              decoration: const InputDecoration(
                labelText: 'การแจ้งเตือน',
                border: OutlineInputBorder(),
              ),
              items: ReminderOffsetOption.values
                  .map((r) => DropdownMenuItem(value: r, child: Text(r.labelTh)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _reminderOption = v);
              },
            ),
            if (finance.tags.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('แท็ก', style: Theme.of(context).textTheme.labelMedium),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: finance.tags.map((t) {
                  final selected = _selectedTagIds.contains(t.id);
                  return FilterChip(
                    label: Text('#${t.name}'),
                    selected: selected,
                    onSelected: (v) => setState(() {
                      if (v && t.id != null) {
                        _selectedTagIds.add(t.id!);
                      } else {
                        _selectedTagIds.remove(t.id);
                      }
                    }),
                  );
                }).toList(),
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('เปิดใช้งานการสร้างรอบอัตโนมัติ'),
              value: _isActive,
              onChanged: (v) => setState(() => _isActive = v),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'อัปเดตรายการรอจ่ายในอนาคตทั้งหมด (${widget.summary.scheduledCount} รายการ)',
              ),
              subtitle: const Text('ไม่แก้ไขรายการ posted ที่ผ่านมาแล้ว'),
              value: _applyToScheduled,
              onChanged: (v) => setState(() => _applyToScheduled = v ?? true),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: (_saving || _amountSatang <= 0) ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: const Text('บันทึกการแก้ไข'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

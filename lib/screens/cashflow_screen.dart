import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/enums.dart';
import '../models/filter_preset.dart';
import '../models/money_utils.dart';
import '../models/transaction_record.dart';
import '../providers/analytics_provider.dart';
import '../providers/app_settings_provider.dart';
import '../providers/budget_provider.dart';
import '../providers/finance_provider.dart';
import '../services/smart_entry_service.dart';
import '../widgets/cashflow_summary_card.dart';
import '../widgets/filter_sheet.dart';
import '../widgets/period_selector_bar.dart';
import '../widgets/transaction_tile.dart';
import 'installment_plans_screen.dart';
import 'recurring_rules_screen.dart';
import 'transaction_detail_screen.dart';
import 'transaction_form_screen.dart';

class CashflowScreen extends StatefulWidget {
  const CashflowScreen({super.key});

  @override
  State<CashflowScreen> createState() => _CashflowScreenState();
}

class _CashflowScreenState extends State<CashflowScreen> {
  final TextEditingController _smartCtrl = TextEditingController();
  bool _showSmartExamples = false;
  bool _selectionMode = false;
  final Set<int> _selectedIds = {};

  @override
  void dispose() {
    _smartCtrl.dispose();
    super.dispose();
  }

  void _submitSmartEntry(FinanceProvider finance) {
    final raw = _smartCtrl.text.trim();
    if (raw.isEmpty) return;
    final parsed = SmartEntryService.parse(
      rawInput: raw,
      wallets: finance.wallets,
      categories: finance.categories,
      tags: finance.tags,
      autoRules: finance.autoRules,
    );
    _smartCtrl.clear();
    setState(() => _showSmartExamples = false);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TransactionFormScreen(prefill: parsed),
      ),
    );
  }

  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  void _toggleSelect(int id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) _selectionMode = false;
      } else {
        _selectionMode = true;
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _confirmBulkDelete(FinanceProvider finance) async {
    final ids = _selectedIds.toList();
    if (ids.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('ย้าย ${ids.length} รายการไปถังขยะ?'),
        content: const Text(
          'รายการที่เลือกจะเก็บไว้ในถังขยะให้กู้คืนได้ 10 วันก่อนลบทิ้งถาวร',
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
            child: Text('ลบ ${ids.length} รายการ'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final analytics = context.read<AnalyticsProvider>();
    final budgets = context.read<BudgetProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await finance.bulkDeleteTransactions(ids);
    if (!mounted) return;
    await Future.wait([analytics.refresh(), budgets.refresh()]);
    _exitSelection();
    messenger.showSnackBar(
      SnackBar(
        content: Text('ย้ายไปถังขยะแล้ว $deleted รายการ (กู้คืนได้ 10 วัน)'),
        action: SnackBarAction(
          label: 'เลิกทำ',
          onPressed: () async {
            await finance.restoreTransactions(ids);
            await Future.wait([analytics.refresh(), budgets.refresh()]);
          },
        ),
      ),
    );
  }

  Future<void> _pickCustomRange(
    BuildContext context,
    FinanceProvider finance,
  ) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year + 5),
      initialDateRange: DateTimeRange(
        start: finance.customStart ?? DateTime(now.year, now.month, 1),
        end: finance.customEnd ?? now,
      ),
    );
    if (picked != null) {
      await finance.setDateScope(
        DateScope.custom,
        customStart: picked.start,
        customEnd: picked.end,
      );
    }
  }

  Map<String, List<TransactionRecord>> _groupByDate(
    List<TransactionRecord> records,
  ) {
    final grouped = <String, List<TransactionRecord>>{};
    final fmt = DateFormat('EEE d MMM yyyy', 'th');
    for (final tx in records) {
      final dt = DateTime.fromMillisecondsSinceEpoch(tx.transactionAt);
      final key = fmt.format(dt);
      grouped.putIfAbsent(key, () => []).add(tx);
    }
    return grouped;
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final settings = context.watch<AppSettingsProvider>();
    final sym = settings.currencySymbol;
    final range = finance.activeRange;
    final grouped = _groupByDate(finance.transactions);
    final activeFilter = finance.filter;
    final hasExtraFilter = activeFilter.hasActiveFilters;
    final isFutureTab = finance.feedTabMode == FeedTabMode.future;
    final allVisibleIds =
        finance.transactions.map((t) => t.id).whereType<int>().toList();

    return Scaffold(
      appBar: _selectionMode
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close),
                onPressed: _exitSelection,
              ),
              title: Text('เลือกแล้ว ${_selectedIds.length} รายการ'),
              actions: [
                TextButton(
                  onPressed: allVisibleIds.isEmpty
                      ? null
                      : () {
                          setState(() {
                            if (_selectedIds.length == allVisibleIds.length) {
                              _selectedIds.clear();
                            } else {
                              _selectedIds
                                ..clear()
                                ..addAll(allVisibleIds);
                            }
                          });
                        },
                  child: Text(
                    allVisibleIds.isNotEmpty &&
                            _selectedIds.length == allVisibleIds.length
                        ? 'ไม่เลือกทั้งหมด'
                        : 'เลือกทั้งหมด',
                  ),
                ),
                IconButton(
                  tooltip: 'ลบรายการที่เลือก',
                  icon: const Icon(Icons.delete_outline, color: Color(0xFFDC2626)),
                  onPressed: _selectedIds.isEmpty
                      ? null
                      : () => _confirmBulkDelete(finance),
                ),
              ],
            )
          : AppBar(
              title: const Text('รายการและกระแสเงินสด'),
              actions: [
                IconButton(
                  tooltip: 'เลือกหลายรายการเพื่อลบ',
                  icon: const Icon(Icons.checklist_outlined),
                  onPressed: finance.transactions.isEmpty
                      ? null
                      : () => setState(() => _selectionMode = true),
                ),
                IconButton(
                  tooltip: 'จัดการรายการทำซ้ำ',
                  icon: const Icon(Icons.repeat_outlined),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const RecurringRulesScreen(),
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: 'แผนผ่อนชำระทั้งหมด',
                  icon: const Icon(Icons.credit_score_outlined),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const InstallmentPlansScreen(),
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: 'กรองและค้นหา',
                  icon: Badge(
                    isLabelVisible: hasExtraFilter,
                    child: const Icon(Icons.tune),
                  ),
                  onPressed: () {
                    FilterSheet.show(
                      context,
                      initialFilter: activeFilter,
                      wallets: finance.allWallets,
                      categories: finance.categories,
                      tags: finance.tags,
                      onApply: (f) => finance.applyFilter(f),
                      onSavePreset: (name, f) async {
                        await finance.saveFilterPreset(
                          FilterPreset(
                            name: name,
                            queryText: f.queryText,
                            typeFilter: f.typeFilter?.dbValue ?? 'all',
                            walletIds: f.walletIds,
                            categoryIds: f.categoryIds,
                            tagIds: f.tagIds,
                            tagLogic: f.tagLogic,
                            recurrenceFilter: f.recurrenceFilter,
                            dateScope: f.dateScope,
                            sortOrder: finance.filterPresets.length,
                            createdAt: DateTime.now().millisecondsSinceEpoch,
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            ),
      body: RefreshIndicator(
        onRefresh: () async {
          _exitSelection();
          await finance.loadAll();
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            if (!_selectionMode) ...[
              // Quick Smart-Bar: single-line fast entry with clickable examples
              Container(
                padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.bolt_rounded,
                          size: 18,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: _smartCtrl,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _submitSmartEntry(finance),
                            decoration: const InputDecoration(
                              isDense: true,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              hintText: 'พิมพ์ด่วน: ข้าวเที่ยง 65 #งาน scb',
                              contentPadding: EdgeInsets.symmetric(vertical: 8),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'ดูตัวอย่างการพิมพ์',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            _showSmartExamples
                                ? Icons.expand_less
                                : Icons.help_outline,
                            size: 18,
                          ),
                          onPressed: () => setState(
                            () => _showSmartExamples = !_showSmartExamples,
                          ),
                        ),
                        IconButton.filledTonal(
                          tooltip: 'แยกข้อมูลลงฟอร์มบันทึก',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _submitSmartEntry(finance),
                          icon: const Icon(Icons.arrow_forward, size: 18),
                        ),
                      ],
                    ),
                    if (_showSmartExamples)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'แตะตัวอย่างเพื่อลองวาง (รองรับ + สำหรับรายรับ, #แท็ก, ชื่อกระเป๋า/scb/cash/credit):',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: SmartEntryService.sampleInputs.map((s) {
                                return ActionChip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(s, style: const TextStyle(fontSize: 11)),
                                  onPressed: () {
                                    _smartCtrl.text = s;
                                    _smartCtrl.selection = TextSelection.collapsed(
                                      offset: s.length,
                                    );
                                  },
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            // Feed Tab Switch: default shows strictly up to today; Future requires explicit tap.
            SegmentedButton<FeedTabMode>(
              segments: [
                const ButtonSegment(
                  value: FeedTabMode.upToToday,
                  icon: Icon(Icons.today_outlined, size: 18),
                  label: Text('ถึงวันนี้'),
                ),
                ButtonSegment(
                  value: FeedTabMode.future,
                  icon: const Icon(Icons.schedule_outlined, size: 18),
                  label: Text(
                    finance.futureCount > 0
                        ? 'อนาคต (${finance.futureCount})'
                        : 'อนาคต',
                  ),
                ),
              ],
              selected: {finance.feedTabMode},
              onSelectionChanged: (s) {
                _exitSelection();
                finance.setFeedTabMode(s.first);
              },
            ),
            const SizedBox(height: 12),
            CashflowSummaryCard(
              summary: finance.summary,
              currencySymbol: sym,
              periodLabel: isFutureTab
                  ? 'รายการอนาคต / รอจ่ายทั้งหมด'
                  : (range?.label ?? 'ทั้งหมด (ถึงวันนี้)'),
            ),
            if (!isFutureTab) ...[
              const SizedBox(height: 12),
              PeriodSelectorBar(
                selectedScope: activeFilter.dateScope,
                scopes: const [
                  DateScope.all,
                  DateScope.week,
                  DateScope.month,
                  DateScope.year,
                  DateScope.custom,
                ],
                periodLabel: range?.label ?? 'ทั้งหมด (ถึงวันนี้)',
                onSelectScope: (scope) {
                  _exitSelection();
                  if (scope == DateScope.custom) {
                    _pickCustomRange(context, finance);
                  } else {
                    finance.setDateScope(scope);
                  }
                },
                onPrevious: () {
                  _exitSelection();
                  finance.shiftPeriod(-1);
                },
                onNext: () {
                  _exitSelection();
                  finance.shiftPeriod(1);
                },
                onPickCustomRange: () {
                  _exitSelection();
                  _pickCustomRange(context, finance);
                },
              ),
            ],
            if (finance.filterPresets.isNotEmpty) ...[
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: finance.filterPresets.map((preset) {
                    final selected = finance.activePresetId == preset.id;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        avatar: Icon(
                          Icons.bookmark,
                          size: 16,
                          color: selected
                              ? Theme.of(context).colorScheme.onPrimaryContainer
                              : Theme.of(context).colorScheme.primary,
                        ),
                        label: Text(preset.name),
                        backgroundColor: selected
                            ? Theme.of(context).colorScheme.primaryContainer
                            : null,
                        onPressed: () {
                          _exitSelection();
                          if (selected) {
                            finance.resetFilters();
                          } else {
                            finance.applyPreset(preset);
                          }
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
            if (hasExtraFilter) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (activeFilter.queryText.trim().isNotEmpty)
                    Chip(
                      label: Text('โน้ต: "${activeFilter.queryText}"'),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (activeFilter.typeFilter != null)
                    Chip(
                      label: Text(activeFilter.typeFilter!.labelTh),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (activeFilter.tagIds.length >= 2)
                    ActionChip(
                      label: Text('แท็ก: ${activeFilter.tagLogic.dbValue}'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        final next = activeFilter.tagLogic == TagFilterLogic.and
                            ? TagFilterLogic.or
                            : TagFilterLogic.and;
                        finance.applyFilter(activeFilter.copyWith(tagLogic: next));
                      },
                    ),
                  if (activeFilter.recurrenceFilter != RecurrenceFilter.all)
                    Chip(
                      label: Text(activeFilter.recurrenceFilter.labelTh),
                      visualDensity: VisualDensity.compact,
                    ),
                  TextButton.icon(
                    onPressed: () {
                      _exitSelection();
                      finance.resetFilters();
                    },
                    icon: const Icon(Icons.close, size: 16),
                    label: const Text('ล้างตัวกรอง'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            if (finance.loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (grouped.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  children: [
                    Icon(
                      isFutureTab
                          ? Icons.event_available_outlined
                          : Icons.receipt_long_outlined,
                      size: 56,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isFutureTab
                          ? 'ไม่มีรายการอนาคตหรือรอจ่าย'
                          : 'ยังไม่มีรายการจนถึงวันนี้',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isFutureTab
                          ? 'รายการทำซ้ำหรืองวดผ่อนที่ยังไม่ถึงกำหนดจะแสดงในแท็บนี้'
                          : 'กดปุ่ม + เพื่อบันทึกรายรับ รายจ่าย หรือแผนผ่อน',
                      style: Theme.of(context).textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              )
            else
              for (final entry in grouped.entries) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
                  child: Row(
                    children: [
                      Text(
                        entry.key,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const Spacer(),
                      Text(
                        _dailyNetLabel(entry.value, sym),
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                      ),
                    ],
                  ),
                ),
                Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < entry.value.length; i++) ...[
                        Builder(
                          builder: (context) {
                            final tx = entry.value[i];
                            final txId = tx.id!;
                            final selected = _selectedIds.contains(txId);
                            return InkWell(
                              onLongPress: () => _toggleSelect(txId),
                              borderRadius: BorderRadius.circular(14),
                              child: Row(
                                children: [
                                  if (_selectionMode)
                                    Checkbox(
                                      value: selected,
                                      onChanged: (_) => _toggleSelect(txId),
                                    ),
                                  Expanded(
                                    child: TransactionTile(
                                      record: tx,
                                      currencySymbol: sym,
                                      onTap: () {
                                        if (_selectionMode) {
                                          _toggleSelect(txId);
                                        } else {
                                          Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  TransactionDetailScreen(
                                                transactionId: txId,
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                        if (i < entry.value.length - 1)
                          const Divider(height: 1, indent: 64),
                      ],
                    ],
                  ),
                ),
              ],
          ],
        ),
      ),
      floatingActionButton: _selectionMode
          ? FloatingActionButton.extended(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              onPressed: _selectedIds.isEmpty
                  ? null
                  : () => _confirmBulkDelete(finance),
              icon: const Icon(Icons.delete_outline),
              label: Text('ลบ ${_selectedIds.length} รายการ'),
            )
          : FloatingActionButton.extended(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const TransactionFormScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.add),
              label: const Text('บันทึก'),
            ),
    );
  }

  static String _dailyNetLabel(List<TransactionRecord> list, String sym) {
    final net = list.fold<int>(0, (sum, tx) {
      if (tx.status == TransactionStatus.cancelled) return sum;
      return tx.type == TransactionType.income
          ? sum + tx.amountSatang
          : sum - tx.amountSatang;
    });
    return MoneyUtils.formatSatang(net, symbol: sym, showSign: true);
  }
}

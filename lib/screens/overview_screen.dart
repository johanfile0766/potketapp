import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_icons.dart';
import '../models/enums.dart';
import '../models/filter_preset.dart';
import '../models/money_utils.dart';
import '../providers/analytics_provider.dart';
import '../providers/app_settings_provider.dart';
import '../widgets/analytics_charts.dart';
import '../widgets/delta_badge.dart';
import '../widgets/period_selector_bar.dart';
import 'drilldown_transactions_screen.dart';

class OverviewScreen extends StatelessWidget {
  const OverviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final analytics = context.watch<AnalyticsProvider>();
    final settings = context.watch<AppSettingsProvider>();
    final sym = settings.currencySymbol;
    final snap = analytics.snapshot;
    final isMaxScope = analytics.scope == DateScope.all;

    return Scaffold(
      appBar: AppBar(
        title: const Text('ภาพรวม / วิเคราะห์'),
        actions: [
          IconButton(
            tooltip: 'รีเฟรช',
            icon: const Icon(Icons.refresh),
            onPressed: () => analytics.refresh(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => analytics.refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            // Dual Expense/Income summary toggle pills matching Screenshot 3
            Row(
              children: [
                Expanded(
                  child: _TypeSummaryPill(
                    label: 'รายจ่าย',
                    amountText: snap != null
                        ? '-${MoneyUtils.formatSatang(snap.expenseSummary.expenseSatang, symbol: sym)}'
                        : '-',
                    color: const Color(0xFFFF6B6B),
                    selected: analytics.type == TransactionType.expense,
                    onTap: () => analytics.setType(TransactionType.expense),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _TypeSummaryPill(
                    label: 'รายรับ',
                    amountText: snap != null
                        ? '+${MoneyUtils.formatSatang(snap.incomeSummary.incomeSatang, symbol: sym)}'
                        : '-',
                    color: const Color(0xFF2ED573),
                    selected: analytics.type == TransactionType.income,
                    onTap: () => analytics.setType(TransactionType.income),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SegmentedButton<AnalyticsChartMode>(
              segments: AnalyticsChartMode.values
                  .map((m) => ButtonSegment(value: m, label: Text(m.labelTh)))
                  .toList(),
              selected: {analytics.chartMode},
              onSelectionChanged: (s) => analytics.setChartMode(s.first),
            ),
            const SizedBox(height: 12),

            // Chart Card + Grand Total Delta
            Card(
              elevation: 0,
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    if (snap != null) ...[
                      Row(
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'ยอดรวมสุทธิ (${snap.type.labelTh})',
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              Text(
                                MoneyUtils.formatSatang(
                                  snap.currentGrandTotalSatang,
                                  symbol: sym,
                                ),
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          if (snap.grandTotalDelta != null)
                            DeltaBadge(
                              delta: snap.grandTotalDelta!,
                              currencySymbol: sym,
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      AnalyticsChartCard(
                        snapshot: snap,
                        chartMode: analytics.chartMode,
                        currencySymbol: sym,
                        onTapCategory: (cat) {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => DrilldownTransactionsScreen(
                                title: cat.name,
                                filter: TransactionFilter(
                                  typeFilter: snap.type,
                                  categoryIds: [cat.categoryId],
                                  dateScope: snap.scope,
                                  startAt: snap.currentRange?.startMs,
                                  endAt: snap.currentRange?.endMs,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ] else
                      const SizedBox(
                        height: 200,
                        child: Center(child: CircularProgressIndicator()),
                      ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),

            // MoM / YoY Delta Comparison controls (automatically hidden for Max scope)
            if (!isMaxScope)
              Card(
                elevation: 0,
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'เปรียบเทียบช่วงก่อนหน้า (Delta)',
                        style: Theme.of(context)
                            .textTheme
                            .labelLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: ComparisonMode.values.map((m) {
                          return ChoiceChip(
                            label: Text(m.labelTh),
                            selected: analytics.comparisonMode == m,
                            onSelected: (_) => analytics.setComparisonMode(m),
                            visualDensity: VisualDensity.compact,
                          );
                        }).toList(),
                      ),
                      if (analytics.comparisonMode != ComparisonMode.none) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          children: FairComparisonMode.values.map((fm) {
                            return ChoiceChip(
                              label: Text(fm.labelTh),
                              selected: analytics.fairComparisonMode == fm,
                              onSelected: (_) =>
                                  analytics.setFairComparisonMode(fm),
                              visualDensity: VisualDensity.compact,
                            );
                          }).toList(),
                        ),
                        if (snap?.comparisonRange != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              'เทียบกับ: ${snap!.comparisonRange!.label}',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),

            const SizedBox(height: 14),

            // Middle period selector bar
            PeriodSelectorBar(
              selectedScope: analytics.scope,
              scopes: const [
                DateScope.week,
                DateScope.month,
                DateScope.year,
                DateScope.all,
              ],
              periodLabel: snap?.currentRange?.label ?? 'ทั้งหมด (Max)',
              onSelectScope: (s) => analytics.setScope(s),
              onPrevious: () => analytics.shiftPeriod(-1),
              onNext: () => analytics.shiftPeriod(1),
            ),

            const SizedBox(height: 14),

            // Category Breakdown
            Text(
              'สรุปตามหมวดหมู่',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (snap == null || snap.categories.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: Text('ไม่มีรายการหมวดหมู่ในช่วงนี้')),
                ),
              )
            else
              Card(
                elevation: 0,
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < snap.categories.length; i++) ...[
                      Builder(
                        builder: (context) {
                          final item = snap.categories[i];
                          final cColor = Color(item.color);
                          return ListTile(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => DrilldownTransactionsScreen(
                                    title: item.name,
                                    filter: TransactionFilter(
                                      typeFilter: snap.type,
                                      categoryIds: [item.categoryId],
                                      dateScope: snap.scope,
                                      startAt: snap.currentRange?.startMs,
                                      endAt: snap.currentRange?.endMs,
                                    ),
                                  ),
                                ),
                              );
                            },
                            leading: CircleAvatar(
                              backgroundColor: cColor.withValues(alpha: 0.14),
                              child: AppIcons.buildGlyph(
                                item.icon,
                                color: cColor,
                                size: 20,
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.name,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ),
                                Text(
                                  MoneyUtils.formatSatang(
                                    item.amountSatang,
                                    symbol: sym,
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: 4),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    value: (item.sharePercentUi / 100.0).clamp(0.0, 1.0),
                                    minHeight: 5,
                                    color: cColor,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Text(
                                      '${item.sharePercentUi.toStringAsFixed(1)}% • ${item.transactionCount} รายการ',
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                    const Spacer(),
                                    if (item.delta != null)
                                      DeltaBadge(
                                        delta: item.delta!,
                                        currencySymbol: sym,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      if (i < snap.categories.length - 1)
                        const Divider(height: 1, indent: 68),
                    ],
                  ],
                ),
              ),

            const SizedBox(height: 20),

            // Tag Breakdown (with explicit note about distinct Grand Total)
            Row(
              children: [
                Text(
                  'สรุปตามแท็ก (Tag Breakdown)',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            if (snap != null)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 8),
                child: Text(
                  'รายการที่มีหลายแท็กจะแสดงยอดเต็มในแต่ละแท็ก แต่ยอดรวมสุทธิ (${MoneyUtils.formatSatang(snap.currentGrandTotalSatang, symbol: sym)}) นับจากรายการที่ไม่ซ้ำเท่านั้น',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            if (snap == null || snap.tags.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: Text('ไม่มีรายการที่ติดแท็กในช่วงนี้')),
                ),
              )
            else
              Card(
                elevation: 0,
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < snap.tags.length; i++) ...[
                      Builder(
                        builder: (context) {
                          final tag = snap.tags[i];
                          final tColor = Color(tag.color);
                          return ListTile(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => DrilldownTransactionsScreen(
                                    title: '#${tag.name}',
                                    filter: TransactionFilter(
                                      typeFilter: snap.type,
                                      tagIds: [tag.tagId],
                                      dateScope: snap.scope,
                                      startAt: snap.currentRange?.startMs,
                                      endAt: snap.currentRange?.endMs,
                                    ),
                                  ),
                                ),
                              );
                            },
                            leading: CircleAvatar(
                              backgroundColor: tColor.withValues(alpha: 0.14),
                              child: Text(
                                '#',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: tColor,
                                ),
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '#${tag.name}',
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ),
                                Text(
                                  MoneyUtils.formatSatang(
                                    tag.amountSatang,
                                    symbol: sym,
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Row(
                              children: [
                                Text(
                                  '${tag.transactionCount} รายการ',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const Spacer(),
                                if (tag.delta != null)
                                  DeltaBadge(
                                    delta: tag.delta!,
                                    currencySymbol: sym,
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                      if (i < snap.tags.length - 1)
                        const Divider(height: 1, indent: 68),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TypeSummaryPill extends StatelessWidget {
  const _TypeSummaryPill({
    required this.label,
    required this.amountText,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String amountText;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: selected
              ? (isDark ? const Color(0xFF1F2A29) : color.withValues(alpha: 0.12))
              : cs.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? color.withValues(alpha: 0.6)
                : cs.outlineVariant.withValues(alpha: 0.45),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          children: [
            Text(
              amountText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: selected ? color : cs.onSurface,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: cs.onSurfaceVariant,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

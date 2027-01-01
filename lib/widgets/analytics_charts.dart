import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/analytics_models.dart';
import '../models/enums.dart';
import '../models/money_utils.dart';

class AnalyticsChartCard extends StatefulWidget {
  const AnalyticsChartCard({
    super.key,
    required this.snapshot,
    required this.chartMode,
    required this.currencySymbol,
    required this.onTapCategory,
  });

  final AnalyticsSnapshot snapshot;
  final AnalyticsChartMode chartMode;
  final String currencySymbol;
  final ValueChanged<CategoryBreakdownItem> onTapCategory;

  @override
  State<AnalyticsChartCard> createState() => _AnalyticsChartCardState();
}

class _AnalyticsChartCardState extends State<AnalyticsChartCard> {
  int _touchedIndex = -1;

  @override
  Widget build(BuildContext context) {
    final items = widget.snapshot.categories;
    if (items.isEmpty) {
      return const SizedBox(
        height: 210,
        child: Center(child: Text('ไม่มีข้อมูลในช่วงเวลานี้')),
      );
    }

    switch (widget.chartMode) {
      case AnalyticsChartMode.donut:
        return _buildDonut(context, items);
      case AnalyticsChartMode.bar:
        return _buildBar(context, items, grouped: false);
      case AnalyticsChartMode.groupedBar:
        return _buildBar(
          context,
          items,
          grouped: widget.snapshot.comparisonRange != null,
        );
    }
  }

  Widget _buildDonut(BuildContext context, List<CategoryBreakdownItem> items) {
    final display = items.take(8).toList();
    return Column(
      children: [
        SizedBox(
          height: 220,
          child: Stack(
            alignment: Alignment.center,
            children: [
              PieChart(
                PieChartData(
                  centerSpaceRadius: 56,
                  sectionsSpace: 2,
                  pieTouchData: PieTouchData(
                    touchCallback: (event, response) {
                      final section = response?.touchedSection;
                      if (!event.isInterestedForInteractions || section == null) {
                        setState(() => _touchedIndex = -1);
                        return;
                      }
                      final idx = section.touchedSectionIndex;
                      if (idx >= 0 && idx < display.length) {
                        setState(() => _touchedIndex = idx);
                        if (event is FlTapUpEvent) {
                          widget.onTapCategory(display[idx]);
                        }
                      }
                    },
                  ),
                  sections: List.generate(display.length, (i) {
                    final item = display[i];
                    final isTouched = i == _touchedIndex;
                    return PieChartSectionData(
                      value: item.amountSatang.toDouble(),
                      color: Color(item.color),
                      radius: isTouched ? 58 : 48,
                      title: item.sharePercentUi >= 6
                          ? '${item.sharePercentUi.toStringAsFixed(0)}%'
                          : '',
                      titleStyle: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    );
                  }),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.snapshot.type.labelTh,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  Text(
                    MoneyUtils.formatSatang(
                      widget.snapshot.currentGrandTotalSatang,
                      symbol: widget.currencySymbol,
                      trimZeroDecimals: true,
                    ),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                  Text(
                    '${widget.snapshot.currentDistinctTransactionCount} รายการ',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'แตะที่ชิ้นกราฟเพื่อดูรายการย่อยของหมวดนั้น',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _buildBar(
    BuildContext context,
    List<CategoryBreakdownItem> items, {
    required bool grouped,
  }) {
    final display = items.take(6).toList();
    final maxSatang = display.fold<int>(
      100,
      (m, item) => math.max(
        m,
        grouped
            ? math.max(item.amountSatang, item.previousSatang)
            : item.amountSatang,
      ),
    );
    final maxY = (maxSatang / 100.0) * 1.25;
    final cs = Theme.of(context).colorScheme;

    return Column(
      children: [
        if (grouped)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _LegendDot(color: cs.primary, label: 'ช่วงปัจจุบัน'),
                const SizedBox(width: 14),
                _LegendDot(color: cs.outlineVariant, label: 'ช่วงเทียบ'),
              ],
            ),
          ),
        SizedBox(
          height: 220,
          child: BarChart(
            BarChartData(
              maxY: maxY <= 0 ? 100 : maxY,
              gridData: const FlGridData(show: true, drawVerticalLine: false),
              borderData: FlBorderData(show: false),
              barTouchData: BarTouchData(
                touchCallback: (event, response) {
                  if (event is FlTapUpEvent && response?.spot != null) {
                    final idx = response!.spot!.touchedBarGroupIndex;
                    if (idx >= 0 && idx < display.length) {
                      widget.onTapCategory(display[idx]);
                    }
                  }
                },
                touchTooltipData: BarTouchTooltipData(
                  getTooltipItem: (group, groupIndex, rod, rodIndex) {
                    final item = display[groupIndex];
                    final valSatang = (grouped && rodIndex == 1)
                        ? item.previousSatang
                        : item.amountSatang;
                    return BarTooltipItem(
                      '${item.name}\n${MoneyUtils.formatSatang(valSatang, symbol: widget.currencySymbol)}',
                      const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    );
                  },
                ),
              ),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 44,
                    getTitlesWidget: (val, meta) {
                      if (val == 0) return const Text('0', style: TextStyle(fontSize: 10));
                      if (val >= 1000) {
                        return Text(
                          '${(val / 1000).toStringAsFixed(0)}k',
                          style: const TextStyle(fontSize: 10),
                        );
                      }
                      return Text(
                        val.toStringAsFixed(0),
                        style: const TextStyle(fontSize: 10),
                      );
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 32,
                    getTitlesWidget: (val, meta) {
                      final i = val.toInt();
                      if (i < 0 || i >= display.length) return const SizedBox.shrink();
                      final label = display[i].name;
                      final short = label.length > 7 ? '${label.substring(0, 6)}…' : label;
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(short, style: const TextStyle(fontSize: 10)),
                      );
                    },
                  ),
                ),
              ),
              barGroups: List.generate(display.length, (i) {
                final item = display[i];
                final currentVal = item.amountSatang / 100.0;
                final prevVal = item.previousSatang / 100.0;
                return BarChartGroupData(
                  x: i,
                  barsSpace: 4,
                  barRods: [
                    BarChartRodData(
                      toY: currentVal,
                      width: grouped ? 12 : 20,
                      color: grouped ? cs.primary : Color(item.color),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                    ),
                    if (grouped)
                      BarChartRodData(
                        toY: prevVal,
                        width: 12,
                        color: cs.outlineVariant,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                      ),
                  ],
                );
              }),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'แตะแท่งกราฟเพื่อดูรายการย่อยของหมวดนั้น',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

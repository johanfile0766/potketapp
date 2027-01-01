import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/budget.dart';
import '../models/money_utils.dart';

class BudgetCard extends StatelessWidget {
  const BudgetCard({
    super.key,
    required this.progress,
    required this.currencySymbol,
    required this.onEdit,
    required this.onDelete,
  });

  final BudgetProgress progress;
  final String currencySymbol;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pct = progress.usagePercentUi;

    // Color threshold: <80% normal green/teal, 80-99% warning amber, >=100% red.
    final Color barColor;
    final String statusLabel;
    if (pct >= 100) {
      barColor = const Color(0xFFDC2626);
      statusLabel = 'เกินงบ';
    } else if (pct >= 80) {
      barColor = const Color(0xFFD97706);
      statusLabel = 'ใกล้เต็ม';
    } else {
      barColor = const Color(0xFF16A34A);
      statusLabel = 'ปกติ';
    }

    final fmt = DateFormat('d MMM', 'th');
    final periodText =
        '${fmt.format(progress.periodStart)} – ${fmt.format(progress.periodEnd)} (เหลือ ${progress.daysRemaining} วัน)';

    return Card(
      elevation: 0,
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: Color(progress.color),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        progress.label,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      Text(
                        '${progress.budget.scopeType.labelTh} • $periodText',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: barColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$statusLabel ${pct.toStringAsFixed(0)}%',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: barColor,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'edit') onEdit();
                    if (v == 'delete') onDelete();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('แก้ไข')),
                    PopupMenuItem(value: 'delete', child: Text('ลบ')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 10,
                child: Stack(
                  children: [
                    Container(color: cs.surfaceContainerHighest),
                    FractionallySizedBox(
                      widthFactor: (progress.usagePercentUi / 100.0).clamp(0.0, 1.0),
                      child: Container(color: barColor.withValues(alpha: 0.45)),
                    ),
                    FractionallySizedBox(
                      widthFactor: (progress.postedPercentUi / 100.0).clamp(0.0, 1.0),
                      child: Container(color: barColor),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _StatCell(
                  label: 'วงเงินงบ',
                  value: MoneyUtils.formatSatang(
                    progress.budget.limitSatang,
                    symbol: currencySymbol,
                  ),
                ),
                _StatCell(
                  label: 'ใช้ไปแล้ว',
                  value: MoneyUtils.formatSatang(
                    progress.postedSatang,
                    symbol: currencySymbol,
                  ),
                ),
                _StatCell(
                  label: 'รอจ่าย',
                  value: MoneyUtils.formatSatang(
                    progress.scheduledSatang,
                    symbol: currencySymbol,
                  ),
                ),
                _StatCell(
                  label: 'คงเหลือสุทธิ',
                  value: MoneyUtils.formatSatang(
                    progress.remainingSatang,
                    symbol: currencySymbol,
                  ),
                  color: progress.remainingSatang < 0
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF15803D),
                ),
              ],
            ),
            const Divider(height: 18),
            Row(
              children: [
                Icon(Icons.today_outlined, size: 16, color: cs.primary),
                const SizedBox(width: 6),
                Text(
                  'ใช้ได้เฉลี่ยต่อวัน: ${MoneyUtils.formatSatang(progress.dailyAllowanceSatang, symbol: currencySymbol)}/วัน',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: cs.primary,
                      ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.label,
    required this.value,
    this.color,
  });

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ],
      ),
    );
  }
}

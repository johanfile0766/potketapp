import 'package:flutter/material.dart';

import '../models/analytics_models.dart';
import '../models/money_utils.dart';

/// Compact cashflow header (Spendee-style):
/// net amount on the left, compact income/expense pills on the right.
class CashflowSummaryCard extends StatelessWidget {
  const CashflowSummaryCard({
    super.key,
    required this.summary,
    required this.currencySymbol,
    this.periodLabel,
  });

  final CashflowSummary summary;
  final String currencySymbol;
  final String? periodLabel;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final incomeColor = isDark ? const Color(0xFF2ED573) : const Color(0xFF16A34A);
    final expenseColor = isDark ? const Color(0xFFFF6B6B) : const Color(0xFFDC2626);
    final netColor = summary.netSatang >= 0 ? cs.onSurface : expenseColor;
    final maxSatang = summary.incomeSatang > summary.expenseSatang
        ? summary.incomeSatang
        : summary.expenseSatang;
    final incomeRatio =
        maxSatang > 0 ? summary.incomeSatang / maxSatang : 0.0;
    final expenseRatio =
        maxSatang > 0 ? summary.expenseSatang / maxSatang : 0.0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        MoneyUtils.formatSatang(
                          summary.netSatang,
                          symbol: currencySymbol,
                        ),
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: netColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'กระแสเงินสด · ${periodLabel ?? 'ทั้งหมด'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 3,
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _AmountPill(
                          icon: Icons.add,
                          color: incomeColor,
                          text: MoneyUtils.formatSatang(
                            summary.incomeSatang,
                            symbol: currencySymbol,
                          ),
                        ),
                        const SizedBox(width: 10),
                        _AmountPill(
                          icon: Icons.remove,
                          color: expenseColor,
                          text: MoneyUtils.formatSatang(
                            summary.expenseSatang,
                            symbol: currencySymbol,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (maxSatang > 0) ...[
            const SizedBox(height: 8),
            _MiniComparisonBars(
              incomeRatio: incomeRatio,
              expenseRatio: expenseRatio,
              incomeColor: incomeColor,
              expenseColor: expenseColor,
              trackColor: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.06),
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniComparisonBars extends StatelessWidget {
  const _MiniComparisonBars({
    required this.incomeRatio,
    required this.expenseRatio,
    required this.incomeColor,
    required this.expenseColor,
    required this.trackColor,
  });

  final double incomeRatio;
  final double expenseRatio;
  final Color incomeColor;
  final Color expenseColor;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _SingleBarTrack(
            ratio: incomeRatio,
            color: incomeColor,
            trackColor: trackColor,
            alignRight: true,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _SingleBarTrack(
            ratio: expenseRatio,
            color: expenseColor,
            trackColor: trackColor,
            alignRight: false,
          ),
        ),
      ],
    );
  }
}

class _SingleBarTrack extends StatelessWidget {
  const _SingleBarTrack({
    required this.ratio,
    required this.color,
    required this.trackColor,
    required this.alignRight,
  });

  final double ratio;
  final Color color;
  final Color trackColor;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    final clamped = ratio.clamp(0.0, 1.0);
    return Container(
      height: 5,
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(999),
      ),
      alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: clamped > 0 && clamped < 0.04 ? 0.04 : clamped,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
    );
  }
}

class _AmountPill extends StatelessWidget {
  const _AmountPill({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: Icon(icon, size: 13, color: Colors.white),
        ),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

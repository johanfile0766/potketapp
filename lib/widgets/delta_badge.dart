import 'package:flutter/material.dart';

import '../models/analytics_models.dart';
import '../models/money_utils.dart';

/// Displays MoM/YoY comparison badge with directional arrow, percentage, and satang diff.
/// - Shows `ใหม่` when previous period is 0 and current > 0 (never Infinity/NaN).
/// - Automatically flips favorable/unfavorable color between Expense and Income.
class DeltaBadge extends StatelessWidget {
  const DeltaBadge({
    super.key,
    required this.delta,
    required this.currencySymbol,
    this.compact = false,
  });

  final DeltaMetric delta;
  final String currencySymbol;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (delta.isNew) {
      final color = delta.isIncomeMetric
          ? const Color(0xFF15803D)
          : const Color(0xFFC2410C);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          compact
              ? 'ใหม่'
              : 'ใหม่ (${MoneyUtils.formatSatang(delta.diffSatang, symbol: currencySymbol, showSign: true)})',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      );
    }

    if (delta.diffSatang == 0) {
      return Text(
        compact ? '— 0.0%' : '— 0.0% (${currencySymbol}0.00)',
        style: TextStyle(
          fontSize: 11,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
    }

    final isFavorable = delta.isFavorable ?? false;
    final color = isFavorable
        ? const Color(0xFF15803D)
        : const Color(0xFFDC2626);
    final arrow = delta.isIncrease ? '▲' : '▼';
    final pct = delta.percentChangeUi ?? 0.0;
    final pctSign = pct > 0 ? '+' : '';
    final diffText = MoneyUtils.formatSatang(
      delta.diffSatang,
      symbol: currencySymbol,
      showSign: true,
    );
    final text = compact
        ? '$arrow $pctSign${pct.toStringAsFixed(1)}%'
        : '$arrow $pctSign${pct.toStringAsFixed(1)}% ($diffText)';

    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

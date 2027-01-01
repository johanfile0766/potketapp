import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/app_icons.dart';
import '../models/enums.dart';
import '../models/money_utils.dart';
import '../models/transaction_record.dart';

class TransactionTile extends StatelessWidget {
  const TransactionTile({
    super.key,
    required this.record,
    required this.currencySymbol,
    required this.onTap,
  });

  final TransactionRecord record;
  final String currencySymbol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isIncome = record.type == TransactionType.income;
    final amountColor = record.status == TransactionStatus.cancelled
        ? cs.outline
        : (isIncome
            ? (isDark ? const Color(0xFF2ED573) : const Color(0xFF16A34A))
            : (isDark ? const Color(0xFFFF6B6B) : const Color(0xFFDC2626)));
    final catColor = Color(record.category?.color ?? 0xFF6366F1);
    final timeStr = DateFormat('HH:mm').format(
      DateTime.fromMillisecondsSinceEpoch(record.transactionAt),
    );
    final title = record.note.trim().isNotEmpty
        ? record.note.trim()
        : (record.category?.name ?? 'รายการ');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: catColor.withValues(alpha: 0.14),
              child: AppIcons.buildGlyph(
                record.category?.icon ?? 'category',
                color: catColor,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          decoration: record.status == TransactionStatus.cancelled
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${record.category?.name ?? '-'} • ${record.wallet?.name ?? '-'} • $timeStr',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      if (record.isEarlyPayoff)
                        const _BadgePill(
                          label: 'ปิดยอดก่อนกำหนด',
                          color: Color(0xFF0D9488),
                        ),
                      if (record.isInstallmentItem)
                        _BadgePill(
                          label: 'งวด ${record.installmentBadge}',
                          color: const Color(0xFF9333EA),
                        )
                      else if (record.isRecurring)
                        const _BadgePill(
                          label: 'ทำซ้ำ',
                          color: Color(0xFF2563EB),
                        ),
                      if (record.status == TransactionStatus.scheduled)
                        const _BadgePill(
                          label: 'รอจ่าย',
                          color: Color(0xFFD97706),
                        ),
                      if (record.status == TransactionStatus.cancelled)
                        _BadgePill(
                          label: 'ยกเลิกแล้ว',
                          color: cs.outline,
                        ),
                      for (final tag in record.tags)
                        _BadgePill(
                          label: '#${tag.name}',
                          color: Color(tag.color),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${isIncome ? '+' : '-'}${MoneyUtils.formatSatang(record.amountSatang, symbol: currencySymbol)}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: amountColor,
                    decoration: record.status == TransactionStatus.cancelled
                        ? TextDecoration.lineThrough
                        : null,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BadgePill extends StatelessWidget {
  const _BadgePill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

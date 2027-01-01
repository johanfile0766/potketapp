import 'package:flutter/material.dart';

import '../models/enums.dart';

class PeriodSelectorBar extends StatelessWidget {
  const PeriodSelectorBar({
    super.key,
    required this.selectedScope,
    required this.scopes,
    required this.periodLabel,
    required this.onSelectScope,
    this.onPrevious,
    this.onNext,
    this.onPickCustomRange,
  });

  final DateScope selectedScope;
  final List<DateScope> scopes;
  final String periodLabel;
  final ValueChanged<DateScope> onSelectScope;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onPickCustomRange;

  @override
  Widget build(BuildContext context) {
    final canShift =
        selectedScope != DateScope.all && selectedScope != DateScope.custom;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: scopes.map((scope) {
              final selected = scope == selectedScope;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(scope == DateScope.all ? 'Max (ทั้งหมด)' : scope.labelTh),
                  selected: selected,
                  onSelected: (_) => onSelectScope(scope),
                  visualDensity: VisualDensity.compact,
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            IconButton(
              onPressed: canShift ? onPrevious : null,
              icon: const Icon(Icons.chevron_left),
              visualDensity: VisualDensity.compact,
              tooltip: 'ช่วงก่อนหน้า',
            ),
            Expanded(
              child: InkWell(
                onTap: selectedScope == DateScope.custom ? onPickCustomRange : null,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    periodLabel,
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: canShift ? onNext : null,
              icon: const Icon(Icons.chevron_right),
              visualDensity: VisualDensity.compact,
              tooltip: 'ช่วงถัดไป',
            ),
          ],
        ),
      ],
    );
  }
}

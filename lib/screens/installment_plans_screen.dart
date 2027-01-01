import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/money_utils.dart';
import '../providers/app_settings_provider.dart';
import '../providers/finance_provider.dart';
import 'early_payoff_screen.dart';

class InstallmentPlansScreen extends StatelessWidget {
  const InstallmentPlansScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final sym = context.watch<AppSettingsProvider>().currencySymbol;
    final plans = finance.installmentPlans;

    return Scaffold(
      appBar: AppBar(title: const Text('แผนผ่อนชำระทั้งหมด')),
      body: plans.isEmpty
          ? const Center(child: Text('ยังไม่มีแผนผ่อนชำระ'))
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: plans.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final p = plans[i];
                final progressRatio = p.totalCount > 0
                    ? (p.postedCount / p.totalCount).clamp(0.0, 1.0)
                    : 0.0;
                return Card(
                  elevation: 0,
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                p.title,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (p.isEarlyPaidOff)
                              const Chip(
                                label: Text('ปิดยอดแล้ว'),
                                visualDensity: VisualDensity.compact,
                              )
                            else if (p.scheduledCount == 0)
                              const Chip(
                                label: Text('ครบกำหนดแล้ว'),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(value: progressRatio),
                        const SizedBox(height: 8),
                        Text(
                          'จ่ายแล้ว ${p.postedCount}/${p.totalCount} • คงเหลือ ${p.scheduledCount} งวด (${MoneyUtils.formatSatang(p.remainingSatang, symbol: sym)})',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (p.discountSatang > 0)
                          Text(
                            'ประหยัดส่วนลดปิดยอด: ${MoneyUtils.formatSatang(p.discountSatang, symbol: sym)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF0D9488),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (p.canEarlyPayoff) ...[
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.tonalIcon(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => EarlyPayoffScreen(
                                      installmentGroupId: p.groupId,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.flash_on_outlined, size: 18),
                              label: const Text('ปิดยอดก่อนกำหนด'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

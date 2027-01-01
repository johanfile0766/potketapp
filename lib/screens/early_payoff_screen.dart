import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/money_utils.dart';
import '../models/transaction_record.dart';
import '../providers/analytics_provider.dart';
import '../providers/app_settings_provider.dart';
import '../providers/budget_provider.dart';
import '../providers/finance_provider.dart';
import '../widgets/amount_keypad_sheet.dart';

class EarlyPayoffScreen extends StatefulWidget {
  const EarlyPayoffScreen({
    super.key,
    required this.installmentGroupId,
  });

  final String installmentGroupId;

  @override
  State<EarlyPayoffScreen> createState() => _EarlyPayoffScreenState();
}

class _EarlyPayoffScreenState extends State<EarlyPayoffScreen> {
  InstallmentPlanSummary? _plan;
  int _discountSatang = 0;
  DateTime _payoffDate = DateTime.now();
  int? _walletId;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final finance = context.read<FinanceProvider>();
    final plan = await finance.installmentService
        .getPlanSummary(widget.installmentGroupId);
    if (mounted) {
      setState(() {
        _plan = plan;
        _walletId = plan?.walletId ?? finance.wallets.firstOrNull?.id;
      });
    }
  }

  Future<void> _submit() async {
    final plan = _plan;
    if (plan == null || _walletId == null) return;
    if (_discountSatang < 0 || _discountSatang > plan.remainingSatang) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ส่วนลดต้องไม่เกินยอดคงเหลือ')),
      );
      return;
    }

    final sym = context.read<AppSettingsProvider>().currencySymbol;
    final payoffSatang = plan.remainingSatang - _discountSatang;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันปิดยอดก่อนกำหนด'),
        content: Text(
          'ระบบจะทำรายการแบบ Atomic:\n'
          '• เปลี่ยนงวดรอจ่าย ${plan.scheduledCount} งวดเป็นยกเลิก (เก็บประวัติเดิม)\n'
          '• ปิดการสร้างงวดซ้ำอัตโนมัติ\n'
          '• ยกเลิกการแจ้งเตือนของงวดที่ปิด\n'
          '• บันทึกยอดโปะสุทธิ ${MoneyUtils.formatSatang(payoffSatang, symbol: sym)} (ส่วนลด ${MoneyUtils.formatSatang(_discountSatang, symbol: sym)})',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ยืนยันปิดยอด'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      await context.read<FinanceProvider>().executeEarlyPayoff(
            installmentGroupId: plan.groupId,
            discountSatang: _discountSatang,
            payoffDate: _payoffDate,
            walletId: _walletId!,
          );
      if (!mounted) return;
      await Future.wait([
        context.read<AnalyticsProvider>().refresh(),
        context.read<BudgetProvider>().refresh(),
      ]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'ปิดยอดสำเร็จ! ยอดชำระสุทธิ ${MoneyUtils.formatSatang(payoffSatang, symbol: sym)}',
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ปิดยอดไม่สำเร็จ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final sym = context.watch<AppSettingsProvider>().currencySymbol;
    final wallets = context.watch<FinanceProvider>().wallets;

    if (plan == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('ปิดยอดผ่อนก่อนกำหนด')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final validDiscount =
        _discountSatang >= 0 && _discountSatang <= plan.remainingSatang;
    final payoffSatang = validDiscount ? plan.remainingSatang - _discountSatang : 0;
    final fmt = DateFormat('d MMM yyyy • HH:mm', 'th');

    return Scaffold(
      appBar: AppBar(title: const Text('ปิดยอดผ่อนก่อนกำหนด')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    plan.title,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  _RowStat('งวดที่จ่ายแล้ว (Posted)', '${plan.postedCount} งวด'),
                  _RowStat('งวดที่เหลือ (Scheduled)', '${plan.scheduledCount} งวด'),
                  const Divider(),
                  _RowStat(
                    'ยอดคงเหลือรวม',
                    MoneyUtils.formatSatang(plan.remainingSatang, symbol: sym),
                    highlight: true,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          InkWell(
            onTap: () async {
              final entered = await AmountKeypadSheet.show(
                context,
                initialSatang: _discountSatang,
                currencySymbol: sym,
                title: 'ส่วนลดดอกเบี้ย / ส่วนลดปิดยอด',
              );
              if (entered != null) {
                setState(() => _discountSatang = entered);
              }
            },
            borderRadius: BorderRadius.circular(14),
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: 'ส่วนลดปิดยอดก่อนกำหนด',
                border: const OutlineInputBorder(),
                errorText: validDiscount
                    ? null
                    : 'ต้องอยู่ระหว่าง 0 ถึง ${MoneyUtils.formatSatang(plan.remainingSatang, symbol: sym)}',
              ),
              child: Row(
                children: [
                  Text(
                    MoneyUtils.formatSatang(_discountSatang, symbol: sym),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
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
          const SizedBox(height: 14),
          DropdownButtonFormField<int>(
            initialValue: _walletId,
            decoration: const InputDecoration(
              labelText: 'กระเป๋าเงินที่ตัดจ่ายปิดยอด',
              border: OutlineInputBorder(),
              helperText: 'สามารถเปลี่ยนกระเป๋าจากงวดเดิมได้',
            ),
            items: wallets
                .map((w) => DropdownMenuItem(value: w.id, child: Text(w.name)))
                .toList(),
            onChanged: (v) => setState(() => _walletId = v),
          ),
          const SizedBox(height: 14),
          ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            leading: const Icon(Icons.event),
            title: const Text('วันที่ชำระปิดยอด'),
            subtitle: Text(fmt.format(_payoffDate)),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _payoffDate,
                firstDate: DateTime(2015),
                lastDate: DateTime(2040),
              );
              if (d != null) {
                setState(() {
                  _payoffDate = DateTime(
                    d.year,
                    d.month,
                    d.day,
                    _payoffDate.hour,
                    _payoffDate.minute,
                  );
                });
              }
            },
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF0D9488).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF0D9488).withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              children: [
                const Text('ยอดโปะสุทธิที่ต้องชำระ'),
                const SizedBox(height: 4),
                Text(
                  MoneyUtils.formatSatang(payoffSatang, symbol: sym),
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF0F766E),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
                Text(
                  '(${MoneyUtils.formatSatang(plan.remainingSatang, symbol: sym)} − ${MoneyUtils.formatSatang(_discountSatang, symbol: sym)})',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: (!validDiscount || _submitting || !plan.canEarlyPayoff)
                  ? null
                  : _submit,
              icon: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check_circle_outline),
              label: const Text('ยืนยันปิดยอดก่อนกำหนด'),
            ),
          ),
        ],
      ),
    );
  }
}

class _RowStat extends StatelessWidget {
  const _RowStat(this.label, this.value, {this.highlight = false});

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
              fontSize: highlight ? 16 : 14,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

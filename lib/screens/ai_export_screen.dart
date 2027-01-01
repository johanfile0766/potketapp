import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/enums.dart';
import '../models/filter_preset.dart';
import '../providers/app_settings_provider.dart';
import '../providers/finance_provider.dart';
import '../services/ai_export_service.dart';
import '../services/backup_service.dart';

class AiExportScreen extends StatefulWidget {
  const AiExportScreen({super.key});

  @override
  State<AiExportScreen> createState() => _AiExportScreenState();
}

class _AiExportScreenState extends State<AiExportScreen> {
  AiExportFormat _format = AiExportFormat.markdown;
  DateScope _scope = DateScope.month;
  DateTime? _customStart;
  DateTime? _customEnd;
  FilterPreset? _selectedPreset;

  bool _includeCashflowDelta = true;
  bool _includeBreakdowns = true;
  bool _includeBudgets = true;
  bool _includeInstallments = true;
  bool _includeRawTransactions = true;
  bool _maskWallets = true;
  bool _stripNotes = false;

  bool _generating = false;
  AiExportOutput? _output;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _generate());
  }

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final service = context.read<AiExportService>();
      final settings = context.read<AppSettingsProvider>();
      final output = await service.generate(
        options: AiExportOptions(
          format: _format,
          scope: _scope,
          customStart: _customStart,
          customEnd: _customEnd,
          preset: _selectedPreset,
          includeCashflowDelta: _includeCashflowDelta,
          includeBreakdowns: _includeBreakdowns,
          includeBudgets: _includeBudgets,
          includeInstallments: _includeInstallments,
          includeRawTransactions: _includeRawTransactions,
          maskWallets: _maskWallets,
          stripNotes: _stripNotes,
          currencySymbol: settings.currencySymbol,
        ),
        weekStartDay: settings.weekStartDay,
        monthStartDay: settings.monthStartDay,
      );
      if (mounted) setState(() => _output = output);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _copyToClipboard() async {
    final out = _output;
    if (out == null) return;
    await Clipboard.setData(ClipboardData(text: out.content));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('คัดลอกข้อมูลสำหรับ AI ลง Clipboard แล้ว')),
      );
    }
  }

  Future<void> _shareAsFile() async {
    final out = _output;
    if (out == null) return;
    final backup = context.read<BackupService>();
    final file = await backup.writeExportTempFile(
      content: out.content,
      prefix: 'satang_ledger_ai_export',
      extension: out.format.extension,
    );
    await Share.shareXFiles(
      [XFile(file.path)],
      subject: 'Satang Ledger AI Export (${out.format.extension.toUpperCase()})',
    );
  }

  @override
  Widget build(BuildContext context) {
    final presets = context.watch<FinanceProvider>().filterPresets;
    final out = _output;
    final fmt = DateFormat('d MMM yy', 'th');

    return Scaffold(
      appBar: AppBar(title: const Text('ส่งออกข้อมูลให้ AI วิเคราะห์')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Text('รูปแบบไฟล์ (Format)', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: AiExportFormat.values.map((f) {
              return ChoiceChip(
                label: Text(f.labelTh),
                selected: _format == f,
                onSelected: (_) {
                  setState(() => _format = f);
                  _generate();
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          Text('ขอบเขตข้อมูล', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              DateScope.all,
              DateScope.month,
              DateScope.year,
              DateScope.custom,
            ].map((s) {
              return ChoiceChip(
                label: Text(s.labelTh),
                selected: _selectedPreset == null && _scope == s,
                onSelected: (_) async {
                  if (s == DateScope.custom) {
                    final range = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2015),
                      lastDate: DateTime(2040),
                    );
                    if (range == null) return;
                    setState(() {
                      _selectedPreset = null;
                      _scope = DateScope.custom;
                      _customStart = range.start;
                      _customEnd = range.end;
                    });
                  } else {
                    setState(() {
                      _selectedPreset = null;
                      _scope = s;
                    });
                  }
                  await _generate();
                },
              );
            }).toList(),
          ),
          if (_scope == DateScope.custom && _customStart != null && _customEnd != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'ช่วงที่เลือก: ${fmt.format(_customStart!)} – ${fmt.format(_customEnd!)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (presets.isNotEmpty) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<int?>(
              initialValue: _selectedPreset?.id,
              decoration: const InputDecoration(
                labelText: 'หรือดึงจาก Filter Preset ที่บันทึกไว้',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('ไม่ใช้ Preset'),
                ),
                ...presets.map(
                  (p) => DropdownMenuItem<int?>(
                    value: p.id,
                    child: Text(p.name),
                  ),
                ),
              ],
              onChanged: (id) {
                setState(() {
                  _selectedPreset = id == null
                      ? null
                      : presets.firstWhere((p) => p.id == id);
                });
                _generate();
              },
            ),
          ],
          const SizedBox(height: 14),
          Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('สรุปกระแสเงินสด + MoM/YoY Delta'),
                  value: _includeCashflowDelta,
                  onChanged: (v) {
                    setState(() => _includeCashflowDelta = v);
                    _generate();
                  },
                ),
                SwitchListTile(
                  title: const Text('สรุปหมวดหมู่และแท็ก'),
                  value: _includeBreakdowns,
                  onChanged: (v) {
                    setState(() => _includeBreakdowns = v);
                    _generate();
                  },
                ),
                SwitchListTile(
                  title: const Text('สถานะงบประมาณ'),
                  value: _includeBudgets,
                  onChanged: (v) {
                    setState(() => _includeBudgets = v);
                    _generate();
                  },
                ),
                SwitchListTile(
                  title: const Text('แผนผ่อนคงเหลือ'),
                  value: _includeInstallments,
                  onChanged: (v) {
                    setState(() => _includeInstallments = v);
                    _generate();
                  },
                ),
                SwitchListTile(
                  title: const Text('ตารางรายการดิบ (Raw Transactions)'),
                  value: _includeRawTransactions,
                  onChanged: (v) {
                    setState(() => _includeRawTransactions = v);
                    _generate();
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: const Text('Privacy: ปิดบังชื่อกระเป๋าเงินเป็น Wallet A/B'),
                  value: _maskWallets,
                  onChanged: (v) {
                    setState(() => _maskWallets = v);
                    _generate();
                  },
                ),
                SwitchListTile(
                  title: const Text('Privacy: ตัดโน้ตส่วนตัวออก'),
                  value: _stripNotes,
                  onChanged: (v) {
                    setState(() => _stripNotes = v);
                    _generate();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_generating)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (out != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .primaryContainer
                    .withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _MetricChip('รายการ', '${out.transactionCount}'),
                  _MetricChip('ตัวอักษร', '${out.charCount}'),
                  _MetricChip('~Tokens', '~${out.estimatedTokens}'),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _copyToClipboard,
                    icon: const Icon(Icons.copy_outlined),
                    label: const Text('คัดลอก Clipboard'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _shareAsFile,
                    icon: const Icon(Icons.share_outlined),
                    label: Text('แชร์ .${out.format.extension}'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 280),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  out.content,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

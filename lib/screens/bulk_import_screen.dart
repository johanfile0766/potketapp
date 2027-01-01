import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/bulk_import_models.dart';
import '../models/enums.dart';
import '../models/money_utils.dart';
import '../providers/analytics_provider.dart';
import '../providers/app_settings_provider.dart';
import '../providers/budget_provider.dart';
import '../providers/finance_provider.dart';
import '../services/bulk_import_service.dart';
import 'auto_rules_screen.dart';

class BulkImportScreen extends StatefulWidget {
  const BulkImportScreen({super.key});

  @override
  State<BulkImportScreen> createState() => _BulkImportScreenState();
}

class _BulkImportScreenState extends State<BulkImportScreen> {
  final TextEditingController _inputCtrl = TextEditingController();
  BulkImportMode _mode = BulkImportMode.transactions;
  BulkParseResult? _preview;
  bool _autoCreateMissing = true;
  bool _parsing = false;
  bool _committing = false;

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  void _loadSample() {
    _inputCtrl.text = _mode == BulkImportMode.transactions
        ? BulkImportService.sampleTransactionsTemplate.trim()
        : BulkImportService.sampleWalletsTemplate.trim();
    _runParse();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData('text/plain');
    if (data?.text != null && data!.text!.isNotEmpty) {
      _inputCtrl.text = data.text!;
      await _runParse();
    }
  }

  Future<void> _runParse() async {
    setState(() => _parsing = true);
    try {
      final service = context.read<BulkImportService>();
      final result = await service.parseText(
        rawText: _inputCtrl.text,
        mode: _mode,
      );
      if (mounted) setState(() => _preview = result);
    } finally {
      if (mounted) setState(() => _parsing = false);
    }
  }

  Future<void> _commit() async {
    final preview = _preview;
    if (preview == null || preview.validCount == 0) return;

    setState(() => _committing = true);
    try {
      final service = context.read<BulkImportService>();
      final res = await service.commitImport(
        parseResult: preview,
        autoCreateMissing: _autoCreateMissing,
      );
      if (!mounted) return;
      await Future.wait([
        context.read<FinanceProvider>().loadAll(),
        context.read<AnalyticsProvider>().refresh(),
        context.read<BudgetProvider>().refresh(),
      ]);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('นำเข้าสำเร็จ (Atomic)'),
          content: Text(
            'นำเข้าสำเร็จ: ${res.importedCount} รายการ\n'
            'ข้ามรายการซ้ำอัตโนมัติ: ${res.skippedDuplicateCount} รายการ\n'
            'ข้าม/ไม่ถูกต้อง: ${res.skippedCount - res.skippedDuplicateCount} รายการ\n'
            'สร้างกระเป๋าใหม่: ${res.createdWallets}\n'
            'สร้างหมวดหมู่ใหม่: ${res.createdCategories}\n'
            'สร้างแท็กใหม่: ${res.createdTags}',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('นำเข้าไม่สำเร็จ (Rollback ทั้งหมด): $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _committing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sym = context.watch<AppSettingsProvider>().currencySymbol;
    final finance = context.watch<FinanceProvider>();
    final preview = _preview;
    final dtFmt = DateFormat('yyyy-MM-dd HH:mm');
    final recentBatches =
        finance.importBatches.where((b) => !b.isRolledBack).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('นำเข้าหลายรายการ (Bulk Text)')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          SegmentedButton<BulkImportMode>(
            segments: BulkImportMode.values
                .map((m) => ButtonSegment(value: m, label: Text(m.labelTh)))
                .toList(),
            selected: {_mode},
            onSelectionChanged: (s) {
              setState(() {
                _mode = s.first;
                _preview = null;
              });
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _loadSample,
                icon: const Icon(Icons.description_outlined, size: 18),
                label: const Text('ดูตัวอย่างรูปแบบ'),
              ),
              OutlinedButton.icon(
                onPressed: _pasteFromClipboard,
                icon: const Icon(Icons.content_paste, size: 18),
                label: const Text('วางจาก Clipboard'),
              ),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AutoRulesScreen(),
                  ),
                ),
                icon: const Icon(Icons.auto_fix_high_outlined, size: 18),
                label: Text('Auto-Rules (${finance.autoRules.length})'),
              ),
              TextButton(
                onPressed: () {
                  _inputCtrl.clear();
                  setState(() => _preview = null);
                },
                child: const Text('ล้าง'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _inputCtrl,
            minLines: 6,
            maxLines: 12,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: _mode == BulkImportMode.transactions
                  ? 'วันที่ | ประเภท | ยอด | หมวด | กระเป๋า | #แท็ก | โน้ต'
                  : 'ชื่อกระเป๋า | ประเภท (cash/bank/ewallet/credit) | ยอดยกมา',
              alignLabelWithHint: true,
              hintText: 'รองรับตัวคั่น | , CSV และ TSV จาก Excel/Sheets',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _autoCreateMissing,
                  onChanged: (v) => setState(() => _autoCreateMissing = v ?? true),
                  title: const Text(
                    'สร้างหมวดหมู่ / กระเป๋า / แท็กที่ยังไม่มีอัตโนมัติ',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ),
            ],
          ),
          FilledButton.icon(
            onPressed: _parsing ? null : _runParse,
            icon: _parsing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.fact_check_outlined),
            label: const Text('ตรวจสอบข้อมูลก่อนบันทึก (Preview)'),
          ),
          if (preview != null) ...[
            const SizedBox(height: 16),
            Card(
              elevation: 0,
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'ทั้งหมด ${preview.totalRows}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const Spacer(),
                        Text(
                          'ใหม่ ${preview.validCount}',
                          style: const TextStyle(
                            color: Color(0xFF2ED573),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'ซ้ำ ${preview.duplicateCount}',
                          style: const TextStyle(
                            color: Color(0xFFFF9F43),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'ผิด ${preview.invalidCount}',
                          style: const TextStyle(
                            color: Color(0xFFFF6B6B),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    if (preview.autoMatchedCount > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'จับคู่ Auto-Rule อัตโนมัติได้ ${preview.autoMatchedCount} รายการ',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF2DD4BF),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (_mode == BulkImportMode.transactions &&
                        (preview.missingCategories.isNotEmpty ||
                            preview.missingWallets.isNotEmpty ||
                            preview.missingTags.isNotEmpty)) ...[
                      const Divider(),
                      Text(
                        'สิ่งที่จะถูกสร้างใหม่เมื่อเปิด Auto-create:',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      if (preview.missingWallets.isNotEmpty)
                        Text('• กระเป๋า: ${preview.missingWallets.join(', ')}',
                            style: const TextStyle(fontSize: 12)),
                      if (preview.missingCategories.isNotEmpty)
                        Text('• หมวด: ${preview.missingCategories.join(', ')}',
                            style: const TextStyle(fontSize: 12)),
                      if (preview.missingTags.isNotEmpty)
                        Text('• แท็ก: ${preview.missingTags.map((t) => '#$t').join(', ')}',
                            style: const TextStyle(fontSize: 12)),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (_mode == BulkImportMode.transactions)
              ...preview.transactionRows.map((row) {
                final badgeColor = !row.isValid
                    ? const Color(0xFFFF6B6B)
                    : (row.isDuplicate
                        ? const Color(0xFFFF9F43)
                        : const Color(0xFF2ED573));
                return Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 6),
                  color: badgeColor.withValues(alpha: 0.1),
                  child: ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: badgeColor,
                      child: Text(
                        '${row.lineNumber}',
                        style: const TextStyle(
                          color: Colors.black,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    title: row.isValid
                        ? Text(
                            '${row.isDuplicate ? '[ซ้ำ-ข้าม] ' : ''}${row.type!.labelTh} ${MoneyUtils.formatSatang(row.amountSatang!, symbol: sym)} • ${row.categoryName} • ${row.walletName}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          )
                        : Text(
                            'บรรทัด ${row.lineNumber}: ${row.error}',
                            style: const TextStyle(
                              color: Color(0xFFFF6B6B),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                    subtitle: row.isValid
                        ? Text(
                            '${dtFmt.format(row.transactionAt!)}${row.autoMatchedRuleName != null ? ' • กฎ: ${row.autoMatchedRuleName}' : ''} ${row.tagNames.map((t) => '#$t').join(' ')} ${row.note}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          )
                        : Text(
                            row.rawLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                  ),
                );
              })
            else
              ...preview.walletRows.map((row) {
                return Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 6),
                  color: row.isValid
                      ? const Color(0xFF16A34A).withValues(alpha: 0.08)
                      : const Color(0xFFDC2626).withValues(alpha: 0.08),
                  child: ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: row.isValid
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFDC2626),
                      child: Text(
                        '${row.lineNumber}',
                        style: const TextStyle(color: Colors.white, fontSize: 11),
                      ),
                    ),
                    title: row.isValid
                        ? Text(
                            '${row.name} (${row.walletType!.labelTh}) • ยอดยกมา ${MoneyUtils.formatSatang(row.initialBalanceSatang ?? 0, symbol: sym)}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          )
                        : Text(
                            'บรรทัด ${row.lineNumber}: ${row.error}',
                            style: const TextStyle(color: Color(0xFFB91C1C)),
                          ),
                    subtitle: row.alreadyExists
                        ? const Text('ชื่อนี้มีอยู่แล้ว (จะถูกข้าม)')
                        : null,
                  ),
                );
              }),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: (_committing || preview.validCount == 0) ? null : _commit,
                icon: _committing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(
                  'ยืนยันนำเข้า ${preview.validCount} รายการ (Atomic Transaction)',
                ),
              ),
            ),
          ],
          if (recentBatches.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              'ประวัติชุดนำเข้าล่าสุด (กด Rollback เพื่อยกเลิกทั้งชุด)',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            ...recentBatches.map((batch) {
              return Card(
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.layers_outlined, size: 18),
                  ),
                  title: Text(batch.label),
                  subtitle: Text(
                    'นำเข้า ${batch.importedCount} รายการ'
                    '${batch.skippedDupCount > 0 ? ' • ข้ามซ้ำ ${batch.skippedDupCount}' : ''}',
                  ),
                  trailing: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFFF6B6B),
                    ),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('ยกเลิกชุดนำเข้านี้?'),
                          content: Text(
                            'จะลบรายการทั้งหมดที่นำเข้ามาใน "${batch.label}" (${batch.importedCount} รายการ) แบบ Atomic',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: const Text('ไม่ยกเลิก'),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFDC2626),
                              ),
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('ยกเลิกทั้งชุด'),
                            ),
                          ],
                        ),
                      );
                      if (ok == true && context.mounted) {
                        final deleted = await context
                            .read<FinanceProvider>()
                            .rollbackImportBatch(batch.id);
                        if (context.mounted) {
                          await Future.wait([
                            context.read<AnalyticsProvider>().refresh(),
                            context.read<BudgetProvider>().refresh(),
                          ]);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('ยกเลิกชุดนำเข้าแล้ว $deleted รายการ'),
                              ),
                            );
                          }
                        }
                      }
                    },
                    icon: const Icon(Icons.undo, size: 16),
                    label: const Text('Rollback'),
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

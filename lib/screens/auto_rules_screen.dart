import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_icons.dart';
import '../models/auto_rule.dart';
import '../models/enums.dart';
import '../providers/finance_provider.dart';

class AutoRulesScreen extends StatelessWidget {
  const AutoRulesScreen({super.key});

  Future<void> _openRuleSheet(BuildContext context, {AutoRule? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _AutoRuleEditorSheet(existing: existing),
    );
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final rules = finance.autoRules;
    final catById = {for (final c in finance.categories) if (c.id != null) c.id!: c};
    final tagById = {for (final t in finance.tags) if (t.id != null) t.id!: t};

    return Scaffold(
      appBar: AppBar(title: const Text('กฎจัดหมวด/ติดแท็กอัตโนมัติ')),
      body: rules.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_fix_high_outlined,
                      size: 56,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'ยังไม่มี Auto-Rule',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'ตั้งกฎเพื่อให้ Bulk Import และช่องพิมพ์ด่วนจัดหมวด + ติด #แท็กให้อัตโนมัติ\n'
                      'ตัวอย่าง: คำว่า "PTT" → รถ/น้ำมัน + #รถ\n'
                      'ตัวอย่าง: คำว่า "7-Eleven" → อาหาร',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              itemCount: rules.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final r = rules[i];
                final cat = r.categoryId != null ? catById[r.categoryId!] : null;
                final tagNames = r.tagIds
                    .map((id) => tagById[id]?.name)
                    .whereType<String>()
                    .toList();

                return Card(
                  elevation: 0,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    r.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                  Text(
                                    'ถ้าโน้ตมีคำว่า "${r.matchKeyword}"',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: r.isActive,
                              onChanged: (v) =>
                                  finance.saveAutoRule(r.copyWith(isActive: v)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (cat != null)
                              Chip(
                                avatar: AppIcons.buildGlyph(
                                  cat.icon,
                                  color: Color(cat.color),
                                  size: 16,
                                ),
                                label: Text(cat.name),
                                visualDensity: VisualDensity.compact,
                              ),
                            for (final tn in tagNames)
                              Chip(
                                label: Text('#$tn'),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton.icon(
                              onPressed: () => _openRuleSheet(context, existing: r),
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              label: const Text('แก้ไข'),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFFF6B6B),
                              ),
                              onPressed: () async {
                                if (r.id == null) return;
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text('ลบ Auto-Rule?'),
                                    content: Text('ต้องการลบกฎ "${r.name}" หรือไม่?'),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx, false),
                                        child: const Text('ยกเลิก'),
                                      ),
                                      FilledButton(
                                        style: FilledButton.styleFrom(
                                          backgroundColor: const Color(0xFFDC2626),
                                        ),
                                        onPressed: () => Navigator.pop(ctx, true),
                                        child: const Text('ลบกฎ'),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok == true) {
                                  await finance.deleteAutoRule(r.id!);
                                }
                              },
                              icon: const Icon(Icons.delete_outline, size: 16),
                              label: const Text('ลบ'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openRuleSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('เพิ่มกฎ'),
      ),
    );
  }
}

class _AutoRuleEditorSheet extends StatefulWidget {
  const _AutoRuleEditorSheet({this.existing});

  final AutoRule? existing;

  @override
  State<_AutoRuleEditorSheet> createState() => _AutoRuleEditorSheetState();
}

class _AutoRuleEditorSheetState extends State<_AutoRuleEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _keywordCtrl;
  late String _targetType;
  int? _categoryId;
  late final Set<int> _selectedTagIds;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _keywordCtrl = TextEditingController(text: e?.matchKeyword ?? '');
    _targetType = e?.targetType ?? 'expense';
    _categoryId = e?.categoryId;
    _selectedTagIds = e?.tagIds.toSet() ?? <int>{};
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _keywordCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final kw = _keywordCtrl.text.trim();
    if (kw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('กรุณากรอกคำค้นหา (Keyword)')),
      );
      return;
    }
    final name = _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : kw;
    setState(() => _saving = true);
    try {
      await context.read<FinanceProvider>().saveAutoRule(
            AutoRule(
              id: widget.existing?.id,
              name: name,
              matchKeyword: kw,
              targetType: _targetType,
              categoryId: _categoryId,
              tagIds: _selectedTagIds.toList(),
              priority: widget.existing?.priority ?? 0,
              isActive: widget.existing?.isActive ?? true,
              createdAt: widget.existing?.createdAt ??
                  DateTime.now().millisecondsSinceEpoch,
            ),
          );
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final availableCats = _targetType == 'all'
        ? finance.categories
        : finance.categoriesByType(TransactionType.fromDb(_targetType));
    final safeCategoryId = (_categoryId != null &&
            availableCats.any((c) => c.id == _categoryId))
        ? _categoryId
        : null;

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.85,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 12, 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                  Expanded(
                    child: Text(
                      widget.existing == null ? 'เพิ่ม Auto-Rule' : 'แก้ไข Auto-Rule',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  IconButton.filled(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.check),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  TextField(
                    controller: _keywordCtrl,
                    autofocus: widget.existing == null,
                    decoration: const InputDecoration(
                      labelText: 'ถ้าโน้ตมีคำว่า (Keyword)',
                      hintText: 'เช่น PTT, 7-Eleven, Grab',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ชื่อกฎ (ไม่บังคับ)',
                      hintText: 'เช่น เติมน้ำมัน ปตท.',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'expense', label: Text('รายจ่าย')),
                      ButtonSegment(value: 'income', label: Text('รายรับ')),
                      ButtonSegment(value: 'all', label: Text('ทั้งหมด')),
                    ],
                    selected: {_targetType},
                    onSelectionChanged: (s) => setState(() {
                      _targetType = s.first;
                      _categoryId = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    key: ValueKey(_targetType),
                    initialValue: safeCategoryId,
                    decoration: const InputDecoration(
                      labelText: 'จัดเข้าหมวดหมู่ (ไม่บังคับ)',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('ไม่เปลี่ยนหมวดหมู่'),
                      ),
                      ...availableCats.map(
                        (c) => DropdownMenuItem<int?>(
                          value: c.id,
                          child: Row(
                            children: [
                              AppIcons.buildGlyph(
                                c.icon,
                                color: Color(c.color),
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Text(c.name),
                            ],
                          ),
                        ),
                      ),
                    ],
                    onChanged: (v) => setState(() => _categoryId = v),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'ติด #แท็กอัตโนมัติ',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: finance.tags.map((t) {
                      final selected = _selectedTagIds.contains(t.id);
                      return FilterChip(
                        label: Text('#${t.name}'),
                        selected: selected,
                        onSelected: (v) => setState(() {
                          if (v && t.id != null) {
                            _selectedTagIds.add(t.id!);
                          } else {
                            _selectedTagIds.remove(t.id);
                          }
                        }),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.check),
                  label: const Text('บันทึกกฎ'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

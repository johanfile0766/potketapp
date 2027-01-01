import 'package:flutter/material.dart';

import '../models/category.dart';
import '../models/enums.dart';
import '../models/filter_preset.dart';
import '../models/tag.dart';
import '../models/wallet.dart';

class FilterSheet extends StatefulWidget {
  const FilterSheet({
    super.key,
    required this.initialFilter,
    required this.wallets,
    required this.categories,
    required this.tags,
    required this.onApply,
    required this.onSavePreset,
  });

  final TransactionFilter initialFilter;
  final List<Wallet> wallets;
  final List<CategoryModel> categories;
  final List<TagModel> tags;
  final ValueChanged<TransactionFilter> onApply;
  final Future<void> Function(String name, TransactionFilter filter) onSavePreset;

  static Future<void> show(
    BuildContext context, {
    required TransactionFilter initialFilter,
    required List<Wallet> wallets,
    required List<CategoryModel> categories,
    required List<TagModel> tags,
    required ValueChanged<TransactionFilter> onApply,
    required Future<void> Function(String name, TransactionFilter filter)
        onSavePreset,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FilterSheet(
        initialFilter: initialFilter,
        wallets: wallets,
        categories: categories,
        tags: tags,
        onApply: onApply,
        onSavePreset: onSavePreset,
      ),
    );
  }

  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<FilterSheet> {
  late final TextEditingController _queryController;
  late final TextEditingController _tagSearchController;
  String _tagQuery = '';
  TransactionType? _typeFilter;
  late Set<int> _walletIds;
  late Set<int> _categoryIds;
  late Set<int> _tagIds;
  late TagFilterLogic _tagLogic;
  late RecurrenceFilter _recurrenceFilter;

  @override
  void initState() {
    super.initState();
    final f = widget.initialFilter;
    _queryController = TextEditingController(text: f.queryText);
    _tagSearchController = TextEditingController();
    _typeFilter = f.typeFilter;
    _walletIds = f.walletIds.toSet();
    _categoryIds = f.categoryIds.toSet();
    _tagIds = f.tagIds.toSet();
    _tagLogic = f.tagLogic;
    _recurrenceFilter = f.recurrenceFilter;
  }

  @override
  void dispose() {
    _queryController.dispose();
    _tagSearchController.dispose();
    super.dispose();
  }

  TransactionFilter _buildFilter() {
    return widget.initialFilter.copyWith(
      queryText: _queryController.text.trim(),
      typeFilter: _typeFilter,
      clearTypeFilter: _typeFilter == null,
      walletIds: _walletIds.toList(),
      categoryIds: _categoryIds.toList(),
      tagIds: _tagIds.toList(),
      tagLogic: _tagLogic,
      recurrenceFilter: _recurrenceFilter,
    );
  }

  void _clearAll() {
    setState(() {
      _queryController.clear();
      _tagSearchController.clear();
      _tagQuery = '';
      _typeFilter = null;
      _walletIds.clear();
      _categoryIds.clear();
      _tagIds.clear();
      _tagLogic = TagFilterLogic.or;
      _recurrenceFilter = RecurrenceFilter.all;
    });
  }

  Future<void> _promptSavePreset() async {
    final nameCtrl = TextEditingController();
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('บันทึก Filter Preset'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'ชื่อ Preset',
            hintText: 'เช่น ค่ารถ+ซ่อม, ค่ากาแฟเดือนนี้',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () {
              final text = nameCtrl.text.trim();
              if (text.isNotEmpty) Navigator.pop(ctx, text);
            },
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (saved != null && mounted) {
      await widget.onSavePreset(saved, _buildFilter());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('บันทึก Preset "$saved" แล้ว')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewInsets = MediaQuery.of(context).viewInsets;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + viewInsets.bottom),
        child: DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          expand: false,
          builder: (_, scrollController) => Column(
            children: [
              Row(
                children: [
                  Text(
                    'กรองและค้นหารายการ',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const Spacer(),
                  TextButton(onPressed: _clearAll, child: const Text('ล้างทั้งหมด')),
                ],
              ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  children: [
                    TextField(
                      controller: _queryController,
                      decoration: const InputDecoration(
                        labelText: 'ค้นหาในโน้ต',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text('ประเภท', style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('ทั้งหมด'),
                          selected: _typeFilter == null,
                          onSelected: (_) => setState(() => _typeFilter = null),
                        ),
                        ChoiceChip(
                          label: const Text('รายรับ'),
                          selected: _typeFilter == TransactionType.income,
                          onSelected: (_) =>
                              setState(() => _typeFilter = TransactionType.income),
                        ),
                        ChoiceChip(
                          label: const Text('รายจ่าย'),
                          selected: _typeFilter == TransactionType.expense,
                          onSelected: (_) =>
                              setState(() => _typeFilter = TransactionType.expense),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'รูปแบบรายการ',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: RecurrenceFilter.values.map((rf) {
                        return ChoiceChip(
                          label: Text(rf.labelTh),
                          selected: _recurrenceFilter == rf,
                          onSelected: (_) =>
                              setState(() => _recurrenceFilter = rf),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Text('กระเป๋าเงิน', style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: widget.wallets.map((w) {
                        final id = w.id!;
                        final selected = _walletIds.contains(id);
                        return FilterChip(
                          label: Text(w.name),
                          selected: selected,
                          onSelected: (v) => setState(() {
                            if (v) {
                              _walletIds.add(id);
                            } else {
                              _walletIds.remove(id);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Text('หมวดหมู่', style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: widget.categories.map((c) {
                        final id = c.id!;
                        final selected = _categoryIds.contains(id);
                        return FilterChip(
                          label: Text(c.name),
                          selected: selected,
                          onSelected: (v) => setState(() {
                            if (v) {
                              _categoryIds.add(id);
                            } else {
                              _categoryIds.remove(id);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Text('แท็ก', style: Theme.of(context).textTheme.labelLarge),
                        const Spacer(),
                        if (_tagIds.length >= 2)
                          SegmentedButton<TagFilterLogic>(
                            segments: const [
                              ButtonSegment(
                                value: TagFilterLogic.and,
                                label: Text('AND'),
                              ),
                              ButtonSegment(
                                value: TagFilterLogic.or,
                                label: Text('OR'),
                              ),
                            ],
                            selected: {_tagLogic},
                            onSelectionChanged: (s) =>
                                setState(() => _tagLogic = s.first),
                            style: const ButtonStyle(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                      ],
                    ),
                    if (_tagIds.length >= 2)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          _tagLogic == TagFilterLogic.and
                              ? 'ต้องมีครบทุกแท็กที่เลือก'
                              : 'มีแท็กใดแท็กหนึ่งที่เลือก',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                              ),
                        ),
                      ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _tagSearchController,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: 'ค้นหา #แท็ก',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        suffixIcon: _tagQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close, size: 16),
                                onPressed: () {
                                  _tagSearchController.clear();
                                  setState(() => _tagQuery = '');
                                },
                              )
                            : null,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => _tagQuery = v),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: widget.tags.where((t) {
                        final q = _tagQuery
                            .trim()
                            .replaceFirst(RegExp(r'^#+'), '')
                            .toLowerCase();
                        return q.isEmpty || t.name.toLowerCase().contains(q);
                      }).map((t) {
                        final id = t.id!;
                        final selected = _tagIds.contains(id);
                        return FilterChip(
                          label: Text('#${t.name}'),
                          selected: selected,
                          onSelected: (v) => setState(() {
                            if (v) {
                              _tagIds.add(id);
                            } else {
                              _tagIds.remove(id);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _promptSavePreset,
                    icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                    label: const Text('บันทึก Preset'),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        widget.onApply(_buildFilter());
                        Navigator.of(context).pop();
                      },
                      child: const Text('ใช้ตัวกรอง'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

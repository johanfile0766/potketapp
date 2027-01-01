import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_icons.dart';
import '../models/category.dart';
import '../models/enums.dart';
import '../models/filter_preset.dart';
import '../models/money_utils.dart';
import '../models/tag.dart';
import '../models/wallet.dart';
import '../providers/app_settings_provider.dart';
import '../providers/finance_provider.dart';
import '../widgets/filter_sheet.dart';
import '../widgets/icon_color_picker.dart';

// ==================== Wallets Management ====================

class ManageWalletsScreen extends StatelessWidget {
  const ManageWalletsScreen({super.key});

  Future<void> _editWallet(BuildContext context, {Wallet? existing}) async {
    final finance = context.read<FinanceProvider>();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final balCtrl = TextEditingController(
      text: existing != null
          ? MoneyUtils.toPlainDecimal(existing.initialBalanceSatang)
          : '0',
    );
    var walletType = existing?.walletType ?? WalletType.cash;
    var color = existing?.color ?? AppIcons.palette.first;
    var icon = existing?.icon ?? walletType.dbValue;
    var archived = existing?.isArchived ?? false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          Future<void> save() async {
            final name = nameCtrl.text.trim();
            final bal = MoneyUtils.parseToSatang(
              balCtrl.text,
              allowNegative: true,
              allowZero: true,
            );
            if (name.isEmpty || bal == null) return;
            await finance.saveWallet(
              Wallet(
                id: existing?.id,
                name: name,
                walletType: walletType,
                initialBalanceSatang: bal,
                color: color,
                icon: icon,
                isArchived: archived,
                createdAt: existing?.createdAt ??
                    DateTime.now().millisecondsSinceEpoch,
              ),
            );
            if (ctx.mounted) Navigator.pop(ctx);
          }

          return SizedBox(
            height: MediaQuery.sizeOf(ctx).height * 0.88,
            child: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 12, 8),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                        Expanded(
                          child: Text(
                            existing == null ? 'เพิ่มกระเป๋าเงิน' : 'แก้ไขกระเป๋าเงิน',
                            style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        IconButton.filled(
                          tooltip: 'บันทึกกระเป๋าเงิน',
                          onPressed: save,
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
                          controller: nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'ชื่อกระเป๋า / บัญชี',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<WalletType>(
                          initialValue: walletType,
                          decoration: const InputDecoration(
                            labelText: 'ประเภทกระเป๋า',
                            border: OutlineInputBorder(),
                          ),
                          items: WalletType.values
                              .map((w) => DropdownMenuItem(value: w, child: Text(w.labelTh)))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => walletType = v);
                          },
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: balCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'ยอดยกมาเริ่มต้น',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text('สี'),
                        const SizedBox(height: 8),
                        ColorPalettePicker(
                          selectedColor: color,
                          onSelected: (c) => setState(() => color = c),
                        ),
                        const SizedBox(height: 12),
                        const Text('อิโมจิ / ไอคอน'),
                        const SizedBox(height: 8),
                        IconKeyPicker(
                          selectedIcon: icon,
                          accentColor: color,
                          onSelected: (k) => setState(() => icon = k),
                        ),
                        if (existing != null)
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('ซ่อนกระเป๋านี้ (Archive)'),
                            value: archived,
                            onChanged: (v) => setState(() => archived = v),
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
                        onPressed: save,
                        icon: const Icon(Icons.check),
                        label: const Text('บันทึก'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    nameCtrl.dispose();
    balCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final sym = context.watch<AppSettingsProvider>().currencySymbol;

    return Scaffold(
      appBar: AppBar(title: const Text('จัดการกระเป๋าเงิน')),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        itemCount: finance.allWallets.length,
        separatorBuilder: (_, __) => const SizedBox(height: 6),
        itemBuilder: (_, i) {
          final w = finance.allWallets[i];
          final bal = finance.walletBalancesSatang[w.id] ?? w.initialBalanceSatang;
          return Card(
            elevation: 0,
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: Color(w.color).withValues(alpha: 0.16),
                child: AppIcons.buildGlyph(w.icon, color: Color(w.color)),
              ),
              title: Text(
                w.isArchived ? '${w.name} (ซ่อนแล้ว)' : w.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${w.walletType.labelTh} • ยอดคงเหลือ ${MoneyUtils.formatSatang(bal, symbol: sym)}',
              ),
              trailing: const Icon(Icons.edit_outlined, size: 18),
              onTap: () => _editWallet(context, existing: w),
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editWallet(context),
        icon: const Icon(Icons.add),
        label: const Text('เพิ่มกระเป๋า'),
      ),
    );
  }
}

// ==================== Categories Management ====================

class ManageCategoriesScreen extends StatefulWidget {
  const ManageCategoriesScreen({super.key});

  @override
  State<ManageCategoriesScreen> createState() => _ManageCategoriesScreenState();
}

class _ManageCategoriesScreenState extends State<ManageCategoriesScreen> {
  TransactionType _type = TransactionType.expense;

  Future<void> _editCategory({CategoryModel? existing}) async {
    final finance = context.read<FinanceProvider>();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    var color = existing?.color ?? AppIcons.palette.first;
    var icon = existing?.icon ?? 'category';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final canSave = nameCtrl.text.trim().isNotEmpty;
          Future<void> save() async {
            final name = nameCtrl.text.trim();
            if (name.isEmpty) return;
            await finance.saveCategory(
              CategoryModel(
                id: existing?.id,
                name: name,
                type: existing?.type ?? _type,
                color: color,
                icon: icon,
                sortOrder: existing?.sortOrder ??
                    finance.categoriesByType(_type).length,
              ),
            );
            if (ctx.mounted) Navigator.pop(ctx);
          }

          return SizedBox(
            height: MediaQuery.sizeOf(ctx).height * 0.88,
            child: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
              child: Column(
                children: [
                  // Pinned header with close (X) and always-visible check (✓) save button
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 12, 8),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                        Expanded(
                          child: Text(
                            existing == null ? 'สร้างหมวดหมู่ใหม่' : 'แก้ไขหมวดหมู่',
                            style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        IconButton.filled(
                          tooltip: 'บันทึกหมวดหมู่',
                          onPressed: canSave ? save : null,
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
                          controller: nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'ชื่อหมวดหมู่',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 14),
                        const Text('สีหมวดหมู่'),
                        const SizedBox(height: 8),
                        ColorPalettePicker(
                          selectedColor: color,
                          onSelected: (c) => setState(() => color = c),
                        ),
                        const SizedBox(height: 14),
                        const Text('อิโมจิ / ไอคอนหมวดหมู่'),
                        const SizedBox(height: 8),
                        IconKeyPicker(
                          selectedIcon: icon,
                          accentColor: color,
                          onSelected: (k) => setState(() => icon = k),
                        ),
                      ],
                    ),
                  ),
                  // Pinned bottom save button so it is never hidden under the emoji grid
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton.icon(
                        onPressed: canSave ? save : null,
                        icon: const Icon(Icons.check),
                        label: const Text('บันทึกหมวดหมู่'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    nameCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final items = finance.categoriesByType(_type);

    return Scaffold(
      appBar: AppBar(title: const Text('จัดการหมวดหมู่')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<TransactionType>(
              segments: const [
                ButtonSegment(value: TransactionType.expense, label: Text('รายจ่าย')),
                ButtonSegment(value: TransactionType.income, label: Text('รายรับ')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: items.length,
              onReorder: (oldIndex, newIndex) {
                if (newIndex > oldIndex) newIndex--;
                final reordered = [...items];
                final moved = reordered.removeAt(oldIndex);
                reordered.insert(newIndex, moved);
                finance.reorderCategories(reordered);
              },
              itemBuilder: (_, i) {
                final c = items[i];
                return ListTile(
                  key: ValueKey(c.id),
                  leading: CircleAvatar(
                    backgroundColor: Color(c.color).withValues(alpha: 0.16),
                    child: AppIcons.buildGlyph(c.icon, color: Color(c.color)),
                  ),
                  title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => _editCategory(existing: c),
                      ),
                      const Icon(Icons.drag_handle),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editCategory(),
        icon: const Icon(Icons.add),
        label: const Text('เพิ่มหมวด'),
      ),
    );
  }
}

// ==================== Tags Management (with Merge) ====================

class ManageTagsScreen extends StatefulWidget {
  const ManageTagsScreen({super.key});

  @override
  State<ManageTagsScreen> createState() => _ManageTagsScreenState();
}

class _ManageTagsScreenState extends State<ManageTagsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _editTag(BuildContext context, {TagModel? existing, String? prefillName}) async {
    final finance = context.read<FinanceProvider>();
    final nameCtrl = TextEditingController(text: existing?.name ?? prefillName ?? '');
    var color = existing?.color ?? AppIcons.palette[10];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            16 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  existing == null ? 'เพิ่มแท็กใหม่' : 'แก้ไขแท็ก',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'ชื่อแท็ก (ไม่ต้องใส่ #)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                ColorPalettePicker(
                  selectedColor: color,
                  onSelected: (c) => setState(() => color = c),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) return;
                      if (existing == null) {
                        await finance.createOrGetTag(name, color: color);
                      } else {
                        await finance.updateTag(existing.copyWith(name: name, color: color));
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: const Text('บันทึก'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    nameCtrl.dispose();
  }

  Future<void> _mergeTagDialog(BuildContext context, TagModel source) async {
    final finance = context.read<FinanceProvider>();
    final candidates = finance.tags.where((t) => t.id != source.id).toList();
    if (candidates.isEmpty) return;

    int targetId = candidates.first.id!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text('รวมแท็ก "#${source.name}" ไปยัง...'),
          content: DropdownButtonFormField<int>(
            initialValue: targetId,
            items: candidates
                .map((t) => DropdownMenuItem(value: t.id, child: Text('#${t.name}')))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => targetId = v);
            },
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ยกเลิก')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('รวมแท็ก')),
          ],
        ),
      ),
    );
    if (confirmed == true && source.id != null) {
      await finance.mergeTags(sourceTagId: source.id!, targetTagId: targetId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final cleanQ = _query.trim().replaceFirst(RegExp(r'^#+'), '').toLowerCase();
    final filtered = cleanQ.isEmpty
        ? finance.tags
        : finance.tags.where((t) => t.name.toLowerCase().contains(cleanQ)).toList();

    return Scaffold(
      appBar: AppBar(title: Text('จัดการแท็ก (${finance.tags.length})')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                isDense: true,
                labelText: 'ค้นหา #แท็ก',
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, i) {
                final t = filtered[i];
                return Card(
                  elevation: 0,
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Color(t.color).withValues(alpha: 0.16),
                      child: Text(
                        '#',
                        style: TextStyle(
                          color: Color(t.color),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    title: Text(
                      '#${t.name}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) {
                        if (v == 'edit') _editTag(context, existing: t);
                        if (v == 'merge') _mergeTagDialog(context, t);
                        if (v == 'delete' && t.id != null) finance.deleteTag(t.id!);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('แก้ไข / เปลี่ยนสี')),
                        PopupMenuItem(value: 'merge', child: Text('รวมเข้ากับแท็กอื่น')),
                        PopupMenuItem(value: 'delete', child: Text('ลบแท็ก')),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _editTag(
          context,
          prefillName: _query.trim().replaceFirst(RegExp(r'^#+'), ''),
        ),
        icon: const Icon(Icons.add),
        label: const Text('เพิ่มแท็ก'),
      ),
    );
  }
}

// ==================== Filter Presets Management ====================

class ManageFilterPresetsScreen extends StatelessWidget {
  const ManageFilterPresetsScreen({super.key});

  Future<void> _savePreset(
    BuildContext context,
    FinanceProvider finance,
    String name,
    TransactionFilter f,
  ) async {
    await finance.saveFilterPreset(
      FilterPreset(
        name: name,
        queryText: f.queryText,
        typeFilter: f.typeFilter?.dbValue ?? 'all',
        walletIds: f.walletIds,
        categoryIds: f.categoryIds,
        tagIds: f.tagIds,
        tagLogic: f.tagLogic,
        recurrenceFilter: f.recurrenceFilter,
        dateScope: f.dateScope,
        sortOrder: finance.filterPresets.length,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> _createPreset(
    BuildContext context,
    FinanceProvider finance,
  ) async {
    await FilterSheet.show(
      context,
      initialFilter: const TransactionFilter(),
      wallets: finance.allWallets,
      categories: finance.categories,
      tags: finance.tags,
      onApply: (f) async {
        if (!context.mounted) return;
        final ctrl = TextEditingController();
        final name = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('ตั้งชื่อ Filter Preset'),
            content: TextField(
              controller: ctrl,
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
                  final text = ctrl.text.trim();
                  if (text.isNotEmpty) Navigator.pop(ctx, text);
                },
                child: const Text('บันทึก'),
              ),
            ],
          ),
        );
        ctrl.dispose();
        if (name != null && name.isNotEmpty && context.mounted) {
          await _savePreset(context, finance, name, f);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('บันทึก Preset "$name" แล้ว')),
            );
          }
        }
      },
      onSavePreset: (name, f) => _savePreset(context, finance, name, f),
    );
  }

  Future<void> _renamePreset(BuildContext context, FilterPreset preset) async {
    final ctrl = TextEditingController(text: preset.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('เปลี่ยนชื่อ Preset'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('ยกเลิก')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName != null && newName.isNotEmpty && context.mounted) {
      await context
          .read<FinanceProvider>()
          .saveFilterPreset(preset.copyWith(name: newName));
    }
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final presets = finance.filterPresets;

    return Scaffold(
      appBar: AppBar(title: const Text('จัดการ Filter Presets')),
      body: presets.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.bookmark_border_outlined,
                      size: 56,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'ยังไม่มี Filter Preset',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Filter Preset คือปุ่มลัดบันทึกตัวกรองที่ใช้บ่อย '
                      '(เช่น #รถ AND #ซ่อมบำรุง หรือเฉพาะค่ากาแฟ)',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => _createPreset(context, finance),
                      icon: const Icon(Icons.bookmark_add_outlined),
                      label: const Text('สร้าง Preset แรก'),
                    ),
                  ],
                ),
              ),
            )
          : ReorderableListView.builder(
              itemCount: presets.length,
              onReorder: (oldIndex, newIndex) {
                if (newIndex > oldIndex) newIndex--;
                final reordered = [...presets];
                final moved = reordered.removeAt(oldIndex);
                reordered.insert(newIndex, moved);
                finance.reorderFilterPresets(reordered);
              },
              itemBuilder: (_, i) {
                final p = presets[i];
                return ListTile(
                  key: ValueKey(p.id),
                  leading: const Icon(Icons.bookmark_outline),
                  title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'แท็ก ${p.tagIds.length} (${p.tagLogic.dbValue}) • ${p.recurrenceFilter.labelTh} • ${p.dateScope.labelTh}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        onPressed: () => _renamePreset(context, p),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        onPressed: () {
                          if (p.id != null) finance.deleteFilterPreset(p.id!);
                        },
                      ),
                      const Icon(Icons.drag_handle),
                    ],
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _createPreset(context, finance),
        icon: const Icon(Icons.bookmark_add_outlined),
        label: const Text('สร้าง Preset'),
      ),
    );
  }
}

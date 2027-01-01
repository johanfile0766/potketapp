import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/app_icons.dart';
import '../models/category.dart';
import '../models/enums.dart';
import '../models/money_utils.dart';
import '../models/transaction_record.dart';
import '../providers/analytics_provider.dart';
import '../providers/app_settings_provider.dart';
import '../providers/budget_provider.dart';
import '../providers/finance_provider.dart';
import '../services/recurrence_service.dart';
import '../services/smart_entry_service.dart';
import '../widgets/amount_keypad_sheet.dart';
import '../widgets/icon_color_picker.dart';
import 'recurring_rules_screen.dart';

enum _InstallmentEndMode { count, endDate }

class TransactionFormScreen extends StatefulWidget {
  const TransactionFormScreen({
    super.key,
    this.existing,
    this.prefill,
  });

  final TransactionRecord? existing;
  final SmartEntryParsed? prefill;

  @override
  State<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends State<TransactionFormScreen> {
  late TransactionType _type;
  late int _amountSatang;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _installmentCountCtrl;
  late final TextEditingController _tagSearchCtrl;
  String _tagQuery = '';
  int? _categoryId;
  int? _walletId;
  late Set<int> _selectedTagIds;
  final List<String> _pendingTagNames = [];
  late DateTime _dateTime;
  late ReminderOffsetOption _reminderOption;

  // Recurrence / Installment options (enabled for new OR single existing transactions)
  bool _enableRecurrence = false;
  RecurrenceIntervalType _intervalType = RecurrenceIntervalType.monthly;
  int _intervalValue = 1;
  bool _enableInstallment = false;
  _InstallmentEndMode _installmentEndMode = _InstallmentEndMode.count;
  int _installmentCount = 3;
  DateTime _installmentEndDate = DateTime.now().add(const Duration(days: 90));
  DateTime? _recurrenceEndDate;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;
  bool get _isEditingSingle =>
      _isEditing &&
      widget.existing!.recurringRuleId == null &&
      widget.existing!.installmentGroupId == null;
  bool get _canConfigureSchedule => !_isEditing || _isEditingSingle;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final p = widget.prefill;
    final finance = context.read<FinanceProvider>();
    _type = e?.type ?? p?.type ?? TransactionType.expense;
    _amountSatang = e?.amountSatang ?? p?.amountSatang ?? 0;
    _noteCtrl = TextEditingController(text: e?.note ?? p?.note ?? '');
    _installmentCountCtrl = TextEditingController(text: '$_installmentCount');
    _tagSearchCtrl = TextEditingController();
    _categoryId = e?.categoryId ??
        p?.categoryId ??
        finance.categoriesByType(_type).firstOrNull?.id;
    _walletId = e?.walletId ?? p?.walletId ?? finance.wallets.firstOrNull?.id;
    _selectedTagIds = e?.tags.map((t) => t.id!).toSet() ?? <int>{};
    if (e == null && p != null && p.tagNames.isNotEmpty) {
      // Match existing tags immediately; defer creating new tags until Save
      // so closing the form without saving never pollutes the tags table.
      for (final name in p.tagNames) {
        final existingTag = finance.tags
            .where((t) => t.name.toLowerCase() == name.toLowerCase())
            .firstOrNull;
        if (existingTag?.id != null) {
          _selectedTagIds.add(existingTag!.id!);
        } else if (!_pendingTagNames
            .any((n) => n.toLowerCase() == name.toLowerCase())) {
          _pendingTagNames.add(name);
        }
      }
    }
    _dateTime = e != null
        ? DateTime.fromMillisecondsSinceEpoch(e.transactionAt)
        : DateTime.now();

    if (e?.reminderAt != null) {
      final diffMin = (e!.transactionAt - e.reminderAt!) ~/ 60000;
      _reminderOption = ReminderOffsetOption.fromMinutes(diffMin);
    } else {
      _reminderOption = ReminderOffsetOption.none;
    }
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _installmentCountCtrl.dispose();
    _tagSearchCtrl.dispose();
    super.dispose();
  }

  void _setInstallmentCount(int value, {bool syncTextField = true}) {
    final clamped = value.clamp(2, 240);
    setState(() {
      _installmentCount = clamped;
      if (syncTextField) {
        final text = '$clamped';
        _installmentCountCtrl.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
    });
  }

  Future<void> _openKeypad() async {
    final sym = context.read<AppSettingsProvider>().currencySymbol;
    final result = await AmountKeypadSheet.show(
      context,
      initialSatang: _amountSatang,
      currencySymbol: sym,
      title: _enableInstallment ? 'ราคารวมทั้งหมด (ก่อนแบ่งงวด)' : 'ระบุจำนวนเงิน',
    );
    if (result != null) {
      setState(() => _amountSatang = result);
    }
  }

  Future<void> _pickDateTime() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _dateTime,
      firstDate: DateTime(2015),
      lastDate: DateTime(2040),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_dateTime),
    );
    setState(() {
      _dateTime = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime?.hour ?? _dateTime.hour,
        pickedTime?.minute ?? _dateTime.minute,
      );
    });
  }

  Future<void> _createInlineCategory() async {
    final finance = context.read<FinanceProvider>();
    final nameCtrl = TextEditingController();
    var color = AppIcons.palette.first;
    var icon = AppIcons.toEmojiKey('✨');

    final createdId = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final canSave = nameCtrl.text.trim().isNotEmpty;
          Future<void> save() async {
            final name = nameCtrl.text.trim();
            if (name.isEmpty) return;
            final newCat = CategoryModel(
              name: name,
              type: _type,
              color: color,
              icon: icon,
              sortOrder: finance.categoriesByType(_type).length,
            );
            final id = await finance.dbHelper.insertCategory(newCat);
            await finance.loadAll();
            if (ctx.mounted) Navigator.pop(ctx, id);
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
                            'สร้างหมวดหมู่${_type.labelTh}ใหม่',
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
                          autofocus: true,
                          decoration: const InputDecoration(
                            labelText: 'ชื่อหมวดหมู่',
                            border: OutlineInputBorder(),
                            hintText: 'เช่น ชาไข่มุก, ของใช้สัตว์เลี้ยง',
                          ),
                          onChanged: (_) => setModalState(() {}),
                        ),
                        const SizedBox(height: 14),
                        const Text('สีหมวดหมู่'),
                        const SizedBox(height: 8),
                        ColorPalettePicker(
                          selectedColor: color,
                          onSelected: (c) => setModalState(() => color = c),
                        ),
                        const SizedBox(height: 14),
                        const Text('อิโมจิ / ไอคอน'),
                        const SizedBox(height: 8),
                        IconKeyPicker(
                          selectedIcon: icon,
                          accentColor: color,
                          onSelected: (k) => setModalState(() => icon = k),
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
                        onPressed: canSave ? save : null,
                        icon: const Icon(Icons.check),
                        label: const Text('สร้างและเลือกหมวดนี้'),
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
    if (createdId != null && mounted) {
      setState(() => _categoryId = createdId);
    }
  }

  Future<void> _createInlineTag({String? prefill}) async {
    final cleanPrefill = (prefill ?? '').trim().replaceFirst(RegExp(r'^#+'), '');
    if (cleanPrefill.isNotEmpty) {
      final tag = await context.read<FinanceProvider>().createOrGetTag(cleanPrefill);
      if (mounted && tag.id != null) {
        setState(() {
          _selectedTagIds.add(tag.id!);
          _tagSearchCtrl.clear();
          _tagQuery = '';
        });
      }
      return;
    }

    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('สร้างแท็กใหม่'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'ชื่อแท็ก (ไม่ต้องใส่ #)',
            hintText: 'เช่น รถ, ซ่อมบำรุง',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          FilledButton(
            onPressed: () {
              final t = ctrl.text.trim();
              if (t.isNotEmpty) Navigator.pop(ctx, t);
            },
            child: const Text('สร้าง'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null && mounted) {
      final tag = await context.read<FinanceProvider>().createOrGetTag(name);
      if (mounted && tag.id != null) {
        setState(() => _selectedTagIds.add(tag.id!));
      }
    }
  }

  List<InstallmentScheduleItem>? _tryComputePreview() {
    if (!_enableInstallment || _amountSatang <= 0) return null;
    try {
      return RecurrenceService.buildInstallmentSchedule(
        totalSatang: _amountSatang,
        startAt: _dateTime,
        intervalType: _intervalType,
        intervalValue: _intervalValue,
        count: _installmentEndMode == _InstallmentEndMode.count
            ? _installmentCount
            : null,
        endAt: _installmentEndMode == _InstallmentEndMode.endDate
            ? _installmentEndDate
            : null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _save() async {
    if (_enableInstallment &&
        _canConfigureSchedule &&
        _installmentEndMode == _InstallmentEndMode.count) {
      final reparsed = int.tryParse(_installmentCountCtrl.text.trim());
      if (reparsed != null) {
        _setInstallmentCount(reparsed);
      } else {
        _setInstallmentCount(_installmentCount);
      }
    }
    if (_amountSatang <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('กรุณาระบุจำนวนเงินมากกว่า 0')),
      );
      return;
    }
    if (_categoryId == null || _walletId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('กรุณาเลือกหมวดหมู่และกระเป๋าเงิน')),
      );
      return;
    }

    setState(() => _saving = true);
    final finance = context.read<FinanceProvider>();
    final analytics = context.read<AnalyticsProvider>();
    final budgets = context.read<BudgetProvider>();
    final sym = context.read<AppSettingsProvider>().currencySymbol;

    try {
      // Persist any deferred Smart-Bar tags only now that the user confirmed Save.
      if (_pendingTagNames.isNotEmpty) {
        for (final name in List<String>.from(_pendingTagNames)) {
          final tag = await finance.createOrGetTag(name);
          if (tag.id != null) _selectedTagIds.add(tag.id!);
        }
        _pendingTagNames.clear();
      }
      if (_enableInstallment && _canConfigureSchedule) {
        final preview = _tryComputePreview();
        if (preview == null || preview.isEmpty) {
          throw ArgumentError('ไม่สามารถสร้างตารางผ่อนได้ กรุณาตรวจสอบงวดหรือวันสิ้นสุด');
        }
        final confirmed = await _confirmInstallmentPreviewDialog(preview, sym);
        if (confirmed != true) {
          setState(() => _saving = false);
          return;
        }
        if (_isEditingSingle && widget.existing?.id != null) {
          await finance.convertSingleToInstallmentPlan(
            existingTransactionId: widget.existing!.id!,
            type: _type,
            totalSatang: _amountSatang,
            note: _noteCtrl.text,
            categoryId: _categoryId!,
            walletId: _walletId!,
            tagIds: _selectedTagIds.toList(),
            startAt: _dateTime,
            intervalType: _intervalType,
            intervalValue: _intervalValue,
            count: _installmentEndMode == _InstallmentEndMode.count
                ? _installmentCount
                : null,
            endAt: _installmentEndMode == _InstallmentEndMode.endDate
                ? _installmentEndDate
                : null,
            reminderOffsetMinutes: _reminderOption.minutes,
          );
        } else {
          await finance.addInstallmentPlan(
            type: _type,
            totalSatang: _amountSatang,
            note: _noteCtrl.text,
            categoryId: _categoryId!,
            walletId: _walletId!,
            tagIds: _selectedTagIds.toList(),
            startAt: _dateTime,
            intervalType: _intervalType,
            intervalValue: _intervalValue,
            count: _installmentEndMode == _InstallmentEndMode.count
                ? _installmentCount
                : null,
            endAt: _installmentEndMode == _InstallmentEndMode.endDate
                ? _installmentEndDate
                : null,
            reminderOffsetMinutes: _reminderOption.minutes,
          );
        }
      } else if (_enableRecurrence && _canConfigureSchedule) {
        if (_isEditingSingle && widget.existing?.id != null) {
          await finance.convertSingleToRecurring(
            existingTransactionId: widget.existing!.id!,
            type: _type,
            amountSatang: _amountSatang,
            note: _noteCtrl.text,
            categoryId: _categoryId!,
            walletId: _walletId!,
            tagIds: _selectedTagIds.toList(),
            startAt: _dateTime,
            intervalType: _intervalType,
            intervalValue: _intervalValue,
            endAt: _recurrenceEndDate,
            reminderOffsetMinutes: _reminderOption.minutes,
          );
        } else {
          await finance.addRecurringTransaction(
            type: _type,
            amountSatang: _amountSatang,
            note: _noteCtrl.text,
            categoryId: _categoryId!,
            walletId: _walletId!,
            tagIds: _selectedTagIds.toList(),
            startAt: _dateTime,
            intervalType: _intervalType,
            intervalValue: _intervalValue,
            endAt: _recurrenceEndDate,
            reminderOffsetMinutes: _reminderOption.minutes,
          );
        }
      } else if (_isEditing) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final status = widget.existing!.status == TransactionStatus.cancelled
            ? TransactionStatus.cancelled
            : (_dateTime.millisecondsSinceEpoch <= nowMs
                ? TransactionStatus.posted
                : TransactionStatus.scheduled);
        await finance.updateTransaction(
          widget.existing!,
          type: _type,
          amountSatang: _amountSatang,
          note: _noteCtrl.text,
          categoryId: _categoryId!,
          walletId: _walletId!,
          tagIds: _selectedTagIds.toList(),
          transactionAt: _dateTime,
          status: status,
          reminderOffsetMinutes: _reminderOption.minutes,
        );
      } else {
        await finance.addSingleTransaction(
          type: _type,
          amountSatang: _amountSatang,
          note: _noteCtrl.text,
          categoryId: _categoryId!,
          walletId: _walletId!,
          tagIds: _selectedTagIds.toList(),
          transactionAt: _dateTime,
          reminderOffsetMinutes: _reminderOption.minutes,
        );
      }

      await Future.wait([analytics.refresh(), budgets.refresh()]);
      final didConvert = _isEditingSingle &&
          (_enableInstallment || _enableRecurrence) &&
          _canConfigureSchedule;
      if (mounted) Navigator.of(context).pop(didConvert ? 'converted' : true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('บันทึกไม่สำเร็จ: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool?> _confirmInstallmentPreviewDialog(
    List<InstallmentScheduleItem> schedule,
    String sym,
  ) {
    final fmt = DateFormat('d MMM yyyy', 'th');
    final sumSatang = schedule.fold<int>(0, (s, item) => s + item.amountSatang);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('พรีวิวตารางแบ่งจ่าย (${schedule.length} งวด)'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Text('รวมสุทธิทุกงวด:'),
                  const Spacer(),
                  Text(
                    MoneyUtils.formatSatang(sumSatang, symbol: sym),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              const Divider(),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: schedule.length,
                  itemBuilder: (_, i) {
                    final item = schedule[i];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Text(
                            'งวด ${item.index}/${item.total}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(width: 8),
                          Text(fmt.format(item.dateTime)),
                          const Spacer(),
                          Text(
                            MoneyUtils.formatSatang(item.amountSatang, symbol: sym),
                            style: const TextStyle(
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('แก้ไข'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ยืนยันบันทึกทั้งหมด'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final finance = context.watch<FinanceProvider>();
    final sym = context.watch<AppSettingsProvider>().currencySymbol;
    final cats = finance.categoriesByType(_type);
    if (_categoryId == null || !cats.any((c) => c.id == _categoryId)) {
      _categoryId = cats.firstOrNull?.id;
    }
    final wallets = _isEditing ? finance.allWallets : finance.wallets;
    if (_walletId == null || !wallets.any((w) => w.id == _walletId)) {
      _walletId = wallets.firstOrNull?.id;
    }
    final dtFmt = DateFormat('EEE d MMM yyyy • HH:mm', 'th');
    final preview = _tryComputePreview();

    final isIncome = _type == TransactionType.income;
    final heroColor = isIncome ? const Color(0xFF10B981) : const Color(0xFFE05252);
    final selectedCat = cats.where((c) => c.id == _categoryId).firstOrNull;

    return Scaffold(
      body: Column(
        children: [
          // Bold colored hero amount header matching Screenshot 4
          Container(
            width: double.infinity,
            color: heroColor,
            padding: EdgeInsets.fromLTRB(
              8,
              MediaQuery.paddingOf(context).top + 6,
              16,
              18,
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Text(
                        _isEditing ? 'แก้ไขรายการธุรกรรม' : 'เพิ่มรายการธุรกรรม',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
                const SizedBox(height: 10),
                InkWell(
                  onTap: _openKeypad,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.55),
                              width: 1.5,
                            ),
                          ),
                          child: selectedCat != null
                              ? AppIcons.buildGlyph(
                                  selectedCat.icon,
                                  color: Colors.white,
                                  size: 24,
                                )
                              : const Icon(Icons.dialpad, color: Colors.white),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                _enableInstallment ? 'ราคารวมทั้งหมด' : _type.labelTh,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.8),
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                MoneyUtils.formatSatang(_amountSatang, symbol: ''),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 32,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            sym,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                // Shortcut when editing an item that already belongs to a recurring rule
                if (_isEditing &&
                    widget.existing?.recurringRuleId != null &&
                    widget.existing?.installmentGroupId == null) ...[
                  Card(
                    elevation: 0,
                    color: Theme.of(context)
                        .colorScheme
                        .primaryContainer
                        .withValues(alpha: 0.45),
                    child: ListTile(
                      leading: const Icon(Icons.repeat_outlined),
                      title: const Text(
                        'รายการนี้เป็นส่วนหนึ่งของกฎทำซ้ำ',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text('แตะเพื่อแก้ไขทั้งชุด / ลบรายการอนาคตทั้งหมด'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => RecurringRulesScreen(
                              initialRuleId: widget.existing!.recurringRuleId,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                SegmentedButton<TransactionType>(
                  segments: const [
                    ButtonSegment(
                      value: TransactionType.expense,
                      icon: Icon(Icons.north_east_rounded),
                      label: Text('รายจ่าย'),
                    ),
                    ButtonSegment(
                      value: TransactionType.income,
                      icon: Icon(Icons.south_west_rounded),
                      label: Text('รายรับ'),
                    ),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) {
                    setState(() {
                      _type = s.first;
                      _categoryId = finance.categoriesByType(_type).firstOrNull?.id;
                    });
                  },
                ),
                const SizedBox(height: 14),

          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(
              labelText: 'โน้ต / รายละเอียด',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.notes_outlined),
            ),
          ),
          const SizedBox(height: 14),

          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _categoryId,
                  decoration: const InputDecoration(
                    labelText: 'หมวดหมู่',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.category_outlined),
                  ),
                  items: cats
                      .map(
                        (c) => DropdownMenuItem(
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
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _categoryId = v),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'สร้างหมวดหมู่ใหม่',
                onPressed: _createInlineCategory,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          const SizedBox(height: 14),

          DropdownButtonFormField<int>(
            initialValue: _walletId,
            decoration: const InputDecoration(
              labelText: 'กระเป๋าเงิน',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.account_balance_wallet_outlined),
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
            leading: const Icon(Icons.calendar_today_outlined),
            title: Text(dtFmt.format(_dateTime)),
            subtitle: Text(
              _dateTime.isAfter(DateTime.now())
                  ? 'จะบันทึกเป็นสถานะ "รอจ่าย (Scheduled)"'
                  : 'จะบันทึกเป็นสถานะ "บันทึกแล้ว (Posted)"',
            ),
            trailing: const Icon(Icons.edit_outlined, size: 18),
            onTap: _pickDateTime,
          ),
          const SizedBox(height: 14),

          Row(
            children: [
              Text('แท็ก # (เลือกได้หลายอัน)', style: Theme.of(context).textTheme.labelLarge),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _createInlineTag(prefill: _tagQuery),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('สร้าง # ใหม่'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          TextField(
            controller: _tagSearchCtrl,
            decoration: InputDecoration(
              isDense: true,
              labelText: 'ค้นหา #แท็ก หรือพิมพ์เพื่อสร้างใหม่',
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: _tagQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () {
                        _tagSearchCtrl.clear();
                        setState(() => _tagQuery = '');
                      },
                    )
                  : null,
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _tagQuery = v),
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final cleanQ = _tagQuery.trim().replaceFirst(RegExp(r'^#+'), '').toLowerCase();
              final filteredTags = cleanQ.isEmpty
                  ? finance.tags
                  : finance.tags
                      .where((t) => t.name.toLowerCase().contains(cleanQ))
                      .toList();
              final hasExact = cleanQ.isNotEmpty &&
                  finance.tags.any((t) => t.name.toLowerCase() == cleanQ);

              return Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (cleanQ.isNotEmpty && !hasExact)
                    ActionChip(
                      avatar: const Icon(Icons.add, size: 16),
                      label: Text('สร้าง #${_tagQuery.trim().replaceFirst(RegExp(r'^#+'), '')}'),
                      onPressed: () => _createInlineTag(prefill: _tagQuery),
                    ),
                  ..._pendingTagNames.map((pending) {
                    return InputChip(
                      label: Text('#$pending (ใหม่)'),
                      selected: true,
                      onDeleted: () =>
                          setState(() => _pendingTagNames.remove(pending)),
                    );
                  }),
                  ...filteredTags.map((tag) {
                    final selected = _selectedTagIds.contains(tag.id);
                    return FilterChip(
                      label: Text('#${tag.name}'),
                      selected: selected,
                      onSelected: (v) => setState(() {
                        if (v && tag.id != null) {
                          _selectedTagIds.add(tag.id!);
                        } else {
                          _selectedTagIds.remove(tag.id);
                        }
                      }),
                    );
                  }),
                ],
              );
            },
          ),
          const SizedBox(height: 14),

          DropdownButtonFormField<ReminderOffsetOption>(
            initialValue: _reminderOption,
            decoration: const InputDecoration(
              labelText: 'การแจ้งเตือน (Reminder)',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.notifications_outlined),
            ),
            items: ReminderOffsetOption.values
                .map((r) => DropdownMenuItem(value: r, child: Text(r.labelTh)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _reminderOption = v);
            },
          ),

          if (_canConfigureSchedule) ...[
            const SizedBox(height: 14),
            Card(
              elevation: 0,
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    if (_isEditingSingle)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          'แปลงรายการที่บันทึกแล้วนี้เป็นรายการทำซ้ำหรือแบ่งจ่ายได้ทันที (ระบบจะแทนที่รายการเดิมแบบ Atomic)',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('ทำซ้ำอัตโนมัติ (Recurrence)'),
                      subtitle: const Text('รายวัน, วันทำงาน, สัปดาห์, เดือน (Clamp 31), ปี'),
                      value: _enableRecurrence,
                      onChanged: (v) => setState(() {
                        _enableRecurrence = v;
                        if (v) _enableInstallment = false;
                      }),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('แบ่งจ่าย / ผ่อนชำระ (Installment)'),
                      subtitle: const Text('หารยอดเป๊ะระดับสตางค์ ปัดเศษไว้ที่งวดสุดท้าย'),
                      value: _enableInstallment,
                      onChanged: (v) => setState(() {
                        _enableInstallment = v;
                        if (v) _enableRecurrence = false;
                      }),
                    ),
                    if (_enableRecurrence || _enableInstallment) ...[
                      const Divider(),
                      DropdownButtonFormField<RecurrenceIntervalType>(
                        initialValue: _intervalType,
                        decoration: const InputDecoration(
                          labelText: 'รอบการทำซ้ำ',
                          border: OutlineInputBorder(),
                        ),
                        items: RecurrenceIntervalType.values
                            .map((i) => DropdownMenuItem(value: i, child: Text(i.labelTh)))
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() {
                            _intervalType = v;
                            _intervalValue = v.minValue;
                          });
                        },
                      ),
                      if (_intervalType.hasCustomValue) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Text(_intervalType.describe(_intervalValue)),
                            Expanded(
                              child: Slider(
                                value: _intervalValue.toDouble(),
                                min: _intervalType.minValue.toDouble(),
                                max: _intervalType.maxValue.toDouble(),
                                divisions: _intervalType.maxValue - _intervalType.minValue,
                                label: '$_intervalValue',
                                onChanged: (v) =>
                                    setState(() => _intervalValue = v.round()),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                    if (_enableRecurrence) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final initialEnd = (_recurrenceEndDate != null &&
                                  !_recurrenceEndDate!.isBefore(_dateTime))
                              ? _recurrenceEndDate!
                              : _dateTime.add(const Duration(days: 180));
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: initialEnd,
                            firstDate: _dateTime,
                            lastDate: DateTime(2040),
                          );
                          if (picked != null) {
                            setState(() => _recurrenceEndDate = picked);
                          }
                        },
                        icon: const Icon(Icons.event),
                        label: Text(
                          _recurrenceEndDate == null
                              ? 'ไม่มีวันสิ้นสุด (ทำซ้ำต่อเนื่อง)'
                              : 'สิ้นสุด: ${DateFormat('d MMM yyyy', 'th').format(_recurrenceEndDate!)}',
                        ),
                      ),
                    ],
                    if (_enableInstallment) ...[
                      const SizedBox(height: 10),
                      SegmentedButton<_InstallmentEndMode>(
                        segments: const [
                          ButtonSegment(
                            value: _InstallmentEndMode.count,
                            label: Text('ระบุจำนวนงวด (N)'),
                          ),
                          ButtonSegment(
                            value: _InstallmentEndMode.endDate,
                            label: Text('ระบุวันสิ้นสุด'),
                          ),
                        ],
                        selected: {_installmentEndMode},
                        onSelectionChanged: (s) =>
                            setState(() => _installmentEndMode = s.first),
                      ),
                      const SizedBox(height: 12),
                      if (_installmentEndMode == _InstallmentEndMode.count)
                        Row(
                          children: [
                            const Text('จำนวนงวด:'),
                            const Spacer(),
                            _HoldRepeatStepperButton(
                              icon: Icons.remove_circle_outline,
                              enabled: _installmentCount > 2,
                              tooltip: 'ลดงวด (กดค้างเพื่อลดเร็ว)',
                              onStep: (step) => _setInstallmentCount(_installmentCount - step),
                            ),
                            SizedBox(
                              width: 96,
                              child: TextField(
                                controller: _installmentCountCtrl,
                                textAlign: TextAlign.center,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(3),
                                ],
                                decoration: const InputDecoration(
                                  isDense: true,
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 8,
                                  ),
                                  border: OutlineInputBorder(),
                                  suffixText: 'งวด',
                                ),
                                onChanged: (raw) {
                                  final parsed = int.tryParse(raw);
                                  if (parsed != null && parsed >= 2 && parsed <= 240) {
                                    setState(() => _installmentCount = parsed);
                                  }
                                },
                                onTapOutside: (_) {
                                  final parsed =
                                      int.tryParse(_installmentCountCtrl.text) ?? _installmentCount;
                                  _setInstallmentCount(parsed);
                                  FocusScope.of(context).unfocus();
                                },
                                onEditingComplete: () {
                                  final parsed =
                                      int.tryParse(_installmentCountCtrl.text) ?? 2;
                                  _setInstallmentCount(parsed);
                                  FocusScope.of(context).unfocus();
                                },
                              ),
                            ),
                            _HoldRepeatStepperButton(
                              icon: Icons.add_circle_outline,
                              enabled: _installmentCount < 240,
                              tooltip: 'เพิ่มงวด (กดค้างเพื่อเพิ่มเร็ว)',
                              onStep: (step) => _setInstallmentCount(_installmentCount + step),
                            ),
                          ],
                        )
                      else
                        OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _installmentEndDate.isBefore(_dateTime)
                                  ? _dateTime
                                  : _installmentEndDate,
                              firstDate: _dateTime,
                              lastDate: DateTime(2040),
                            );
                            if (picked != null) {
                              setState(() => _installmentEndDate = picked);
                            }
                          },
                          icon: const Icon(Icons.event),
                          label: Text(
                            'วันสิ้นสุด: ${DateFormat('d MMM yyyy', 'th').format(_installmentEndDate)}',
                          ),
                        ),
                      if (preview != null && preview.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .primaryContainer
                                .withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'พรีวิว: ${preview.length} งวด • งวดแรก ${MoneyUtils.formatSatang(preview.first.amountSatang, symbol: sym)} • งวดสุดท้าย ${MoneyUtils.formatSatang(preview.last.amountSatang, symbol: sym)}',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
                label: Text(
                  _enableInstallment && _canConfigureSchedule
                      ? 'ดูพรีวิวตารางและบันทึก'
                      : (_isEditing ? 'บันทึกการแก้ไข' : 'บันทึกรายการ'),
                ),
              ),
            ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Stepper button supporting single tap AND press-and-hold auto-repeat with acceleration.
/// Uses a single [Listener] to avoid gesture-arena conflicts and release double-stepping.
class _HoldRepeatStepperButton extends StatefulWidget {
  const _HoldRepeatStepperButton({
    required this.icon,
    required this.enabled,
    required this.onStep,
    this.tooltip,
  });

  final IconData icon;
  final bool enabled;
  final ValueChanged<int> onStep;
  final String? tooltip;

  @override
  State<_HoldRepeatStepperButton> createState() =>
      _HoldRepeatStepperButtonState();
}

class _HoldRepeatStepperButtonState extends State<_HoldRepeatStepperButton> {
  Timer? _initialDelayTimer;
  Timer? _repeatTimer;
  int _ticks = 0;
  bool _didRepeat = false;
  bool _isPressed = false;

  void _stopTimers() {
    _initialDelayTimer?.cancel();
    _repeatTimer?.cancel();
    _initialDelayTimer = null;
    _repeatTimer = null;
    _ticks = 0;
  }

  void _onPointerDown(PointerDownEvent _) {
    if (!widget.enabled) return;
    _isPressed = true;
    _didRepeat = false;
    _stopTimers();
    _initialDelayTimer = Timer(const Duration(milliseconds: 280), () {
      _repeatTimer = Timer.periodic(const Duration(milliseconds: 70), (_) {
        if (!mounted || !widget.enabled || !_isPressed) {
          _stopTimers();
          return;
        }
        _didRepeat = true;
        _ticks++;
        final delta = _ticks > 20 ? 5 : (_ticks > 10 ? 2 : 1);
        widget.onStep(delta);
      });
    });
  }

  void _onPointerUpOrCancel() {
    final shouldTap = _isPressed && !_didRepeat && widget.enabled;
    _isPressed = false;
    _stopTimers();
    if (shouldTap) {
      widget.onStep(1);
    }
  }

  @override
  void didUpdateWidget(covariant _HoldRepeatStepperButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && oldWidget.enabled) {
      _isPressed = false;
      _stopTimers();
    }
  }

  @override
  void dispose() {
    _stopTimers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.enabled
        ? Theme.of(context).colorScheme.onSurface
        : Theme.of(context).colorScheme.outline.withValues(alpha: 0.45);
    return Tooltip(
      message: widget.tooltip ?? '',
      child: Listener(
        onPointerDown: widget.enabled ? _onPointerDown : null,
        onPointerUp: (_) => _onPointerUpOrCancel(),
        onPointerCancel: (_) {
          _isPressed = false;
          _stopTimers();
        },
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(widget.icon, color: color, size: 28),
        ),
      ),
    );
  }
}

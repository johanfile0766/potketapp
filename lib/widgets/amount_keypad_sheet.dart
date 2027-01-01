import 'package:flutter/material.dart';

import '../models/money_utils.dart';

/// Fast calculator-style numeric keypad bottom sheet for entering baht with up to 2 decimals.
class AmountKeypadSheet extends StatefulWidget {
  const AmountKeypadSheet({
    super.key,
    required this.initialSatang,
    required this.currencySymbol,
    this.title = 'ระบุจำนวนเงิน',
  });

  final int initialSatang;
  final String currencySymbol;
  final String title;

  static Future<int?> show(
    BuildContext context, {
    required int initialSatang,
    required String currencySymbol,
    String title = 'ระบุจำนวนเงิน',
  }) {
    return showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AmountKeypadSheet(
        initialSatang: initialSatang,
        currencySymbol: currencySymbol,
        title: title,
      ),
    );
  }

  @override
  State<AmountKeypadSheet> createState() => _AmountKeypadSheetState();
}

class _AmountKeypadSheetState extends State<AmountKeypadSheet> {
  late String _input;

  @override
  void initState() {
    super.initState();
    _input = widget.initialSatang > 0
        ? MoneyUtils.toPlainDecimal(widget.initialSatang)
        : '';
  }

  void _append(String char) {
    setState(() {
      if (char == '.') {
        if (_input.contains('.')) return;
        _input = _input.isEmpty ? '0.' : '$_input.';
        return;
      }
      if (char == '00') {
        if (_input.isEmpty) return;
        if (_input.contains('.')) {
          final dec = _input.split('.')[1];
          if (dec.length >= 2) return;
          _input = dec.length == 1 ? '${_input}0' : '${_input}00';
          return;
        }
        _input = '${_input}00';
        return;
      }
      if (_input.contains('.')) {
        final dec = _input.split('.')[1];
        if (dec.length >= 2) return;
      }
      if (_input == '0' && char != '.') {
        _input = char;
      } else if (_input.length < 13) {
        _input = '$_input$char';
      }
    });
  }

  void _backspace() {
    if (_input.isEmpty) return;
    setState(() => _input = _input.substring(0, _input.length - 1));
  }

  void _clear() => setState(() => _input = '');

  void _confirm() {
    final satang = MoneyUtils.parseToSatang(_input.isEmpty ? '0' : _input);
    if (satang == null || satang < 0) return;
    Navigator.of(context).pop(satang);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final parsed = MoneyUtils.parseToSatang(_input.isEmpty ? '0' : _input) ?? 0;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                _input.isEmpty
                    ? '${widget.currencySymbol}0.00'
                    : '${widget.currencySymbol}$_input',
                textAlign: TextAlign.right,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                'ยอดสุทธิ: ${MoneyUtils.formatSatang(parsed, symbol: widget.currencySymbol)}',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.0,
              children: [
                for (final k in ['7', '8', '9', '4', '5', '6', '1', '2', '3', '.', '0', '00'])
                  FilledButton.tonal(
                    onPressed: () => _append(k),
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      k,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _clear,
                    child: const Text('ล้าง'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _backspace,
                    icon: const Icon(Icons.backspace_outlined, size: 18),
                    label: const Text('ลบ'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: _confirm,
                    icon: const Icon(Icons.check),
                    label: const Text('ตกลง'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

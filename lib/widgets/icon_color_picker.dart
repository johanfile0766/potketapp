import 'package:flutter/material.dart';

import '../models/app_icons.dart';

class ColorPalettePicker extends StatelessWidget {
  const ColorPalettePicker({
    super.key,
    required this.selectedColor,
    required this.onSelected,
  });

  final int selectedColor;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: AppIcons.palette.map((colorValue) {
        final isSelected = colorValue == selectedColor;
        return InkWell(
          onTap: () => onSelected(colorValue),
          borderRadius: BorderRadius.circular(999),
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: Color(colorValue),
              shape: BoxShape.circle,
              border: isSelected
                  ? Border.all(
                      color: Theme.of(context).colorScheme.onSurface,
                      width: 2.5,
                    )
                  : null,
            ),
            child: isSelected
                ? const Icon(Icons.check, color: Colors.white, size: 15)
                : null,
          ),
        );
      }).toList(),
    );
  }
}

/// Picker supporting BOTH curated/custom Emojis (`emoji:🍜`) and Material Icons.
class IconKeyPicker extends StatefulWidget {
  const IconKeyPicker({
    super.key,
    required this.selectedIcon,
    required this.accentColor,
    required this.onSelected,
  });

  final String selectedIcon;
  final int accentColor;
  final ValueChanged<String> onSelected;

  @override
  State<IconKeyPicker> createState() => _IconKeyPickerState();
}

class _IconKeyPickerState extends State<IconKeyPicker> {
  late bool _showEmojiTab;
  late final TextEditingController _customEmojiCtrl;

  @override
  void initState() {
    super.initState();
    _showEmojiTab = AppIcons.isEmoji(widget.selectedIcon);
    _customEmojiCtrl = TextEditingController(
      text: _showEmojiTab ? AppIcons.extractEmoji(widget.selectedIcon) : '',
    );
  }

  @override
  void dispose() {
    _customEmojiCtrl.dispose();
    super.dispose();
  }

  void _applyCustomEmoji(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    // Keep only the first grapheme cluster so icon badge stays crisp and centered.
    final first = trimmed.characters.first;
    widget.onSelected(AppIcons.toEmojiKey(first));
  }

  @override
  Widget build(BuildContext context) {
    final color = Color(widget.accentColor);
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Live preview + mode toggle
        Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: color.withValues(alpha: 0.18),
              child: AppIcons.buildGlyph(
                widget.selectedIcon,
                color: color,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.emoji_emotions_outlined, size: 16),
                    label: Text('อิโมจิ'),
                  ),
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.category_outlined, size: 16),
                    label: Text('ไอคอน'),
                  ),
                ],
                selected: {_showEmojiTab},
                onSelectionChanged: (s) =>
                    setState(() => _showEmojiTab = s.first),
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_showEmojiTab) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _customEmojiCtrl,
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'พิมพ์หรือวางอิโมจิเองได้',
                    hintText: 'เช่น 🍜 หรือ 🐶',
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                  ),
                  onChanged: _applyCustomEmoji,
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: () => _applyCustomEmoji(_customEmojiCtrl.text),
                child: const Text('ใช้'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            constraints: const BoxConstraints(maxHeight: 260),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
            ),
            child: GridView.builder(
              shrinkWrap: true,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 5,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: AppIcons.emojis.length,
              itemBuilder: (_, i) {
                final emoji = AppIcons.emojis[i];
                final key = AppIcons.toEmojiKey(emoji);
                final selected = widget.selectedIcon == key;
                return InkWell(
                  onTap: () {
                    _customEmojiCtrl.text = emoji;
                    widget.onSelected(key);
                  },
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected
                          ? color.withValues(alpha: 0.28)
                          : cs.surface,
                      shape: BoxShape.circle,
                      border: selected
                          ? Border.all(color: color, width: 2.2)
                          : null,
                    ),
                    child: Text(emoji, style: const TextStyle(fontSize: 22)),
                  ),
                );
              },
            ),
          ),
        ] else ...[
          Container(
            constraints: const BoxConstraints(maxHeight: 260),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
            ),
            child: GridView.builder(
              shrinkWrap: true,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 5,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: AppIcons.map.length,
              itemBuilder: (_, i) {
                final entry = AppIcons.map.entries.elementAt(i);
                final selected = entry.key == widget.selectedIcon;
                return InkWell(
                  onTap: () => widget.onSelected(entry.key),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected
                          ? color.withValues(alpha: 0.28)
                          : cs.surface,
                      shape: BoxShape.circle,
                      border: selected
                          ? Border.all(color: color, width: 2.2)
                          : null,
                    ),
                    child: Icon(
                      entry.value,
                      size: 22,
                      color: selected ? color : cs.onSurfaceVariant,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

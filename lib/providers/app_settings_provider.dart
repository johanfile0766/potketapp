import 'package:flutter/material.dart';

import '../database/db_helper.dart';

class AppSettingsProvider extends ChangeNotifier {
  AppSettingsProvider(this._dbHelper);

  final DbHelper _dbHelper;

  String _currencySymbol = '฿';
  ThemeMode _themeMode = ThemeMode.dark;
  int _weekStartDay = DateTime.monday; // 1 = Mon, 7 = Sun
  int _monthStartDay = 1; // 1..28
  TimeOfDay _defaultReminderTime = const TimeOfDay(hour: 9, minute: 0);
  bool _loaded = false;

  String get currencySymbol => _currencySymbol;
  ThemeMode get themeMode => _themeMode;
  int get weekStartDay => _weekStartDay;
  int get monthStartDay => _monthStartDay;
  TimeOfDay get defaultReminderTime => _defaultReminderTime;
  bool get loaded => _loaded;

  Future<void> load() async {
    final map = await _dbHelper.getAllSettings();
    _currencySymbol = map['currency_symbol'] ?? '฿';
    _themeMode = _parseThemeMode(map['theme_mode'] ?? 'system');
    _weekStartDay = int.tryParse(map['week_start_day'] ?? '1') ?? DateTime.monday;
    _monthStartDay = (int.tryParse(map['month_start_day'] ?? '1') ?? 1).clamp(1, 28);
    _defaultReminderTime = _parseTimeOfDay(map['default_reminder_time'] ?? '09:00');
    _loaded = true;
    notifyListeners();
  }

  Future<void> setCurrencySymbol(String symbol) async {
    final trimmed = symbol.trim();
    if (trimmed.isEmpty) return;
    _currencySymbol = trimmed;
    await _dbHelper.setSetting('currency_symbol', trimmed);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    await _dbHelper.setSetting('theme_mode', mode.name);
    notifyListeners();
  }

  Future<void> setWeekStartDay(int day) async {
    final normalized = day == DateTime.sunday ? DateTime.sunday : DateTime.monday;
    _weekStartDay = normalized;
    await _dbHelper.setSetting('week_start_day', normalized.toString());
    notifyListeners();
  }

  Future<void> setMonthStartDay(int day) async {
    final clamped = day.clamp(1, 28);
    _monthStartDay = clamped;
    await _dbHelper.setSetting('month_start_day', clamped.toString());
    notifyListeners();
  }

  Future<void> setDefaultReminderTime(TimeOfDay time) async {
    _defaultReminderTime = time;
    final formatted =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    await _dbHelper.setSetting('default_reminder_time', formatted);
    notifyListeners();
  }

  static ThemeMode _parseThemeMode(String raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  static TimeOfDay _parseTimeOfDay(String raw) {
    final parts = raw.split(':');
    if (parts.length != 2) return const TimeOfDay(hour: 9, minute: 0);
    final h = (int.tryParse(parts[0]) ?? 9).clamp(0, 23);
    final m = (int.tryParse(parts[1]) ?? 0).clamp(0, 59);
    return TimeOfDay(hour: h, minute: m);
  }
}

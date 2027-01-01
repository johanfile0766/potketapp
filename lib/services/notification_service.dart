import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/money_utils.dart';
import '../models/transaction_record.dart';

class NotificationPermissionStatus {
  const NotificationPermissionStatus({
    required this.notificationsEnabled,
    required this.exactAlarmsAllowed,
  });

  final bool notificationsEnabled;
  final bool exactAlarmsAllowed;
}

class NotificationService {
  NotificationService();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  static const String _channelId = 'satang_ledger_reminders';
  static const String _channelName = 'การแจ้งเตือนรายรับ-รายจ่าย';
  static const String _channelDescription =
      'แจ้งเตือนกำหนดชำระบิล งวดผ่อน และรายการทำซ้ำ';

  Future<void> initialize() async {
    if (_initialized) return;
    tz_data.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Asia/Bangkok'));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);
    await _plugin.initialize(initSettings);
    _initialized = true;
  }

  Future<NotificationPermissionStatus> checkPermissions() async {
    await initialize();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) {
      return const NotificationPermissionStatus(
        notificationsEnabled: false,
        exactAlarmsAllowed: false,
      );
    }
    final enabled = await android.areNotificationsEnabled() ?? false;
    final exact = await android.canScheduleExactNotifications() ?? false;
    return NotificationPermissionStatus(
      notificationsEnabled: enabled,
      exactAlarmsAllowed: exact,
    );
  }

  Future<NotificationPermissionStatus> requestPermissions() async {
    await initialize();
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      await android.requestNotificationsPermission();
      try {
        await android.requestExactAlarmsPermission();
      } catch (_) {
        // Some Android versions disallow direct exact-alarm prompt; fallback handles it.
      }
    }
    return checkPermissions();
  }

  Future<void> scheduleForTransaction(
    TransactionRecord tx, {
    String currencySymbol = '฿',
  }) async {
    if (tx.id == null || tx.reminderAt == null) return;
    await initialize();

    final scheduledTime = tz.TZDateTime.fromMillisecondsSinceEpoch(
      tz.local,
      tx.reminderAt!,
    );
    if (!scheduledTime.isAfter(tz.TZDateTime.now(tz.local))) return;

    final amountStr = MoneyUtils.formatSatang(
      tx.amountSatang,
      symbol: currencySymbol,
    );
    final label = tx.note.trim().isNotEmpty
        ? tx.note.trim()
        : (tx.category?.name ?? 'รายการที่ตั้งเวลา');
    final badge = tx.installmentBadge.isNotEmpty ? ' (งวด ${tx.installmentBadge})' : '';
    final title = '${tx.type.labelTh}: $amountStr';
    final body = '$label$badge';

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    // Exact alarm when allowed; gracefully falls back to inexact alarm on Android 12+.
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final canExact = await android?.canScheduleExactNotifications() ?? false;
    final mode = canExact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;

    try {
      await _plugin.zonedSchedule(
        tx.id!,
        title,
        body,
        scheduledTime,
        details,
        androidScheduleMode: mode,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    } catch (e) {
      debugPrint('Exact schedule failed, falling back to inexact: $e');
      await _plugin.zonedSchedule(
        tx.id!,
        title,
        body,
        scheduledTime,
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    }
  }

  Future<void> cancelTransactionNotification(int transactionId) async {
    await initialize();
    await _plugin.cancel(transactionId);
  }

  Future<void> cancelMany(Iterable<int> transactionIds) async {
    await initialize();
    for (final id in transactionIds) {
      await _plugin.cancel(id);
    }
  }

  Future<void> showTestNotification() async {
    await initialize();
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.high,
        priority: Priority.high,
      ),
    );
    await _plugin.show(
      999999,
      'ทดสอบการแจ้งเตือน Satang Ledger',
      'ระบบแจ้งเตือนพร้อมใช้งานแล้วสำหรับการเตือนบิลและงวดผ่อน',
      details,
    );
  }
}

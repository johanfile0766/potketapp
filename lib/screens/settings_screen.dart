import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../providers/analytics_provider.dart';
import '../providers/app_settings_provider.dart';
import '../providers/budget_provider.dart';
import '../providers/finance_provider.dart';
import '../services/backup_service.dart';
import '../services/notification_service.dart';
import 'ai_export_screen.dart';
import 'auto_rules_screen.dart';
import 'bulk_import_screen.dart';
import 'installment_plans_screen.dart';
import 'management_screens.dart';
import 'recurring_rules_screen.dart';
import 'trash_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  NotificationPermissionStatus? _permStatus;

  @override
  void initState() {
    super.initState();
    _checkNotificationPermission();
  }

  Future<void> _checkNotificationPermission() async {
    final service = context.read<NotificationService>();
    final status = await service.checkPermissions();
    if (mounted) setState(() => _permStatus = status);
  }

  Future<void> _refreshAllProviders() async {
    final finance = context.read<FinanceProvider>();
    final analytics = context.read<AnalyticsProvider>();
    final budgets = context.read<BudgetProvider>();
    final settings = context.read<AppSettingsProvider>();
    await settings.load();
    await finance.loadAll();
    await analytics.refresh();
    await budgets.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettingsProvider>();
    final backupService = context.read<BackupService>();
    final notifService = context.read<NotificationService>();

    return Scaffold(
      appBar: AppBar(title: const Text('ตั้งค่า')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const _SectionHeader('จัดการข้อมูลหลัก'),
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: const Text('กระเป๋าเงิน / บัญชี'),
            subtitle: const Text('เพิ่ม แก้ไข ยอดยกมา ซ่อนกระเป๋าเก่า'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ManageWalletsScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('หมวดหมู่'),
            subtitle: const Text('เพิ่ม แก้ไข สี ไอคอน และเรียงลำดับ'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ManageCategoriesScreen(),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.tag_outlined),
            title: const Text('แท็ก (Tags)'),
            subtitle: const Text('เปลี่ยนชื่อ ตั้งสี ลบ และรวมแท็กซ้ำ'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ManageTagsScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.bookmarks_outlined),
            title: const Text('Filter Presets'),
            subtitle: const Text('จัดการเปลี่ยนชื่อ ลบ และจัดลำดับตัวกรองที่บันทึกไว้'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ManageFilterPresetsScreen(),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.repeat_outlined),
            title: const Text('จัดการรายการทำซ้ำ (Recurring)'),
            subtitle: const Text('แก้ไขทั้งชุด หยุดชั่วคราว ลบอนาคตทั้งหมด'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const RecurringRulesScreen(),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.auto_fix_high_outlined),
            title: const Text('กฎจัดหมวด/ติดแท็กอัตโนมัติ (Auto-Rules)'),
            subtitle: const Text('เช่น PTT → รถ/น้ำมัน + #รถ ใช้กับ Bulk Import & Smart-Bar'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AutoRulesScreen(),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('ถังขยะ (กู้คืนได้ 10 วัน)'),
            subtitle: Text(
              context.watch<FinanceProvider>().trashTotalCount > 0
                  ? 'มี ${context.watch<FinanceProvider>().trashTotalCount} รายการที่กู้คืนได้'
                  : 'รายการและงบประมาณที่ลบจะเก็บไว้ 10 วันก่อนลบถาวร',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const TrashScreen(),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.credit_score_outlined),
            title: const Text('แผนผ่อนชำระทั้งหมด'),
            subtitle: const Text('ดูยอดคงเหลือและปิดยอดผ่อนก่อนกำหนด'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const InstallmentPlansScreen(),
              ),
            ),
          ),

          const Divider(),
          const _SectionHeader('นำเข้า & ส่งออกอัจฉริยะ'),
          ListTile(
            leading: const Icon(Icons.playlist_add_outlined),
            title: const Text('นำเข้าหลายรายการด้วยข้อความยาว (Bulk Import)'),
            subtitle: const Text('รองรับวางข้อความ |, CSV, TSV พร้อมตรวจสอบก่อนบันทึก'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const BulkImportScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: const Text('ส่งออกข้อมูลให้ AI วิเคราะห์ (AI-Ready Export)'),
            subtitle: const Text('Markdown Bundle, JSON, CSV พร้อม Privacy Masking'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AiExportScreen()),
            ),
          ),

          const Divider(),
          const _SectionHeader('รอบเวลาและการแสดงผล'),
          ListTile(
            leading: const Icon(Icons.calendar_view_week_outlined),
            title: const Text('วันเริ่มต้นสัปดาห์'),
            trailing: DropdownButton<int>(
              value: settings.weekStartDay,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: DateTime.monday, child: Text('จันทร์')),
                DropdownMenuItem(value: DateTime.sunday, child: Text('อาทิตย์')),
              ],
              onChanged: (v) {
                if (v != null) settings.setWeekStartDay(v);
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.event_repeat_outlined),
            title: const Text('วันเริ่มต้นรอบเดือน'),
            subtitle: const Text('เช่น วันที่ 1 หรือวันเงินเดือนออก'),
            trailing: DropdownButton<int>(
              value: settings.monthStartDay,
              underline: const SizedBox.shrink(),
              items: List.generate(
                28,
                (i) => DropdownMenuItem(
                  value: i + 1,
                  child: Text('วันที่ ${i + 1}'),
                ),
              ),
              onChanged: (v) {
                if (v != null) settings.setMonthStartDay(v);
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.currency_exchange_outlined),
            title: const Text('สัญลักษณ์สกุลเงิน'),
            trailing: DropdownButton<String>(
              value: const ['฿', r'$', '€', '¥', '£'].contains(settings.currencySymbol)
                  ? settings.currencySymbol
                  : '฿',
              underline: const SizedBox.shrink(),
              items: const ['฿', r'$', '€', '¥', '£']
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: (v) {
                if (v != null) settings.setCurrencySymbol(v);
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('ธีมแอป'),
            trailing: DropdownButton<ThemeMode>(
              value: settings.themeMode,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: ThemeMode.system, child: Text('ตามระบบ')),
                DropdownMenuItem(value: ThemeMode.light, child: Text('สว่าง')),
                DropdownMenuItem(value: ThemeMode.dark, child: Text('มืด')),
              ],
              onChanged: (v) {
                if (v != null) settings.setThemeMode(v);
              },
            ),
          ),

          const Divider(),
          const _SectionHeader('การแจ้งเตือน (Android)'),
          ListTile(
            leading: const Icon(Icons.schedule_outlined),
            title: const Text('เวลาแจ้งเตือนเริ่มต้น'),
            trailing: Text(settings.defaultReminderTime.format(context)),
            onTap: () async {
              final picked = await showTimePicker(
                context: context,
                initialTime: settings.defaultReminderTime,
              );
              if (picked != null) {
                await settings.setDefaultReminderTime(picked);
              }
            },
          ),
          ListTile(
            leading: Icon(
              _permStatus?.notificationsEnabled == true
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_off_outlined,
              color: _permStatus?.notificationsEnabled == true
                  ? const Color(0xFF16A34A)
                  : const Color(0xFFD97706),
            ),
            title: const Text('สถานะสิทธิ์การแจ้งเตือน'),
            subtitle: Text(
              _permStatus == null
                  ? 'กำลังตรวจสอบ...'
                  : 'Notification: ${_permStatus!.notificationsEnabled ? 'เปิด' : 'ปิด'} • Exact Alarm: ${_permStatus!.exactAlarmsAllowed ? 'อนุญาต' : 'ใช้ Inexact Fallback'}',
            ),
            trailing: TextButton(
              onPressed: () async {
                final updated = await notifService.requestPermissions();
                if (mounted) setState(() => _permStatus = updated);
              },
              child: const Text('ขอสิทธิ์'),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.send_outlined),
            title: const Text('ทดสอบส่งการแจ้งเตือน'),
            onTap: () async {
              await notifService.showTestNotification();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('ส่งการแจ้งเตือนทดสอบแล้ว')),
                );
              }
            },
          ),

          const Divider(),
          const _SectionHeader('สำรองและกู้คืนข้อมูล'),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('ส่งออกไฟล์สำรอง JSON'),
            onTap: () async {
              try {
                final file = await backupService.exportJsonBackup();
                await Share.shareXFiles(
                  [XFile(file.path)],
                  subject: 'Satang Ledger JSON Backup',
                );
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('ส่งออกไม่สำเร็จ: $e')),
                  );
                }
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.upload_file_outlined),
            title: const Text('กู้คืนข้อมูลจาก JSON'),
            onTap: () async {
              try {
                final picked = await FilePicker.platform.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: ['json'],
                );
                if (picked == null || picked.files.single.path == null) return;
                final count = await backupService.importJsonBackup(
                  File(picked.files.single.path!),
                );
                await _refreshAllProviders();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('กู้คืนสำเร็จ ($count แถว)')),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('กู้คืนไม่สำเร็จ: $e')),
                  );
                }
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.storage_outlined),
            title: const Text('ส่งออกฐานข้อมูล SQLite (.db)'),
            onTap: () async {
              try {
                final file = await backupService.exportSqliteFile();
                await Share.shareXFiles(
                  [XFile(file.path)],
                  subject: 'Satang Ledger SQLite Database',
                );
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('ส่งออกไม่สำเร็จ: $e')),
                  );
                }
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.restore_outlined),
            title: const Text('กู้คืนฐานข้อมูล SQLite (.db)'),
            onTap: () async {
              try {
                final picked = await FilePicker.platform.pickFiles(
                  type: FileType.any,
                );
                if (picked == null || picked.files.single.path == null) return;
                await backupService.importSqliteFile(
                  File(picked.files.single.path!),
                );
                await _refreshAllProviders();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('กู้คืนฐานข้อมูล SQLite แล้ว')),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('กู้คืนไม่สำเร็จ: $e')),
                  );
                }
              }
            },
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

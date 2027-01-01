# Satang Ledger — แอปบันทึกรายรับ-รายจ่าย Offline-First (Flutter + SQLite)

แอปการเงินส่วนบุคคลแบบ Offline-First บน Android พัฒนาด้วย Flutter/Dart, `provider`, `sqflite`, `fl_chart`, `flutter_local_notifications`, `timezone`, `file_picker`, `share_plus` โดยเก็บยอดเงินเป็นจำนวนเต็มหน่วย **สตางค์ (`INTEGER amount_satang`)** ทั้งระบบเพื่อความแม่นยำ 100%

## โครงสร้างโปรเจกต์
- `lib/models/` — Enums, `MoneyUtils`, Wallet, Category, Tag, RecurringRule, TransactionRecord, FilterPreset, Budget, Analytics & Bulk Import models
- `lib/database/db_helper.dart` — SQLite schema 9 ตาราง, Foreign Keys, Indexes, `UNIQUE(recurring_rule_id, scheduled_date)`, seed defaults, AND/OR tag SQL
- `lib/services/` — `recurrence_service.dart`, `installment_payoff_service.dart`, `analytics_service.dart`, `bulk_import_service.dart`, `ai_export_service.dart`, `notification_service.dart`, `backup_service.dart`
- `lib/providers/` — `AppSettingsProvider`, `FinanceProvider`, `AnalyticsProvider`, `BudgetProvider`
- `lib/screens/` — 4 หน้าหลัก (รายการ/กระแสเงินสด, วิเคราะห์, งบประมาณ, ตั้งค่า) + ฟอร์มบันทึก, รายละเอียด, ปิดยอดก่อนกำหนด, แผนผ่อน, Bulk Import, AI Export, Drill-down และจัดการข้อมูลหลัก
- `lib/widgets/` — Numeric keypad, summary card, period selector, delta badge, filter sheet, `fl_chart` charts, budget card, icon/color picker
- `test/` — Unit tests ครบทั้ง Recurrence, Installment, Early Payoff, Filter AND/OR + Presets, MoM/YoY Delta, Distinct Tag Grand Total, Bulk Import และ AI Export

## คำสั่งติดตั้ง รัน และทดสอบ
หากโปรเจกต์ยังไม่มีโฟลเดอร์แพลตฟอร์ม Android/Gradle ให้รัน `flutter create --platforms=android .` ก่อนหนึ่งครั้ง (ไม่ทับไฟล์ใน `lib/` และ `test/`):

```bash
cd e:\work\satang_ledger
flutter create --platforms=android .
flutter pub get
flutter test
flutter run
flutter build apk --release
```

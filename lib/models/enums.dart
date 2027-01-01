import 'package:flutter/material.dart';

enum WalletType {
  cash('cash', 'เงินสด', Icons.payments_outlined),
  bank('bank', 'ธนาคาร', Icons.account_balance_outlined),
  ewallet('ewallet', 'อีวอลเล็ต', Icons.account_balance_wallet_outlined),
  credit('credit', 'บัตรเครดิต', Icons.credit_card_outlined);

  const WalletType(this.dbValue, this.labelTh, this.defaultIcon);
  final String dbValue;
  final String labelTh;
  final IconData defaultIcon;

  static WalletType fromDb(String value) {
    return WalletType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => WalletType.cash,
    );
  }
}

enum TransactionType {
  income('income', 'รายรับ'),
  expense('expense', 'รายจ่าย');

  const TransactionType(this.dbValue, this.labelTh);
  final String dbValue;
  final String labelTh;

  static TransactionType fromDb(String value) {
    return TransactionType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => TransactionType.expense,
    );
  }
}

enum TransactionStatus {
  posted('posted', 'บันทึกแล้ว'),
  scheduled('scheduled', 'รอจ่าย'),
  cancelled('cancelled', 'ยกเลิก');

  const TransactionStatus(this.dbValue, this.labelTh);
  final String dbValue;
  final String labelTh;

  static TransactionStatus fromDb(String value) {
    return TransactionStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => TransactionStatus.posted,
    );
  }
}

enum RecurrenceIntervalType {
  daily('daily', 'ทุกวัน', 1, 1),
  workday('workday', 'ทุกวันทำงาน (จ.–ศ.)', 1, 1),
  customDays('custom_days', 'ทุก 2–6 วัน', 2, 6),
  weekly('weekly', 'ทุกสัปดาห์', 1, 1),
  customWeeks('custom_weeks', 'ทุก 2–4 สัปดาห์', 2, 4),
  monthly('monthly', 'ทุกเดือน', 1, 1),
  customMonths('custom_months', 'ทุก 2–12 เดือน', 2, 12),
  yearly('yearly', 'ทุกปี', 1, 1);

  const RecurrenceIntervalType(
    this.dbValue,
    this.labelTh,
    this.minValue,
    this.maxValue,
  );

  final String dbValue;
  final String labelTh;
  final int minValue;
  final int maxValue;

  bool get hasCustomValue => minValue != maxValue;

  String describe(int value) {
    switch (this) {
      case RecurrenceIntervalType.daily:
        return 'ทุกวัน';
      case RecurrenceIntervalType.workday:
        return 'ทุกวันทำงาน (จ.–ศ.)';
      case RecurrenceIntervalType.customDays:
        return 'ทุก $value วัน';
      case RecurrenceIntervalType.weekly:
        return 'ทุกสัปดาห์';
      case RecurrenceIntervalType.customWeeks:
        return 'ทุก $value สัปดาห์';
      case RecurrenceIntervalType.monthly:
        return 'ทุกเดือน';
      case RecurrenceIntervalType.customMonths:
        return 'ทุก $value เดือน';
      case RecurrenceIntervalType.yearly:
        return 'ทุกปี';
    }
  }

  static RecurrenceIntervalType fromDb(String value) {
    return RecurrenceIntervalType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => RecurrenceIntervalType.monthly,
    );
  }
}

enum TagFilterLogic {
  and('AND', 'AND (ครบทุกแท็ก)'),
  or('OR', 'OR (อย่างใดอย่างหนึ่ง)');

  const TagFilterLogic(this.dbValue, this.labelTh);
  final String dbValue;
  final String labelTh;

  static TagFilterLogic fromDb(String value) {
    return value.toUpperCase() == 'AND' ? TagFilterLogic.and : TagFilterLogic.or;
  }
}

enum RecurrenceFilter {
  all('all', 'ทั้งหมด'),
  recurring('recurring', 'รายการซ้ำ'),
  installment('installment', 'แบ่งจ่าย'),
  single('single', 'รายการเดี่ยว');

  const RecurrenceFilter(this.dbValue, this.labelTh);
  final String dbValue;
  final String labelTh;

  static RecurrenceFilter fromDb(String value) {
    return RecurrenceFilter.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => RecurrenceFilter.all,
    );
  }
}

enum DateScope {
  all('all', 'ทั้งหมด'),
  week('week', 'สัปดาห์'),
  month('month', 'เดือน'),
  year('year', 'ปี'),
  custom('custom', 'กำหนดเอง');

  const DateScope(this.dbValue, this.labelTh);
  final String dbValue;
  final String labelTh;

  static DateScope fromDb(String value) {
    return DateScope.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => DateScope.month,
    );
  }
}

enum FeedTabMode {
  upToToday('ถึงวันนี้'),
  future('อนาคต / รอจ่าย');

  const FeedTabMode(this.labelTh);
  final String labelTh;
}

enum BudgetScopeType {
  overall('overall', 'งบรวมทั้งหมด'),
  category('category', 'รายหมวดหมู่'),
  tag('tag', 'รายแท็ก');

  const BudgetScopeType(this.dbValue, this.labelTh);
  final String dbValue;
  final String labelTh;

  static BudgetScopeType fromDb(String value) {
    return BudgetScopeType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => BudgetScopeType.overall,
    );
  }
}

enum BudgetCycleType {
  monthly('monthly', 'รายเดือน'),
  custom('custom', 'กำหนดวันเอง');

  const BudgetCycleType(this.dbValue, this.labelTh);
  final String dbValue;
  final String labelTh;

  static BudgetCycleType fromDb(String value) {
    return BudgetCycleType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => BudgetCycleType.monthly,
    );
  }
}

enum ComparisonMode {
  previousPeriod('ช่วงก่อน'),
  yearOverYear('ปีที่แล้ว (YoY)'),
  none('ปิดเทียบ');

  const ComparisonMode(this.labelTh);
  final String labelTh;
}

enum FairComparisonMode {
  fullPeriod('เต็มช่วง'),
  mtd('MTD / วันเดียวกัน');

  const FairComparisonMode(this.labelTh);
  final String labelTh;
}

enum AnalyticsChartMode {
  donut('วงกลม'),
  bar('แท่ง'),
  groupedBar('แท่งคู่เทียบ');

  const AnalyticsChartMode(this.labelTh);
  final String labelTh;
}

enum AiExportFormat {
  markdown('AI Prompt Bundle (Markdown)', 'md'),
  json('Compact JSON', 'json'),
  csv('CSV', 'csv');

  const AiExportFormat(this.labelTh, this.extension);
  final String labelTh;
  final String extension;
}

enum BulkImportMode {
  transactions('รายการบัญชี/ธุรกรรม'),
  wallets('กระเป๋าเงิน/บัญชี');

  const BulkImportMode(this.labelTh);
  final String labelTh;
}

enum ReminderOffsetOption {
  none(null, 'ไม่แจ้งเตือน'),
  atTime(0, 'ตรงเวลา'),
  min15(15, 'ก่อน 15 นาที'),
  hour1(60, 'ก่อน 1 ชั่วโมง'),
  day1(1440, 'ก่อน 1 วัน'),
  day3(4320, 'ก่อน 3 วัน');

  const ReminderOffsetOption(this.minutes, this.labelTh);
  final int? minutes;
  final String labelTh;

  static ReminderOffsetOption fromMinutes(int? minutes) {
    return ReminderOffsetOption.values.firstWhere(
      (e) => e.minutes == minutes,
      orElse: () => ReminderOffsetOption.none,
    );
  }
}

import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'database/db_helper.dart';
import 'providers/analytics_provider.dart';
import 'providers/app_settings_provider.dart';
import 'providers/budget_provider.dart';
import 'providers/finance_provider.dart';
import 'services/ai_export_service.dart';
import 'services/analytics_service.dart';
import 'services/backup_service.dart';
import 'services/bulk_import_service.dart';
import 'services/installment_payoff_service.dart';
import 'services/notification_service.dart';
import 'services/recurrence_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('th', null);

  final dbHelper = DbHelper();
  final notificationService = NotificationService();
  await notificationService.initialize();

  final recurrenceService = RecurrenceService(dbHelper);
  final installmentService = InstallmentPayoffService(dbHelper);
  final analyticsService = AnalyticsService(dbHelper);
  final bulkImportService = BulkImportService(dbHelper);
  final backupService = BackupService(dbHelper);
  final aiExportService = AiExportService(
    dbHelper,
    analyticsService,
    installmentService,
  );

  runApp(
    MultiProvider(
      providers: [
        Provider<DbHelper>.value(value: dbHelper),
        Provider<NotificationService>.value(value: notificationService),
        Provider<RecurrenceService>.value(value: recurrenceService),
        Provider<InstallmentPayoffService>.value(value: installmentService),
        Provider<AnalyticsService>.value(value: analyticsService),
        Provider<BulkImportService>.value(value: bulkImportService),
        Provider<BackupService>.value(value: backupService),
        Provider<AiExportService>.value(value: aiExportService),
        ChangeNotifierProvider(
          create: (_) => AppSettingsProvider(dbHelper),
        ),
        ChangeNotifierProvider(
          create: (_) => FinanceProvider(
            dbHelper: dbHelper,
            recurrenceService: recurrenceService,
            installmentService: installmentService,
            notificationService: notificationService,
          ),
        ),
        ChangeNotifierProvider(
          create: (_) => AnalyticsProvider(analyticsService),
        ),
        ChangeNotifierProvider(
          create: (_) => BudgetProvider(dbHelper),
        ),
      ],
      child: const SatangLedgerApp(),
    ),
  );
}

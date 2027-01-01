import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'providers/analytics_provider.dart';
import 'providers/app_settings_provider.dart';
import 'providers/budget_provider.dart';
import 'providers/finance_provider.dart';
import 'screens/budgets_screen.dart';
import 'screens/cashflow_screen.dart';
import 'screens/overview_screen.dart';
import 'screens/settings_screen.dart';

/// Shared dark-mode visual tokens matching the user's reference screenshots.
class AppPalette {
  AppPalette._();

  static const Color bgDark = Color(0xFF0A0A0A);
  static const Color cardDark = Color(0xFF141414);
  static const Color surfaceHighDark = Color(0xFF1D2221);
  static const Color mint = Color(0xFF2DD4BF);
  static const Color emerald = Color(0xFF10B981);
  static const Color incomeGreen = Color(0xFF2ED573);
  static const Color expenseCoral = Color(0xFFFF6B6B);
  static const Color warningAmber = Color(0xFFFF9F43);
}

class SatangLedgerApp extends StatelessWidget {
  const SatangLedgerApp({super.key});

  ThemeData _buildDarkTheme() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: AppPalette.mint,
      brightness: Brightness.dark,
    );
    final scheme = baseScheme.copyWith(
      primary: AppPalette.mint,
      onPrimary: Colors.black,
      primaryContainer: const Color(0xFF12322E),
      onPrimaryContainer: const Color(0xFF99F6E4),
      secondary: AppPalette.emerald,
      onSecondary: Colors.black,
      secondaryContainer: const Color(0xFF162A27),
      onSecondaryContainer: const Color(0xFFA7F3D0),
      surface: AppPalette.bgDark,
      surfaceContainerLowest: const Color(0xFF060606),
      surfaceContainerLow: AppPalette.cardDark,
      surfaceContainer: const Color(0xFF181B1B),
      surfaceContainerHigh: AppPalette.surfaceHighDark,
      surfaceContainerHighest: const Color(0xFF232828),
      outlineVariant: const Color(0xFF2A3030),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppPalette.bgDark,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppPalette.bgDark,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
      ),
      cardTheme: CardThemeData(
        color: AppPalette.cardDark,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF0F1111),
        indicatorColor: AppPalette.mint.withValues(alpha: 0.18),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: AppPalette.mint);
          }
          return IconThemeData(color: Colors.white.withValues(alpha: 0.55));
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppPalette.mint,
            );
          }
          return TextStyle(
            fontSize: 11,
            color: Colors.white.withValues(alpha: 0.55),
          );
        }),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppPalette.mint,
        foregroundColor: Colors.black,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppPalette.surfaceHighDark,
        selectedColor: AppPalette.mint.withValues(alpha: 0.22),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        labelStyle: const TextStyle(fontSize: 12),
      ),
      dividerTheme: DividerThemeData(
        color: Colors.white.withValues(alpha: 0.07),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xFF141717),
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF191D1D),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
      ),
    );
  }

  ThemeData _buildLightTheme() {
    return ThemeData(
      useMaterial3: true,
      colorSchemeSeed: const Color(0xFF0F766E),
      brightness: Brightness.light,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettingsProvider>();

    return MaterialApp(
      title: 'Satang Ledger',
      debugShowCheckedModeBanner: false,
      themeMode: settings.themeMode,
      locale: const Locale('th', 'TH'),
      supportedLocales: const [Locale('th', 'TH'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: _buildLightTheme(),
      darkTheme: _buildDarkTheme(),
      home: const _HomeShell(),
    );
  }
}

class _HomeShell extends StatefulWidget {
  const _HomeShell();

  @override
  State<_HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<_HomeShell> {
  int _selectedIndex = 0;

  static const _screens = [
    CashflowScreen(),
    OverviewScreen(),
    BudgetsScreen(),
    SettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final settings = context.read<AppSettingsProvider>();
      final finance = context.read<FinanceProvider>();
      final analytics = context.read<AnalyticsProvider>();
      final budgets = context.read<BudgetProvider>();
      await settings.load();
      finance.syncSettings(
        weekStartDay: settings.weekStartDay,
        monthStartDay: settings.monthStartDay,
        currencySymbol: settings.currencySymbol,
      );
      analytics.syncSettings(
        weekStartDay: settings.weekStartDay,
        monthStartDay: settings.monthStartDay,
      );
      budgets.syncSettings(monthStartDay: settings.monthStartDay);
      await finance.initialize();
      await Future.wait([analytics.refresh(), budgets.refresh()]);
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettingsProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<FinanceProvider>().syncSettings(
            weekStartDay: settings.weekStartDay,
            monthStartDay: settings.monthStartDay,
            currencySymbol: settings.currencySymbol,
          );
      context.read<AnalyticsProvider>().syncSettings(
            weekStartDay: settings.weekStartDay,
            monthStartDay: settings.monthStartDay,
          );
      context.read<BudgetProvider>().syncSettings(
            monthStartDay: settings.monthStartDay,
          );
    });

    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (idx) {
          setState(() => _selectedIndex = idx);
          if (idx == 1) {
            context.read<AnalyticsProvider>().refresh();
          } else if (idx == 2) {
            context.read<BudgetProvider>().refresh();
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'ไทม์ไลน์',
          ),
          NavigationDestination(
            icon: Icon(Icons.pie_chart_outline),
            selectedIcon: Icon(Icons.pie_chart),
            label: 'ภาพรวม',
          ),
          NavigationDestination(
            icon: Icon(Icons.savings_outlined),
            selectedIcon: Icon(Icons.savings),
            label: 'งบประมาณ',
          ),
          NavigationDestination(
            icon: Icon(Icons.more_horiz_outlined),
            selectedIcon: Icon(Icons.more_horiz),
            label: 'เพิ่มเติม',
          ),
        ],
      ),
    );
  }
}

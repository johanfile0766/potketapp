import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:satang_ledger/models/analytics_models.dart';
import 'package:satang_ledger/widgets/cashflow_summary_card.dart';

void main() {
  testWidgets('CashflowSummaryCard renders net, pills, and mini bars cleanly',
      (WidgetTester tester) async {
    const summary = CashflowSummary(
      incomeSatang: 19305890,
      expenseSatang: 19246590,
      transactionCount: 12,
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: CashflowSummaryCard(
              summary: summary,
              currencySymbol: '฿',
              periodLabel: 'ทั้งหมด',
            ),
          ),
        ),
      ),
    );

    expect(find.text('กระแสเงินสด · ทั้งหมด'), findsOneWidget);
    expect(find.text('฿593.00'), findsOneWidget);
    expect(find.text('฿193,058.90'), findsOneWidget);
    expect(find.text('฿192,465.90'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CashflowSummaryCard handles zero values without overflow',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: CashflowSummaryCard(
              summary: CashflowSummary(
                incomeSatang: 0,
                expenseSatang: 0,
                transactionCount: 0,
              ),
              currencySymbol: '฿',
            ),
          ),
        ),
      ),
    );

    expect(find.text('กระแสเงินสด · ทั้งหมด'), findsOneWidget);
    expect(find.text('฿0.00'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });
}

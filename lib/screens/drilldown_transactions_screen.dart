import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../database/db_helper.dart';
import '../models/filter_preset.dart';
import '../models/money_utils.dart';
import '../models/transaction_record.dart';
import '../providers/app_settings_provider.dart';
import '../widgets/transaction_tile.dart';
import 'transaction_detail_screen.dart';

class DrilldownTransactionsScreen extends StatefulWidget {
  const DrilldownTransactionsScreen({
    super.key,
    required this.title,
    required this.filter,
  });

  final String title;
  final TransactionFilter filter;

  @override
  State<DrilldownTransactionsScreen> createState() =>
      _DrilldownTransactionsScreenState();
}

class _DrilldownTransactionsScreenState
    extends State<DrilldownTransactionsScreen> {
  List<TransactionRecord>? _records;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = context.read<DbHelper>();
    final rows = await db.queryTransactions(widget.filter);
    if (mounted) setState(() => _records = rows);
  }

  @override
  Widget build(BuildContext context) {
    final sym = context.watch<AppSettingsProvider>().currencySymbol;
    final list = _records;
    final totalSatang = list?.fold<int>(0, (s, tx) => s + tx.amountSatang) ?? 0;

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : list.isEmpty
              ? const Center(child: Text('ไม่มีรายการที่ตรงเงื่อนไข'))
              : Column(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      child: Row(
                        children: [
                          Text('${list.length} รายการ'),
                          const Spacer(),
                          Text(
                            'รวม ${MoneyUtils.formatSatang(totalSatang, symbol: sym)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final tx = list[i];
                          return TransactionTile(
                            record: tx,
                            currencySymbol: sym,
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => TransactionDetailScreen(
                                    transactionId: tx.id!,
                                  ),
                                ),
                              );
                              await _load();
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
    );
  }
}

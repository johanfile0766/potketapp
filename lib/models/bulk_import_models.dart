import 'enums.dart';

class BulkTransactionRow {
  const BulkTransactionRow({
    required this.lineNumber,
    required this.rawLine,
    this.transactionAt,
    this.type,
    this.amountSatang,
    this.categoryName,
    this.walletName,
    this.tagNames = const [],
    this.note = '',
    this.error,
    this.missingCategory = false,
    this.missingWallet = false,
    this.missingTags = const [],
    this.dedupHash,
    this.isDuplicate = false,
    this.autoMatchedRuleName,
  });

  final int lineNumber;
  final String rawLine;
  final DateTime? transactionAt;
  final TransactionType? type;
  final int? amountSatang;
  final String? categoryName;
  final String? walletName;
  final List<String> tagNames;
  final String note;
  final String? error;
  final bool missingCategory;
  final bool missingWallet;
  final List<String> missingTags;
  final String? dedupHash;
  final bool isDuplicate;
  final String? autoMatchedRuleName;

  bool get isValid => error == null;
  bool get willImport => isValid && !isDuplicate;
}

class BulkWalletRow {
  const BulkWalletRow({
    required this.lineNumber,
    required this.rawLine,
    this.name,
    this.walletType,
    this.initialBalanceSatang,
    this.error,
    this.alreadyExists = false,
  });

  final int lineNumber;
  final String rawLine;
  final String? name;
  final WalletType? walletType;
  final int? initialBalanceSatang;
  final String? error;
  final bool alreadyExists;

  bool get isValid => error == null;
}

class BulkParseResult {
  const BulkParseResult({
    required this.mode,
    this.transactionRows = const [],
    this.walletRows = const [],
  });

  final BulkImportMode mode;
  final List<BulkTransactionRow> transactionRows;
  final List<BulkWalletRow> walletRows;

  int get totalRows => mode == BulkImportMode.transactions
      ? transactionRows.length
      : walletRows.length;

  int get validCount => mode == BulkImportMode.transactions
      ? transactionRows.where((r) => r.willImport).length
      : walletRows.where((r) => r.isValid && !r.alreadyExists).length;

  int get duplicateCount => mode == BulkImportMode.transactions
      ? transactionRows.where((r) => r.isValid && r.isDuplicate).length
      : walletRows.where((r) => r.isValid && r.alreadyExists).length;

  int get autoMatchedCount => mode == BulkImportMode.transactions
      ? transactionRows
          .where((r) => r.willImport && r.autoMatchedRuleName != null)
          .length
      : 0;

  int get invalidCount => mode == BulkImportMode.transactions
      ? transactionRows.where((r) => !r.isValid).length
      : walletRows.where((r) => !r.isValid).length;

  Set<String> get missingCategories => transactionRows
      .where((r) => r.willImport && r.missingCategory && r.categoryName != null)
      .map((r) => r.categoryName!)
      .toSet();

  Set<String> get missingWallets => transactionRows
      .where((r) => r.willImport && r.missingWallet && r.walletName != null)
      .map((r) => r.walletName!)
      .toSet();

  Set<String> get missingTags => transactionRows
      .where((r) => r.willImport)
      .expand((r) => r.missingTags)
      .toSet();
}

class BulkImportCommitResult {
  const BulkImportCommitResult({
    this.batchId,
    required this.importedCount,
    required this.skippedCount,
    this.skippedDuplicateCount = 0,
    required this.createdWallets,
    required this.createdCategories,
    required this.createdTags,
  });

  final String? batchId;
  final int importedCount;
  final int skippedCount;
  final int skippedDuplicateCount;
  final int createdWallets;
  final int createdCategories;
  final int createdTags;
}

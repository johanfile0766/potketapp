import 'category.dart';
import 'enums.dart';
import 'tag.dart';
import 'wallet.dart';

class TransactionRecord {
  const TransactionRecord({
    this.id,
    required this.type,
    required this.amountSatang,
    this.note = '',
    required this.categoryId,
    required this.walletId,
    required this.transactionAt,
    this.scheduledDate,
    this.status = TransactionStatus.posted,
    this.recurringRuleId,
    this.installmentGroupId,
    this.installmentIndex,
    this.installmentTotal,
    this.isEarlyPayoff = false,
    this.payoffDiscountSatang = 0,
    this.reminderAt,
    this.importBatchId,
    this.dedupHash,
    this.deletedAt,
    required this.createdAt,
    required this.updatedAt,
    this.category,
    this.wallet,
    this.tags = const [],
  });

  final int? id;
  final TransactionType type;
  final int amountSatang;
  final String note;
  final int categoryId;
  final int walletId;
  final int transactionAt;
  final String? scheduledDate;
  final TransactionStatus status;
  final int? recurringRuleId;
  final String? installmentGroupId;
  final int? installmentIndex;
  final int? installmentTotal;
  final bool isEarlyPayoff;
  final int payoffDiscountSatang;
  final int? reminderAt;
  final String? importBatchId;
  final String? dedupHash;
  final int? deletedAt;
  final int createdAt;
  final int updatedAt;

  // Hydrated relations for UI display
  final CategoryModel? category;
  final Wallet? wallet;
  final List<TagModel> tags;

  bool get isInstallmentItem =>
      installmentGroupId != null &&
      installmentIndex != null &&
      installmentTotal != null &&
      !isEarlyPayoff;

  bool get isRecurring => recurringRuleId != null && !isEarlyPayoff;

  String get installmentBadge =>
      (installmentIndex != null && installmentTotal != null)
          ? '$installmentIndex/$installmentTotal'
          : '';

  TransactionRecord copyWith({
    int? id,
    TransactionType? type,
    int? amountSatang,
    String? note,
    int? categoryId,
    int? walletId,
    int? transactionAt,
    String? scheduledDate,
    TransactionStatus? status,
    int? recurringRuleId,
    String? installmentGroupId,
    int? installmentIndex,
    int? installmentTotal,
    bool? isEarlyPayoff,
    int? payoffDiscountSatang,
    int? reminderAt,
    String? importBatchId,
    String? dedupHash,
    int? deletedAt,
    bool clearDeletedAt = false,
    int? createdAt,
    int? updatedAt,
    CategoryModel? category,
    Wallet? wallet,
    List<TagModel>? tags,
  }) {
    return TransactionRecord(
      id: id ?? this.id,
      type: type ?? this.type,
      amountSatang: amountSatang ?? this.amountSatang,
      note: note ?? this.note,
      categoryId: categoryId ?? this.categoryId,
      walletId: walletId ?? this.walletId,
      transactionAt: transactionAt ?? this.transactionAt,
      scheduledDate: scheduledDate ?? this.scheduledDate,
      status: status ?? this.status,
      recurringRuleId: recurringRuleId ?? this.recurringRuleId,
      installmentGroupId: installmentGroupId ?? this.installmentGroupId,
      installmentIndex: installmentIndex ?? this.installmentIndex,
      installmentTotal: installmentTotal ?? this.installmentTotal,
      isEarlyPayoff: isEarlyPayoff ?? this.isEarlyPayoff,
      payoffDiscountSatang: payoffDiscountSatang ?? this.payoffDiscountSatang,
      reminderAt: reminderAt ?? this.reminderAt,
      importBatchId: importBatchId ?? this.importBatchId,
      dedupHash: dedupHash ?? this.dedupHash,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      category: category ?? this.category,
      wallet: wallet ?? this.wallet,
      tags: tags ?? this.tags,
    );
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'type': type.dbValue,
      'amount_satang': amountSatang,
      'note': note,
      'category_id': categoryId,
      'wallet_id': walletId,
      'transaction_at': transactionAt,
      'scheduled_date': scheduledDate,
      'status': status.dbValue,
      'recurring_rule_id': recurringRuleId,
      'installment_group_id': installmentGroupId,
      'installment_index': installmentIndex,
      'installment_total': installmentTotal,
      'is_early_payoff': isEarlyPayoff ? 1 : 0,
      'payoff_discount_satang': payoffDiscountSatang,
      'reminder_at': reminderAt,
      'import_batch_id': importBatchId,
      'dedup_hash': dedupHash,
      'deleted_at': deletedAt,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  factory TransactionRecord.fromMap(
    Map<String, Object?> map, {
    CategoryModel? category,
    Wallet? wallet,
    List<TagModel> tags = const [],
  }) {
    return TransactionRecord(
      id: map['id'] as int?,
      type: TransactionType.fromDb(map['type'] as String),
      amountSatang: map['amount_satang'] as int? ?? 0,
      note: map['note'] as String? ?? '',
      categoryId: map['category_id'] as int,
      walletId: map['wallet_id'] as int,
      transactionAt: map['transaction_at'] as int,
      scheduledDate: map['scheduled_date'] as String?,
      status: TransactionStatus.fromDb(map['status'] as String),
      recurringRuleId: map['recurring_rule_id'] as int?,
      installmentGroupId: map['installment_group_id'] as String?,
      installmentIndex: map['installment_index'] as int?,
      installmentTotal: map['installment_total'] as int?,
      isEarlyPayoff: (map['is_early_payoff'] as int? ?? 0) == 1,
      payoffDiscountSatang: map['payoff_discount_satang'] as int? ?? 0,
      reminderAt: map['reminder_at'] as int?,
      importBatchId: map['import_batch_id'] as String?,
      dedupHash: map['dedup_hash'] as String?,
      deletedAt: map['deleted_at'] as int?,
      createdAt: map['created_at'] as int? ?? 0,
      updatedAt: map['updated_at'] as int? ?? 0,
      category: category,
      wallet: wallet,
      tags: tags,
    );
  }
}

class InstallmentPlanSummary {
  const InstallmentPlanSummary({
    required this.groupId,
    required this.title,
    required this.type,
    required this.totalCount,
    required this.postedCount,
    required this.scheduledCount,
    required this.cancelledCount,
    required this.totalPrincipalSatang,
    required this.paidSatang,
    required this.remainingSatang,
    required this.discountSatang,
    required this.isEarlyPaidOff,
    required this.categoryId,
    required this.walletId,
    this.recurringRuleId,
    required this.transactions,
  });

  final String groupId;
  final String title;
  final TransactionType type;
  final int totalCount;
  final int postedCount;
  final int scheduledCount;
  final int cancelledCount;
  final int totalPrincipalSatang;
  final int paidSatang;
  final int remainingSatang;
  final int discountSatang;
  final bool isEarlyPaidOff;
  final int categoryId;
  final int walletId;
  final int? recurringRuleId;
  final List<TransactionRecord> transactions;

  bool get canEarlyPayoff => scheduledCount > 0 && remainingSatang > 0;
}

class EarlyPayoffResult {
  const EarlyPayoffResult({
    required this.payoffTransactionId,
    required this.cancelledTransactionIds,
    required this.remainingSatang,
    required this.discountSatang,
    required this.payoffSatang,
    required this.closedRangeLabel,
  });

  final int payoffTransactionId;
  final List<int> cancelledTransactionIds;
  final int remainingSatang;
  final int discountSatang;
  final int payoffSatang;
  final String closedRangeLabel;
}

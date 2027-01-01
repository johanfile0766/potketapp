import '../models/auto_rule.dart';
import '../models/category.dart';
import '../models/enums.dart';
import '../models/money_utils.dart';
import '../models/tag.dart';
import '../models/wallet.dart';

class SmartEntryParsed {
  const SmartEntryParsed({
    required this.rawText,
    required this.type,
    this.amountSatang,
    required this.note,
    this.categoryId,
    this.categoryName,
    this.walletId,
    this.walletName,
    this.tagNames = const [],
    this.matchedRuleName,
  });

  final String rawText;
  final TransactionType type;
  final int? amountSatang;
  final String note;
  final int? categoryId;
  final String? categoryName;
  final int? walletId;
  final String? walletName;
  final List<String> tagNames;
  final String? matchedRuleName;

  bool get hasAmount => amountSatang != null && amountSatang! > 0;
}

/// Parses a single-line quick entry such as:
///   `ข้าวเที่ยง 65 #งาน scb`
///   `+เงินเดือน 35000 ธนาคาร`
///   `เติมน้ำมัน PTT 800.50 #รถ credit`
/// Extracts type, integer satang amount, #tags, wallet alias, note,
/// and applies matching [AutoRule]s to auto-fill category & extra tags.
class SmartEntryService {
  SmartEntryService._();

  static const List<String> sampleInputs = [
    'ข้าวเที่ยง 65 #งาน เงินสด',
    'กาแฟ 55 #คาเฟ่ อีวอลเล็ต',
    'เติมน้ำมัน PTT 800.50 #รถ credit',
    '+เงินเดือน 35000 ธนาคาร',
  ];

  static const Map<String, WalletType> _walletAliases = {
    'เงินสด': WalletType.cash,
    'cash': WalletType.cash,
    'ธนาคาร': WalletType.bank,
    'แบงก์': WalletType.bank,
    'bank': WalletType.bank,
    'scb': WalletType.bank,
    'kbank': WalletType.bank,
    'bbl': WalletType.bank,
    'ktb': WalletType.bank,
    'bay': WalletType.bank,
    'ttb': WalletType.bank,
    'kma': WalletType.bank,
    'gsb': WalletType.bank,
    'วอลเล็ต': WalletType.ewallet,
    'อีวอลเล็ต': WalletType.ewallet,
    'ewallet': WalletType.ewallet,
    'wallet': WalletType.ewallet,
    'truemoney': WalletType.ewallet,
    'promptpay': WalletType.ewallet,
    'บัตร': WalletType.credit,
    'บัตรเครดิต': WalletType.credit,
    'เครดิต': WalletType.credit,
    'credit': WalletType.credit,
    'card': WalletType.credit,
    'ktc': WalletType.credit,
  };

  static SmartEntryParsed parse({
    required String rawInput,
    required List<Wallet> wallets,
    required List<CategoryModel> categories,
    required List<TagModel> tags,
    required List<AutoRule> autoRules,
  }) {
    var working = rawInput.trim();
    var type = TransactionType.expense;

    // 1. Detect leading income indicator (+, รับ, รายรับ)
    if (working.startsWith('+')) {
      type = TransactionType.income;
      working = working.substring(1).trim();
    } else {
      final incomeLead = RegExp(r'^(รายรับ|รับ)\s+').firstMatch(working);
      if (incomeLead != null) {
        type = TransactionType.income;
        working = working.substring(incomeLead.end).trim();
      }
    }

    // 2. Extract #tags (case-insensitive deduplication)
    final tagNames = <String>[];
    final tagLowerSet = <String>{};
    final tagRegex = RegExp(r'#([^\s#,;]+)');
    for (final m in tagRegex.allMatches(working)) {
      final tagName = m.group(1)?.trim() ?? '';
      final lower = tagName.toLowerCase();
      if (tagName.isNotEmpty && tagLowerSet.add(lower)) {
        tagNames.add(tagName);
      }
    }
    working = working.replaceAll(tagRegex, ' ').trim();

    // 3. Tokenize remaining text to extract amount (prefers last valid number) & wallet
    final tokens = working
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    int? amountIndex;
    int? amountSatang;
    final amountPattern = RegExp(r'^(\+)?฿?([\d,]+(?:\.\d{1,2})?)$');
    for (var i = tokens.length - 1; i >= 0; i--) {
      final m = amountPattern.firstMatch(tokens[i]);
      if (m == null) continue;
      final parsed = MoneyUtils.parseToSatang(
        m.group(2)!,
        allowNegative: false,
        allowZero: false,
      );
      if (parsed != null) {
        amountIndex = i;
        amountSatang = parsed;
        // Support inline "+5000" income token such as "โบนัส +5000 scb".
        if (m.group(1) == '+') {
          type = TransactionType.income;
        }
        break;
      }
    }

    Wallet? matchedWallet;
    int? walletIndex;

    // Pass A: exact wallet name or known alias
    for (var i = tokens.length - 1; i >= 0; i--) {
      if (i == amountIndex) continue;
      final lower = tokens[i].toLowerCase();
      final exact = wallets.where((w) => w.name.toLowerCase() == lower);
      if (exact.isNotEmpty) {
        matchedWallet = exact.first;
        walletIndex = i;
        break;
      }
      final aliasType = _walletAliases[lower];
      if (aliasType != null) {
        final byType = wallets.where((w) => w.walletType == aliasType);
        if (byType.isNotEmpty) {
          matchedWallet = byType.first;
          walletIndex = i;
          break;
        }
      }
    }

    // Pass B: fallback substring match only for >=3 chars to avoid false hits like "สด" in "หมู สด"
    if (matchedWallet == null) {
      for (var i = tokens.length - 1; i >= 0; i--) {
        if (i == amountIndex) continue;
        final lower = tokens[i].toLowerCase();
        if (lower.length < 3) continue;
        final partial = wallets.where((w) => w.name.toLowerCase().contains(lower));
        if (partial.isNotEmpty) {
          matchedWallet = partial.first;
          walletIndex = i;
          break;
        }
      }
    }

    final noteTokens = <String>[];
    for (var i = 0; i < tokens.length; i++) {
      if (i == amountIndex || i == walletIndex) continue;
      noteTokens.add(tokens[i]);
    }
    final note = noteTokens.join(' ').trim();

    // 4. Match Auto-Rules (highest priority first, tie-broken by id ASC)
    int? categoryId;
    String? categoryName;
    String? matchedRuleName;

    final tagById = {for (final t in tags) if (t.id != null) t.id!: t};
    final catById = {for (final c in categories) if (c.id != null) c.id!: c};

    final sortedRules = [...autoRules]
      ..sort((a, b) {
        final p = b.priority.compareTo(a.priority);
        return p != 0 ? p : (a.id ?? 0).compareTo(b.id ?? 0);
      });

    for (final rule in sortedRules) {
      if (!rule.matches(note: note.isNotEmpty ? note : rawInput, txType: type.dbValue)) {
        continue;
      }
      var appliedAny = false;
      if (categoryId == null && rule.categoryId != null) {
        final cat = catById[rule.categoryId!];
        if (cat != null && cat.type == type) {
          categoryId = cat.id;
          categoryName = cat.name;
          appliedAny = true;
        }
      }
      for (final tagId in rule.tagIds) {
        final t = tagById[tagId];
        if (t != null && tagLowerSet.add(t.name.toLowerCase())) {
          tagNames.add(t.name);
          appliedAny = true;
        }
      }
      if (appliedAny) {
        matchedRuleName ??= rule.name;
      }
    }

    return SmartEntryParsed(
      rawText: rawInput,
      type: type,
      amountSatang: amountSatang,
      note: note,
      categoryId: categoryId,
      categoryName: categoryName,
      walletId: matchedWallet?.id,
      walletName: matchedWallet?.name,
      tagNames: tagNames,
      matchedRuleName: matchedRuleName,
    );
  }
}

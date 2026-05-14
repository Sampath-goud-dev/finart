import '../models/parsed_txn.dart';

class MoneyParser {
  bool looksLikeTransaction(String raw) {
    final s = raw.toLowerCase();

    // must have money
    final hasMoney = s.contains('₹') || s.contains('rs') || s.contains('inr');
    if (!hasMoney) return false;

    // hard block promo noise (use word-boundary matching to avoid accidental matches)
    final noise = [
      'about to expire',
      'recharge now',
      'offer',
      'discount',
      'voucher',
      'coupon',
      'subscription',
      'convenience fee',
      'hotstar',
      'jiohotstar',
      'validity',
      'cash prize',
      // informational/balance msgs
      'passbook balance',
      'available balance',
      'mini statement',
      'statement',
      'contribution',
      'due month',
    ];

    for (final n in noise) {
      final re = RegExp(r'\b' + RegExp.escape(n) + r'\b', caseSensitive: false);
      if (re.hasMatch(s)) return false;
    }

    // strong signals (always accept)
    final strong = [
      'debited',
      'credited',
      'withdrawn',
      'deposit',
      'deposited',
      'dr ',
      ' cr ',
    ];
    if (strong.any(s.contains)) return true;

    // soft signals like "sent/received/paid" need extra proof to avoid promos
    final soft = ['sent', 'received', 'paid'];
    final hasSoft = soft.any(s.contains);
    if (!hasSoft) return false;

    // extra proof (bank transfer markers)
    final proof = [
      'ref',
      'upi',
      'utr',
      'rrn',
      'a/c',
      'acct',
      'imps',
      'neft',
      'rtgs',
      'to ',
      'from ',
    ];
    final hasProof = proof.any(s.contains);

    return hasProof;
  }

  ParsedTxn? parse(String raw, {int? fallbackTimeMs}) {
    if (!looksLikeTransaction(raw)) return null;

    final s = raw.replaceAll('\n', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final lower = s.toLowerCase();

    if (_isCreditCardPaymentConfirmation(lower)) return null;

    final amountPaise = _extractAmountPaise(s);
    if (amountPaise == null || amountPaise <= 0) return null;

    /*if(amountPaise/100==182){
      print("");
    }*/

    final type = _detectType(lower);
    if (type == null) return null;

    final refId = _extractRefId(s);
    final merchant = _extractMerchant(s, type);
    final category = _categorize(merchant, lower, type);

    final timeMs = fallbackTimeMs ?? DateTime.now().millisecondsSinceEpoch;

    return ParsedTxn(
      amountPaise: amountPaise,
      type: type,
      merchant: merchant,
      refId: refId,
      txnTimeMillis: timeMs,
      category: category,
      rawText: s,
    );
  }

  int? _extractAmountPaise(String s) {
    // Prefer amounts that appear near transaction verbs
    final preferred = <RegExp>[
      RegExp(
        r'(debited|credited|spent|paid|received|sent|deposit|deposited|withdrawn)\s*(?:by|with|of|for)?\s*(₹|rs\.?|inr)\s*[:\-]?\s*([0-9,]+(?:\.[0-9]{1,2})?)',
        caseSensitive: false,
      ),
      RegExp(
        r'(₹|rs\.?|inr)\s*[:\-]?\s*([0-9,]+(?:\.[0-9]{1,2})?)\s*(?:has been )?(debited|credited|spent|paid|received|sent|deposit|deposited|withdrawn)',
        caseSensitive: false,
      ),
    ];

    for (final re in preferred) {
      final m = re.firstMatch(s);
      if (m != null) {
        final numStr = (m.group(3) ?? m.group(2) ?? '').replaceAll(',', '');
        final paise = _toPaise(numStr);
        if (paise != null) return paise;
      }
    }

    // Fallback: first money amount
    final re = RegExp(
      r'(₹|rs\.?|inr)\s*[:\-]?\s*([0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)',
      caseSensitive: false,
    );
    final m = re.firstMatch(s);
    if (m == null) return null;

    final numStr = (m.group(2) ?? '').replaceAll(',', '');
    return _toPaise(numStr);
  }

  int? _toPaise(String numStr) {
    if (numStr.isEmpty) return null;
    final parts = numStr.split('.');
    final rupees = int.tryParse(parts[0]);
    if (rupees == null) return null;
    int paise = rupees * 100;
    if (parts.length > 1) {
      final frac = parts[1].padRight(2, '0').substring(0, 2);
      paise += int.tryParse(frac) ?? 0;
    }
    return paise;
  }

  TxnType? _detectType(String lower) {
    final expenseWords = [
      'debited',
      'debit',
      'spent',
      'paid',
      'purchase',
      'withdrawn',
      'sent ',
      'sent to',
      'dr ',
    ];

    final incomeWords = [
      'credited',
      'credit',
      'received',
      'received from',
      'refund',
      'deposit',
      'deposited',
      'reversal',
      'cr ',
    ];

    final isExpense = expenseWords.any(lower.contains);
    final isIncome = incomeWords.any(lower.contains);

    if (isExpense && !isIncome) return TxnType.expense;
    if (isIncome && !isExpense) return TxnType.income;

    if (lower.contains('debited')) return TxnType.expense;
    if (lower.contains('credited')) return TxnType.income;


    return null;
  }

  bool _isCreditCardPaymentConfirmation(String lower) {
    final hasPayment = RegExp(r'\b(payment|paid)\b').hasMatch(lower);
    final hasCardContext = RegExp(
      r'\b(cardmember|credit card|card ending|card no|card account)\b',
    ).hasMatch(lower);
    final creditedToCard = RegExp(
      r'\bcredited\s+(?:to|tp|towards)\s+(?:your\s+)?card\b',
    ).hasMatch(lower);

    return hasPayment && (hasCardContext || creditedToCard);
  }

  String? _extractRefId(String s) {
    final patterns = <RegExp>[
      RegExp(r'\bUPI\b\s*[:\-]?\s*([0-9A-Za-z]{8,})', caseSensitive: false),
      RegExp(r'UPI\s*Ref(?:erence)?\s*[:\-]?\s*([0-9A-Za-z]{8,})', caseSensitive: false),
      RegExp(r'\bUTR\b\s*[:\-]?\s*([0-9A-Za-z]{8,})', caseSensitive: false),
      RegExp(r'\bRRN\b\s*[:\-]?\s*([0-9A-Za-z]{8,})', caseSensitive: false),
      RegExp(r'\bTxn(?:\s*Id)?\b\s*[:\-]?\s*([0-9A-Za-z]{6,})', caseSensitive: false),
      RegExp(r'\bRef(?:\s*No\.?)?\b\s*[:\-]?\s*([0-9A-Za-z]{6,})', caseSensitive: false),
    ];
    for (final re in patterns) {
      final m = re.firstMatch(s);
      if (m != null) return m.group(1);
    }
    return null;
  }

  String? _extractMerchant(String s, TxnType type) {
    // Basic to/at/from extraction
    final patterns = <RegExp>[
      RegExp(r'\bto\s+([A-Za-z0-9 &._\-]{2,60})', caseSensitive: false),
      RegExp(r'\bat\s+([A-Za-z0-9 &._\-]{2,60})', caseSensitive: false),
      RegExp(r'\bfrom\s+([A-Za-z0-9 &._\-]{2,60})', caseSensitive: false),
    ];

    for (final re in patterns) {
      final m = re.firstMatch(s);
      if (m != null) {
        var v = (m.group(1) ?? '').trim();

        // Stop at ref/date like tokens
        v = v
            .split(RegExp(r'\b(?:upi|ref|utr|rrn|txn|id|on|date)\b',
            caseSensitive: false))
            .first;

        // Remove trailing numbers (dates like 03/03)
        v = v.replaceAll(RegExp(r'\d+.*$'), '').trim();

        v = v.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (v.isNotEmpty) return _cleanMerchant(v);
      }
    }

    // ✅ Fallback: "...; MERCHANT credited." (common in ICICI/HDFC alerts)
    final m2 = RegExp(
      r';\s*([A-Za-z0-9 &._\-]{2,40})\s+credited\b',
      caseSensitive: false,
    ).firstMatch(s);

    if (m2 != null) {
      final v = (m2.group(1) ?? '').trim();
      if (v.isNotEmpty) return _cleanMerchant(v);
    }

    return null;
  }

  String _cleanMerchant(String v) {
    var out = v
        .replaceAll(RegExp(r'\b(?:upi|ref|utr|rrn|txn|id)\b.*$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[^A-Za-z0-9 @&._\-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (out.length > 40) out = out.substring(0, 40).trim();
    return out.isEmpty ? 'Unknown' : out;
  }

  String _categorize(String? merchant, String lower, TxnType type) {
    final m = (merchant ?? '').toLowerCase();

    bool hasAny(List<String> kws) => kws.any((k) => m.contains(k) || lower.contains(k));

    // Income categories
    if (type == TxnType.income) {
      if (hasAny(['salary', 'payroll', 'credited salary'])) return 'Salary';
      if (hasAny(['refund', 'reversal'])) return 'Refund';
      if (hasAny(['cashback', 'reward'])) return 'Cashback';
      if (hasAny(['interest'])) return 'Interest';
      return 'Income';
    }

    // Expense categories
    final categories = <String, List<String>>{
      'Food': [
        'swiggy', 'zomato', 'restaurant', 'cafe', 'coffee', 'dining', 'hotel',
        'cloud kitchen', 'biryani', 'pizza', 'burger', 'eatery'
      ],
      'Groceries': [
        'dmart',
        'more',
        'reliance fresh',
        'bigbasket',
        'bbnow',       // ✅ ADD
        'blinkit',     // ✅ ADD
        'zepto',       // ✅ ADD
        'instamart',   // ✅ ADD
        'grocery',
        'supermarket',
        'mart',
        'fresh',
        'kirana'
      ],
      'Home & Kitchen': [
        'home', 'kitchen', 'chimney', 'utensil', 'utensils', 'cookware',
        'appliance', 'mixer', 'grinder', 'furniture', 'ikea'
      ],
      'Shopping': ['amazon', 'flipkart', 'myntra', 'ajio', 'meesho', 'shopping', 'fashion', 'clothing'],
      'Travel': ['uber', 'ola', 'rapido', 'metro', 'bus', 'train', 'irctc', 'flight', 'makemytrip', 'ixigo', 'goibibo'],
      'Fuel': ['fuel', 'petrol', 'diesel', 'hpcl', 'bpcl', 'indian oil', 'ioc'],
      'Bills': ['electricity', 'water', 'gas', 'bill', 'broadband', 'wifi', 'recharge', 'jio', 'airtel', 'vi', 'bsnl', 'dth'],
      'EMI/Loan': ['emi', 'loan', 'installment', 'interest'],
      'Rent': ['rent', 'landlord'],
      'Insurance': ['insurance', 'premium', 'lic', 'policy'],
      'Health': ['pharmacy', 'medical', 'hospital', 'clinic', 'apollo', 'medplus', '1mg'],
      'Education': ['school', 'college', 'tuition', 'course', 'udemy', 'coursera', 'byju'],
      'Entertainment': ['movie', 'bookmyshow', 'netflix', 'prime', 'hotstar', 'spotify', 'ott'],
      'Transfer': ['upi', 'imps', 'neft', 'rtgs', 'transfer'],
    };

    // Kitchen ambiguity: food-order context => Food else Home & Kitchen
    if ((m.contains('kitchen') || lower.contains('kitchen')) &&
        hasAny(['swiggy', 'zomato', 'order', 'delivered', 'restaurant', 'food'])) {
      return 'Food';
    }
    if (m.contains('kitchen') || lower.contains('kitchen')) {
      return 'Food';
      // return 'Home & Kitchen';
    }

    for (final entry in categories.entries) {
      if (hasAny(entry.value)) return entry.key;
    }

    return 'Others';
  }
}

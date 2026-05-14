import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../core/models/parsed_txn.dart';
import 'transaction_db.dart';

class TransactionRepo {
  TransactionRepo(this._db);
  final TransactionDb _db;

  String _uuid() {
    final now = DateTime.now().microsecondsSinceEpoch;
    final rnd = Random().nextInt(1 << 32);
    final bytes = utf8.encode('$now-$rnd');
    return sha1.convert(bytes).toString();
  }

  // Effective month = current month + last 3 days of previous month
  (int startMs, int endMs) _effectiveMonthRangeMs() {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    final nextMonthStart = DateTime(now.year, now.month + 1, 1);
    final monthEnd = nextMonthStart.subtract(const Duration(milliseconds: 1));

    final prevMonthEnd = monthStart.subtract(const Duration(milliseconds: 1));
    final shiftStart = prevMonthEnd.subtract(const Duration(days: 2)); // last 3 days

    return (shiftStart.millisecondsSinceEpoch, monthEnd.millisecondsSinceEpoch);
  }

  bool _shouldBlockTransferMarking(String combinedText) {
    // telecom/bills/recharge keywords
    final telecomBill = <RegExp>[
      RegExp(r'\bvodafone\b', caseSensitive: false),
      RegExp(r'\bidea\b', caseSensitive: false),
      RegExp(r'\bvodafone\s+idea\b', caseSensitive: false),
      RegExp(r'\bvi\b', caseSensitive: false),
      RegExp(r'\bairtel\b', caseSensitive: false),
      RegExp(r'\bjio\b', caseSensitive: false),
      RegExp(r'\bbsnl\b', caseSensitive: false),

      RegExp(r'\brecharge\b', caseSensitive: false),
      RegExp(r'\bbill\b', caseSensitive: false),
      RegExp(r'\bdth\b', caseSensitive: false),
      RegExp(r'\bbroadband\b', caseSensitive: false),
      RegExp(r'\belectricity\b', caseSensitive: false),
      RegExp(r'\bwater\b', caseSensitive: false),
      RegExp(r'\bgas\b', caseSensitive: false),
      RegExp(r'\bemi\b', caseSensitive: false),
      RegExp(r'\bloan\b', caseSensitive: false),
      RegExp(r'\binsurance\b', caseSensitive: false),
      RegExp(r'\bpremium\b', caseSensitive: false),
      RegExp(r'\bcredit card\b', caseSensitive: false),
      RegExp(r'\bcc payment\b', caseSensitive: false),
    ];
    if (telecomBill.any((re) => re.hasMatch(combinedText))) return true;

    // refunds/reversals
    final refundLike = <RegExp>[
      RegExp(r'\brefund\b', caseSensitive: false),
      RegExp(r'\breversal\b', caseSensitive: false),
      RegExp(r'\breversed\b', caseSensitive: false),
      RegExp(r'\bchargeback\b', caseSensitive: false),
      RegExp(r'credited\s+back', caseSensitive: false),
      RegExp(r'\bfailed\b', caseSensitive: false),
    ];
    if (refundLike.any((re) => re.hasMatch(combinedText))) return true;

    return false;
  }

  Future<void> _reconcileTransfersForRefId(String? refId) async {
    if (refId == null || refId.trim().isEmpty) return;

    final candidates = await _db.transferCandidateAmounts(refId);

    for (final c in candidates) {
      final amt = (c['amountPaise'] as int?) ?? 0;
      if (amt <= 0) continue;

      // ✅ reset first (if previously wrongly marked)
      await _db.unmarkTransferByRefAmount(refId: refId, amountPaise: amt);

      final pair = await _db.byRefAmount(refId, amt);
      if (pair.length < 2) continue;

      final hasIncome = pair.any((t) => t.type == 'income');
      final hasExpense = pair.any((t) => t.type == 'expense');
      if (!hasIncome || !hasExpense) continue;

      // ✅ must be within 10 minutes
      final minT = pair.first.txnTimeMillis;
      final maxT = pair.last.txnTimeMillis;
      if ((maxT - minT) > 10 * 60 * 1000) continue;

      // combined merchant/category/text
      final combined = pair
          .map((e) =>
      '${(e.merchant ?? '').toLowerCase()} ${(e.category).toLowerCase()} ${e.rawText.toLowerCase()}')
          .join(' | ');

      // ✅ block telecom/bills/refunds from being transfers
      if (_shouldBlockTransferMarking(combined)) continue;

      // ✅ now safe
      await _db.markTransferByRefAmount(refId: refId, amountPaise: amt);
    }
  }

  Future<bool> insertIfNew(ParsedTxn txn, String uniqueKey) async {
    final mk = normalizeMerchantKey(txn.merchant);

    // ✅ Apply learned category if exists
    var category = txn.category;
    if (mk.isNotEmpty) {
      final learned = await _db.getMerchantRule(mk);
      if (learned != null && learned.isNotEmpty) {
        category = learned;
      }
    }

    final row = TransactionRow(
      id: _uuid(),
      amountPaise: txn.amountPaise,
      type: txn.type.name,
      merchant: txn.merchant,
      txnTimeMillis: txn.txnTimeMillis,
      category: category, // ✅ use learned
      source: txn.source,
      refId: txn.refId,
      uniqueKey: uniqueKey,
      rawText: txn.rawText,
      isTransfer: 0,
    );

    final inserted = await _db.insertIgnore(row);

    if (inserted) {
      await _reconcileTransfersForRefId(txn.refId);
    }

    return inserted;
  }

  Future<List<TransactionRow>> latest({int limit = 200}) => _db.latest(limit: limit);

  Future<Map<String, int>> cashflowForThisMonth() async {
    final database = await _db.db;
    final (startMs, endMs) = _effectiveMonthRangeMs();

    final rows = await database.query(
      'transactions',
      columns: ['amountPaise', 'type'],
      where: 'txnTimeMillis BETWEEN ? AND ? AND isTransfer = 0',
      whereArgs: [startMs, endMs],
    );

    int income = 0;
    int expense = 0;

    for (final r in rows) {
      final amt = (r['amountPaise'] as int?) ?? 0;
      final type = (r['type'] as String?) ?? '';
      if (type == 'income') income += amt;
      if (type == 'expense') expense += amt;
    }

    return {'income': income, 'expense': expense};
  }

  Future<List<Map<String, Object?>>> expenseCategoryTotalsThisMonth() async {
    final (startMs, endMs) = _effectiveMonthRangeMs();
    return _db.categoryTotalsForRange(
      startMs,
      endMs,
      type: 'expense',
      excludeTransfers: true,
    );
  }

  Future<List<TransactionRow>> thisMonthFiltered({
    String? type,
    bool excludeTransfers = false,
  }) async {
    final (startMs, endMs) = _effectiveMonthRangeMs();
    return _db.byRangeFiltered(
      fromMs: startMs,
      toMs: endMs,
      type: type,
      excludeTransfers: excludeTransfers,
    );
  }

  Future<List<TransactionRow>> thisEffectiveMonthLatest({int limit = 5}) async {
    final rows = await thisMonthFiltered(type: null, excludeTransfers: true);
    return rows.take(limit).toList();
  }

  /// Optional: show transfers separately if you want later
  Future<List<TransactionRow>> transfersThisMonth() async {
    final database = await _db.db;
    final (startMs, endMs) = _effectiveMonthRangeMs();

    final rows = await database.query(
      'transactions',
      where: 'txnTimeMillis BETWEEN ? AND ? AND isTransfer = 1',
      whereArgs: [startMs, endMs],
      orderBy: 'txnTimeMillis DESC',
    );

    return rows.map(TransactionRow.fromMap).toList();
  }

  String normalizeMerchantKey(String? merchant) {
    if (merchant == null) return '';
    var m = merchant.toLowerCase().trim();
    if (m.isEmpty) return '';

    // basic cleanup
    m = m
        .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    // remove common useless tokens (bank/sms noise)
    const removeWords = <String>[
      'upi', 'imps', 'neft', 'rtgs', 'txn', 'txnid', 'ref', 'rrn', 'utr',
      'debit', 'debited', 'credit', 'credited', 'a c', 'a/c', 'acct', 'account',
      'bank', 'bal', 'avl', 'available', 'info', 'vpa',
      'pay', 'payment', 'paid', 'received', 'sent',
      'on', 'at', 'by', 'from', 'to',
    ];

    for (final w in removeWords) {
      m = m.replaceAll(RegExp(r'\b' + RegExp.escape(w) + r'\b'), ' ');
    }
    m = m.replaceAll(RegExp(r'\s+'), ' ').trim();

    // ---------- canonical brand mapping ----------
    // Shopping / marketplaces
    if (_hasAny(m, ['amazon', 'amzn', 'amazonpay', 'amazon pay', 'amz'])) return 'amazon';
    if (_hasAny(m, ['flipkart', 'fk'])) return 'flipkart';
    if (_hasAny(m, ['myntra'])) return 'myntra';
    if (_hasAny(m, ['ajio'])) return 'ajio';
    if (_hasAny(m, ['meesho'])) return 'meesho';

    // Food / quick commerce
    // Decide your preference:
    // - If you want Instamart separate -> return 'instamart'
    // - Else treat as swiggy -> return 'swiggy'
    if (_hasAny(m, ['instamart'])) return 'instamart';
    if (_hasAny(m, ['swiggy'])) return 'swiggy';
    if (_hasAny(m, ['zomato'])) return 'zomato';

    if (_hasAny(m, ['blinkit', 'grofers'])) return 'blinkit';
    if (_hasAny(m, ['zepto'])) return 'zepto';
    if (_hasAny(m, ['bigbasket', 'bbnow', 'bb now', 'bb-now'])) return 'bbnow';
    if (_hasAny(m, ['dmart', 'd mart'])) return 'dmart';

    // Payments / wallets
    if (_hasAny(m, ['paytm'])) return 'paytm';
    if (_hasAny(m, ['phonepe', 'phone pe'])) return 'phonepe';
    if (_hasAny(m, ['googlepay', 'gpay', 'google pay'])) return 'gpay';
    if (_hasAny(m, ['bharatpe', 'bharat pe'])) return 'bharatpe';
    if (_hasAny(m, ['razorpay'])) return 'razorpay';

    // Telecom / bills (helps you NOT mis-classify later)
    if (_hasAny(m, ['airtel', 'bharti airtel'])) return 'airtel';
    if (_hasAny(m, ['jio', 'reliance jio'])) return 'jio';
    if (_hasAny(m, ['vodafone idea', 'vodafone', 'idea', 'vi'])) return 'vodafone';
    if (_hasAny(m, ['bsnl'])) return 'bsnl';

    // OTT / subscriptions
    if (_hasAny(m, ['netflix'])) return 'netflix';
    if (_hasAny(m, ['prime', 'amazonprime', 'amazon prime'])) return 'primevideo';
    if (_hasAny(m, ['hotstar', 'jiohotstar'])) return 'hotstar';
    if (_hasAny(m, ['spotify'])) return 'spotify';

    // Transport
    if (_hasAny(m, ['uber'])) return 'uber';
    if (_hasAny(m, ['ola'])) return 'ola';
    if (_hasAny(m, ['rapido'])) return 'rapido';

    // If still long/noisy, keep first 2-3 words as stable key
    final parts = m.split(' ').where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return '';
    final take = parts.length >= 3 ? 3 : parts.length;
    return parts.take(take).join(' ');
  }

  bool _hasAny(String s, List<String> kws) {
    for (final k in kws) {
      final kk = k.toLowerCase().trim();
      if (kk.isEmpty) continue;
      if (s.contains(kk)) return true;
    }
    return false;
  }

  Future<void> learnCategoryForTxnUI({
    required TransactionRow txn,
    required String newCategory,
  }) async {
    final db = await _db.db;

    // 1) Update this txn category
    await db.update(
      'transactions',
      {'category': newCategory},
      where: 'id = ?',
      whereArgs: [txn.id],
    );

    // 2) Save rule merchantKey -> category (category learning)
    final mk = normalizeMerchantKey(txn.merchant);
    if (mk.isEmpty) return;

    await db.insert(
      'merchant_category_rules',
      {
        'merchantKey': mk,
        'category': newCategory,
        'updatedAtMillis': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<TransactionRow>> searchThisMonth({
    String query = '',
    String? type, // null | 'expense' | 'income'
    String? category, // null or 'Food' etc
    double? minAmount, // in rupees
    double? maxAmount, // in rupees
    bool excludeTransfers = true,
    int limit = 200,
    int offset = 0,
    String sort = 'latest', // 'latest' | 'amt_desc' | 'amt_asc'
  }) async {
    final now = DateTime.now();

    final monthStart = DateTime(now.year, now.month, 1);
    final nextMonthStart = DateTime(now.year, now.month + 1, 1);
    final monthEnd = nextMonthStart.subtract(const Duration(milliseconds: 1));

    // ✅ include last 3 days of previous month (your rule)
    final prevMonthEnd = monthStart.subtract(const Duration(milliseconds: 1));
    final shiftStart = prevMonthEnd.subtract(const Duration(days: 2));

    int? minPaise;
    int? maxPaise;

    if (minAmount != null) minPaise = (minAmount * 100).round();
    if (maxAmount != null) maxPaise = (maxAmount * 100).round();

    String orderBy;
    switch (sort) {
      case 'amt_desc':
        orderBy = 'amountPaise DESC, txnTimeMillis DESC';
        break;
      case 'amt_asc':
        orderBy = 'amountPaise ASC, txnTimeMillis DESC';
        break;
      case 'latest':
      default:
        orderBy = 'txnTimeMillis DESC';
    }

    return _db.searchEffectiveMonth(
      monthStartMs: monthStart.millisecondsSinceEpoch,
      monthEndMs: monthEnd.millisecondsSinceEpoch,
      shiftStartMs: shiftStart.millisecondsSinceEpoch,
      prevMonthEndMs: prevMonthEnd.millisecondsSinceEpoch,
      query: query,
      type: type,
      category: category,
      minPaise: minPaise,
      maxPaise: maxPaise,
      excludeTransfers: excludeTransfers,
      limit: limit,
      offset: offset,
      orderBy: orderBy,
    );
  }

  Future<TransactionRow?> getTxnById(String id) => _db.getById(id);


}
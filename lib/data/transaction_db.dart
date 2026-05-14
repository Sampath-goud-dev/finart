import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class TransactionRow {
  final String id;
  final int amountPaise;
  final String type; // income/expense
  final String? merchant;
  final int txnTimeMillis;
  final String category;
  final String source; // SMS
  final String? refId;
  final String uniqueKey;
  final String rawText;

  /// 0 = normal, 1 = transfer
  final int isTransfer;

  TransactionRow({
    required this.id,
    required this.amountPaise,
    required this.type,
    required this.merchant,
    required this.txnTimeMillis,
    required this.category,
    required this.source,
    required this.refId,
    required this.uniqueKey,
    required this.rawText,
    this.isTransfer = 0,
  });

  Map<String, Object?> toMap() => {
    'id': id,
    'amountPaise': amountPaise,
    'type': type,
    'merchant': merchant,
    'txnTimeMillis': txnTimeMillis,
    'category': category,
    'source': source,
    'refId': refId,
    'uniqueKey': uniqueKey,
    'rawText': rawText,
    'isTransfer': isTransfer,
  };

  static TransactionRow fromMap(Map<String, Object?> m) => TransactionRow(
    id: m['id'] as String,
    amountPaise: m['amountPaise'] as int,
    type: m['type'] as String,
    merchant: m['merchant'] as String?,
    txnTimeMillis: m['txnTimeMillis'] as int,
    category: m['category'] as String,
    source: m['source'] as String,
    refId: m['refId'] as String?,
    uniqueKey: m['uniqueKey'] as String,
    rawText: m['rawText'] as String,
    isTransfer: (m['isTransfer'] as int?) ?? 0,
  );
}

class TransactionDb {
  static final TransactionDb instance = TransactionDb._();
  TransactionDb._();

  Database? _db;

  static const _dbName = 'finart_sms.db';
  static const _dbVersion = 5; // ✅ bump to force migration

  Future<Database> get db async {
    final existing = _db;
    if (existing != null) return existing;

    final dir = await getDatabasesPath();
    final path = p.join(dir, _dbName);

    _db = await openDatabase(
      path,
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE transactions (
            id TEXT PRIMARY KEY,
            amountPaise INTEGER NOT NULL,
            type TEXT NOT NULL,
            merchant TEXT,
            txnTimeMillis INTEGER NOT NULL,
            category TEXT NOT NULL,
            source TEXT NOT NULL,
            refId TEXT,
            uniqueKey TEXT NOT NULL,
            rawText TEXT NOT NULL,
            isTransfer INTEGER NOT NULL DEFAULT 0
          );
        ''');

        await db.execute(
          'CREATE UNIQUE INDEX idx_transactions_uniqueKey ON transactions(uniqueKey);',
        );

        // allow same refId twice if type differs
        await db.execute(
          'CREATE UNIQUE INDEX idx_refId_type ON transactions(refId, type) WHERE refId IS NOT NULL;',
        );

        await db.execute(
          'CREATE INDEX idx_transactions_time ON transactions(txnTimeMillis);',
        );

        await db.execute(
          'CREATE INDEX idx_transactions_isTransfer ON transactions(isTransfer, txnTimeMillis);',
        );

        await db.execute('''
  CREATE TABLE IF NOT EXISTS merchant_category_rules (
    merchantKey TEXT PRIMARY KEY,
    category TEXT NOT NULL,
    updatedAtMillis INTEGER NOT NULL
  );
''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        // Ensure isTransfer exists
        if (oldVersion < 4) {
          await db.execute(
            'ALTER TABLE transactions ADD COLUMN isTransfer INTEGER NOT NULL DEFAULT 0;',
          );
        }

        // Ensure indexes exist
        await db.execute(
          'CREATE UNIQUE INDEX IF NOT EXISTS idx_transactions_uniqueKey ON transactions(uniqueKey);',
        );
        await db.execute(
          'CREATE UNIQUE INDEX IF NOT EXISTS idx_refId_type ON transactions(refId, type) WHERE refId IS NOT NULL;',
        );
        await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_transactions_time ON transactions(txnTimeMillis);',
        );
        await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_transactions_isTransfer ON transactions(isTransfer, txnTimeMillis);',
        );
        await db.execute('''
  CREATE TABLE IF NOT EXISTS merchant_category_rules (
    merchantKey TEXT PRIMARY KEY,
    category TEXT NOT NULL,
    updatedAtMillis INTEGER NOT NULL
  );
''');
      },
    );

    return _db!;
  }

  Future<bool> insertIgnore(TransactionRow row) async {
    final database = await db;
    try {
      await database.insert(
        'transactions',
        row.toMap(),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      return true;
    } on DatabaseException catch (e) {
      // ignore: avoid_print
      print('insertIgnore failed: $e | refId=${row.refId} type=${row.type} uniqueKey=${row.uniqueKey}');
      return false;
    }
  }

  // -------- Transfer utilities --------

  /// Mark BOTH income + expense rows (same refId+amount) as transfer
  /// ✅ IMPORTANT: do NOT overwrite category anymore.
  Future<int> markTransferByRefAmount({
    required String refId,
    required int amountPaise,
  }) async {
    final database = await db;
    return database.update(
      'transactions',
      {'isTransfer': 1},
      where: 'refId = ? AND amountPaise = ? AND type IN (?, ?)',
      whereArgs: [refId, amountPaise, 'income', 'expense'],
    );
  }

  /// Unmark transfer for same refId+amount
  Future<int> unmarkTransferByRefAmount({
    required String refId,
    required int amountPaise,
  }) async {
    final database = await db;
    return database.update(
      'transactions',
      {'isTransfer': 0},
      where: 'refId = ? AND amountPaise = ?',
      whereArgs: [refId, amountPaise],
    );
  }

  /// Get all rows for a given refId+amount (income/expense)
  Future<List<TransactionRow>> byRefAmount(String refId, int amountPaise) async {
    final database = await db;
    final rows = await database.query(
      'transactions',
      where: 'refId = ? AND amountPaise = ? AND type IN (?, ?)',
      whereArgs: [refId, amountPaise, 'income', 'expense'],
      orderBy: 'txnTimeMillis ASC',
    );
    return rows.map(TransactionRow.fromMap).toList();
  }

  /// Find amounts where BOTH income and expense exist for same refId
  Future<List<Map<String, Object?>>> transferCandidateAmounts(String refId) async {
    final database = await db;
    return database.rawQuery('''
      SELECT amountPaise
      FROM transactions
      WHERE refId = ?
      GROUP BY amountPaise
      HAVING
        SUM(CASE WHEN type='income' THEN 1 ELSE 0 END) > 0
        AND
        SUM(CASE WHEN type='expense' THEN 1 ELSE 0 END) > 0
    ''', [refId]);
  }

  /// One-time cleanup for old wrongly set category='Transfer'
  /// Sets them back to Bills and unmarks transfer.
  Future<int> cleanupWrongTransferCategoryTelecom() async {
    final database = await db;
    return database.update(
      'transactions',
      {'category': 'Bills', 'isTransfer': 0},
      where: '''
        category = 'Transfer' AND (
          LOWER(COALESCE(rawText,'')) LIKE ? OR
          LOWER(COALESCE(rawText,'')) LIKE ? OR
          LOWER(COALESCE(rawText,'')) LIKE ? OR
          LOWER(COALESCE(rawText,'')) LIKE ? OR
          LOWER(COALESCE(rawText,'')) LIKE ? OR
          LOWER(COALESCE(rawText,'')) LIKE ? OR
          LOWER(COALESCE(rawText,'')) LIKE ? OR
          LOWER(COALESCE(rawText,'')) LIKE ?
        )
      ''',
      whereArgs: [
        '%vodafone%',
        '%idea%',
        '%vodafone idea%',
        '%airtel%',
        '%jio%',
        '%bsnl%',
        '%recharge%',
        '%bill%',
      ],
    );
  }

  // -------- Queries --------

  Future<List<TransactionRow>> latest({int limit = 200}) async {
    final database = await db;
    final rows = await database.query(
      'transactions',
      orderBy: 'txnTimeMillis DESC',
      limit: limit,
    );
    return rows.map(TransactionRow.fromMap).toList();
  }

  Future<List<TransactionRow>> latestFiltered({String? type}) async {
    final database = await db;
    final rows = await database.query(
      'transactions',
      where: type == null ? null : 'type = ?',
      whereArgs: type == null ? null : [type],
      orderBy: 'txnTimeMillis DESC',
    );
    return rows.map(TransactionRow.fromMap).toList();
  }

  Future<List<TransactionRow>> byRangeFiltered({
    required int fromMs,
    required int toMs,
    String? type,
    bool excludeTransfers = false,
  }) async {
    final database = await db;

    final where = StringBuffer('txnTimeMillis BETWEEN ? AND ?');
    final args = <Object?>[fromMs, toMs];

    if (type != null) {
      where.write(' AND type = ?');
      args.add(type);
    }
    if (excludeTransfers) {
      where.write(' AND isTransfer = 0');
    }

    final rows = await database.query(
      'transactions',
      where: where.toString(),
      whereArgs: args,
      orderBy: 'txnTimeMillis DESC',
    );

    return rows.map(TransactionRow.fromMap).toList();
  }

  Future<List<Map<String, Object?>>> categoryTotalsForRange(
      int fromMs,
      int toMs, {
        String type = 'expense',
        bool excludeTransfers = false,
      }) async {
    final database = await db;
    final extra = excludeTransfers ? ' AND isTransfer = 0' : '';
    return database.rawQuery('''
      SELECT category, SUM(amountPaise) AS total
      FROM transactions
      WHERE txnTimeMillis BETWEEN ? AND ? AND type = ? $extra
      GROUP BY category
      ORDER BY total DESC
    ''', [fromMs, toMs, type]);
  }

  Future<void> upsertMerchantRule({
    required String merchantKey,
    required String category,
  }) async {
    final database = await db;
    await database.insert(
      'merchant_category_rules',
      {
        'merchantKey': merchantKey,
        'category': category,
        'updatedAtMillis': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> getMerchantRule(String merchantKey) async {
    final database = await db;
    final rows = await database.query(
      'merchant_category_rules',
      columns: ['category'],
      where: 'merchantKey = ?',
      whereArgs: [merchantKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['category'] as String?;
  }

  Future<List<TransactionRow>> searchEffectiveMonth({
    required int monthStartMs,
    required int monthEndMs,
    required int shiftStartMs,
    required int prevMonthEndMs,
    String query = '',
    String? type, // 'expense' | 'income' | null
    String? category,
    int? minPaise,
    int? maxPaise,
    bool excludeTransfers = true,
    int limit = 200,
    int offset = 0,
    String orderBy = 'txnTimeMillis DESC',
  }) async {
    final database = await db;

    final where = StringBuffer(
      '((txnTimeMillis BETWEEN ? AND ?) OR (txnTimeMillis BETWEEN ? AND ?))',
    );
    final args = <Object?>[
      monthStartMs,
      monthEndMs,
      shiftStartMs,
      prevMonthEndMs,
    ];

    if (excludeTransfers) {
      where.write(' AND isTransfer = 0');
    }

    if (type != null) {
      where.write(' AND type = ?');
      args.add(type);
    }

    if (category != null && category.isNotEmpty && category != 'All') {
      where.write(' AND category = ?');
      args.add(category);
    }

    final q = query.trim().toLowerCase();
    if (q.isNotEmpty) {
      // search merchant + category + rawText
      where.write(
        " AND (LOWER(COALESCE(merchant,'')) LIKE ? OR LOWER(category) LIKE ? OR LOWER(rawText) LIKE ?)",
      );
      args.add('%$q%');
      args.add('%$q%');
      args.add('%$q%');
    }

    if (minPaise != null) {
      where.write(' AND amountPaise >= ?');
      args.add(minPaise);
    }

    if (maxPaise != null) {
      where.write(' AND amountPaise <= ?');
      args.add(maxPaise);
    }

    final rows = await database.query(
      'transactions',
      where: where.toString(),
      whereArgs: args,
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );

    return rows.map(TransactionRow.fromMap).toList();
  }

  Future<TransactionRow?> getById(String id) async {
    final database = await db;
    final rows = await database.query(
      'transactions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return TransactionRow.fromMap(rows.first);
  }
}
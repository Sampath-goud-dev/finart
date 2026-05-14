import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';

import '../../data/transaction_db.dart';
import '../../data/transaction_repo.dart';
import '../search/search_page.dart';
import '../transactions/transaction_details_page.dart';

class DashboardTab extends StatefulWidget {
  final ValueNotifier<int> tabIndex; // AppShell: Home=0, Dashboard=1, More=2
  const DashboardTab({super.key, required this.tabIndex});

  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab>
    with SingleTickerProviderStateMixin {
  late final TransactionRepo repo;
  late final TabController _tab;

  // Carousel (smooth)
  final PageController _page = PageController();
  final ValueNotifier<int> _pageIndex = ValueNotifier<int>(0);

  bool _loading = true;

  int _income = 0;
  int _expense = 0;

  // present month expense categories: [{category, total}]
  List<Map<String, Object?>> _catTotals = const [];

  // present month list for selected tab
  List<TransactionRow> _list = const [];

  @override
  void initState() {
    super.initState();
    repo = TransactionRepo(TransactionDb.instance);

    _tab = TabController(length: 3, vsync: this);
    _tab.addListener(() {
      if (_tab.indexIsChanging) return;
      _loadListForTab();
    });

    widget.tabIndex.addListener(_onTabChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.tabIndex.value == 1) _loadAll();
    });
  }

  @override
  void dispose() {
    widget.tabIndex.removeListener(_onTabChanged);
    _tab.dispose();
    _page.dispose();
    _pageIndex.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (widget.tabIndex.value == 1) {
      _loadAll(); // refresh when dashboard opens
    }
  }

  Future<void> _loadAll() async {
    if (!mounted) return;
    setState(() => _loading = true);

    final cash = await repo.cashflowForThisMonth();
    final cats = await repo.expenseCategoryTotalsThisMonth();

    if (!mounted) return;
    setState(() {
      _income = cash['income'] ?? 0;
      _expense = cash['expense'] ?? 0;
      _catTotals = cats;
      _loading = false;
    });

    await _loadListForTab();
  }

  Future<void> _loadListForTab() async {
    final idx = _tab.index;
    final type = (idx == 0) ? null : (idx == 1 ? 'expense' : 'income');

    // ✅ present month only
    final rows = await repo.thisMonthFiltered(
      type: type,
      excludeTransfers: true,
    );

    if (!mounted) return;
    setState(() => _list = rows);
  }

  String _money(int paise) {
    final rupees = paise / 100.0;
    return NumberFormat.currency(locale: 'en_IN', symbol: '₹').format(rupees);
  }

  @override
  Widget build(BuildContext context) {
    final monthName = DateFormat('MMMM yyyy').format(DateTime.now());

    final total = max(1, _income + _expense);
    final incomePct = _income / total;
    final expensePct = _expense / total;

    final holeColor = Theme.of(context).colorScheme.surface;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          IconButton(
            icon: const Icon(Icons.search),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => SearchPage(repo: repo)),
              );
            },
          ),
          IconButton(onPressed: _loadAll, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : CustomScrollView(
        slivers: [
          // Month title
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            sliver: SliverToBoxAdapter(
              child: Text(
                monthName,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),

          // Charts carousel card (enhanced header + spacing)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.pie_chart_outline),
                          const SizedBox(width: 8),
                          Text(
                            'Insights',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      SizedBox(
                        height: 370,
                        child: PageView(
                          controller: _page,
                          onPageChanged: (i) => _pageIndex.value = i,
                          children: [
                            // Page 1
                            Column(
                              crossAxisAlignment:
                              CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Income vs Expense',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleSmall
                                      ?.copyWith(
                                      fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 12),
                                Center(
                                  child: SizedBox(
                                    width: 230,
                                    height: 230,
                                    child: RepaintBoundary(
                                      child: CustomPaint(
                                        painter: _TwoSlicePiePainter(
                                          aFraction: expensePct,
                                          bFraction: incomePct,
                                          aColor: Colors.redAccent,
                                          bColor: Colors.green,
                                          holeColor: holeColor,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                _legendRow(
                                    'Expense', _money(_expense), Colors.redAccent),
                                const SizedBox(height: 6),
                                _legendRow(
                                    'Income', _money(_income), Colors.green),
                              ],
                            ),

                            // Page 2 (scroll legend to avoid overflow)
                            Column(
                              crossAxisAlignment:
                              CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Expense by Category',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleSmall
                                      ?.copyWith(
                                      fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 12),
                                Center(
                                  child: SizedBox(
                                    width: 230,
                                    height: 230,
                                    child: RepaintBoundary(
                                      child: CustomPaint(
                                        painter: _MultiSlicePiePainter(
                                          slices: _catTotals
                                              .map((e) => _Slice(
                                            label: (e['category']
                                            as String?) ??
                                                'Others',
                                            value: (e['total']
                                            as int?) ??
                                                0,
                                          ))
                                              .where((s) => s.value > 0)
                                              .take(8)
                                              .toList(),
                                          holeColor: holeColor,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                Expanded(
                                  child: _catTotals.isEmpty
                                      ? const Center(
                                    child: Text(
                                        'No expense categories yet.'),
                                  )
                                      : ListView.separated(
                                    itemCount: _catTotals.length,
                                    separatorBuilder: (_, __) =>
                                    const SizedBox(height: 6),
                                    itemBuilder: (context, i) {
                                      final e = _catTotals[i];
                                      final label =
                                          (e['category'] as String?) ??
                                              'Others';
                                      final total =
                                          (e['total'] as int?) ?? 0;
                                      return _legendRow(
                                          label, _money(total), null);
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 10),

                      // Dots
                      ValueListenableBuilder<int>(
                        valueListenable: _pageIndex,
                        builder: (context, idx, _) {
                          return Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(2, (i) {
                              final active = i == idx;
                              return AnimatedContainer(
                                duration:
                                const Duration(milliseconds: 180),
                                margin: const EdgeInsets.symmetric(
                                    horizontal: 4),
                                width: active ? 18 : 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: active
                                      ? Theme.of(context)
                                      .colorScheme
                                      .primary
                                      : Theme.of(context)
                                      .colorScheme
                                      .onSurface
                                      .withOpacity(0.3),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                              );
                            }),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Tabs header (enhanced spacing)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Card(
                child: Column(
                  children: [
                    TabBar(
                      controller: _tab,
                      tabs: const [
                        Tab(text: 'All'),
                        Tab(text: 'Expenses'),
                        Tab(text: 'Income'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Transactions list (fast + clean)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: _list.isEmpty
                ? const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(top: 20),
                child: Center(
                  child:
                  Text('No transactions found for this month.'),
                ),
              ),
            )
                : SliverList.separated(
              itemCount: _list.length,
              separatorBuilder: (_, __) =>
              const SizedBox(height: 10),
              itemBuilder: (context, i) =>
                  _txnCard(context, _list[i]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _legendRow(String label, String value, Color? c) {
    return Row(
      children: [
        if (c != null)
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          )
        else
          const SizedBox(width: 12, height: 12),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label,
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        Text(value),
      ],
    );
  }

  Widget _txnCard(BuildContext context, TransactionRow t) {
    final dt = DateTime.fromMillisecondsSinceEpoch(t.txnTimeMillis);
    final dateStr = DateFormat('dd MMM, hh:mm a').format(dt);

    final isIncome = t.type == 'income';
    final scheme = Theme.of(context).colorScheme;

    final sign = isIncome ? '+' : '-';
    final amount = '$sign ${_money(t.amountPaise)}';

    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TransactionDetailsPage(txnId: t.id, repo: repo),
            ),
          );
          await _loadAll();
        },
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: (isIncome ? scheme.primary : scheme.error).withOpacity(0.12),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            isIncome ? Icons.call_received_rounded : Icons.call_made_rounded,
            color: isIncome ? scheme.primary : scheme.error,
          ),
        ),
        title: Text(
          t.merchant ?? 'Unknown',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('${t.category} • $dateStr'),
        ),
        trailing: Text(
          amount,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: isIncome ? scheme.primary : scheme.error,
          ),
        ),
      ),
    );
  }


  Future<bool?> _openCategoryPicker(TransactionRow txn) {
    const categories = <String>[
      'Food',
      'Groceries',
      'Home & Kitchen',
      'Shopping',
      'Bills',
      'Travel',
      'Fuel',
      'EMI/Loan',
      'Rent',
      'Insurance',
      'Health',
      'Education',
      'Entertainment',
      'Income',
      'Salary',
      'Refund',
      'Others',
    ];

    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final surface = Theme.of(sheetContext).colorScheme.surface;

        return SafeArea(
          top: true,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(12),
                children: [
                  // drag handle
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      margin: const EdgeInsets.only(top: 6, bottom: 10),
                      decoration: BoxDecoration(
                        color: Theme.of(sheetContext)
                            .colorScheme
                            .onSurface
                            .withOpacity(0.25),
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                  ),

                  ListTile(
                    title: const Text(
                      'Change Category',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(txn.merchant ?? 'Unknown'),
                  ),
                  const Divider(height: 1),

                  ...categories.map((c) {
                    final selected = c == txn.category;
                    return ListTile(
                      title: Text(c),
                      trailing: selected ? const Icon(Icons.check) : null,
                      onTap: () async {
                        await _applyCategoryChange(txn, c);
                        if (mounted) Navigator.pop(context, true);
                      },
                    );
                  }),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _applyCategoryChange(TransactionRow txn, String newCategory) async {
    final db = await TransactionDb.instance.db;

    // 1) Update this transaction category
    await db.update(
      'transactions',
      {'category': newCategory},
      where: 'id = ?',
      whereArgs: [txn.id],
    );

    // 2) Save merchant rule for future auto category
    final mk = repo.normalizeMerchantKey(txn.merchant);
    if (mk.isNotEmpty) {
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

    // 3) Optional: apply same category to all same-merchant txns in current month
    // (makes UI instantly consistent)
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1).millisecondsSinceEpoch;
    final monthEnd = DateTime(now.year, now.month + 1, 1)
        .subtract(const Duration(milliseconds: 1))
        .millisecondsSinceEpoch;

    await db.update(
      'transactions',
      {'category': newCategory},
      where: 'txnTimeMillis BETWEEN ? AND ? AND merchant IS NOT NULL AND LOWER(merchant) LIKE ?',
      whereArgs: [monthStart, monthEnd, '%${(txn.merchant ?? '').toLowerCase()}%'],
    );
  }
}

// --------- Pie painters ---------

class _TwoSlicePiePainter extends CustomPainter {
  _TwoSlicePiePainter({
    required this.aFraction,
    required this.bFraction,
    required this.aColor,
    required this.bColor,
    required this.holeColor,
  });

  final double aFraction;
  final double bFraction;
  final Color aColor;
  final Color bColor;
  final Color holeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = min(size.width, size.height) / 2;
    final paint = Paint()..style = PaintingStyle.fill;

    double start = -pi / 2;

    paint.color = aColor;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      start,
      2 * pi * aFraction,
      true,
      paint,
    );
    start += 2 * pi * aFraction;

    paint.color = bColor;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      start,
      2 * pi * bFraction,
      true,
      paint,
    );

    paint.color = holeColor;
    canvas.drawCircle(center, radius * 0.55, paint);
  }

  @override
  bool shouldRepaint(covariant _TwoSlicePiePainter oldDelegate) => true;
}

class _Slice {
  _Slice({required this.label, required this.value});
  final String label;
  final int value;
}

class _MultiSlicePiePainter extends CustomPainter {
  _MultiSlicePiePainter({required this.slices, required this.holeColor});

  final List<_Slice> slices;
  final Color holeColor;

  @override
  void paint(Canvas canvas, Size size) {
    final total = slices.fold<int>(0, (p, s) => p + s.value);
    if (total <= 0) return;

    final center = size.center(Offset.zero);
    final radius = min(size.width, size.height) / 2;
    final paint = Paint()..style = PaintingStyle.fill;

    final colors = [
      Colors.redAccent,
      Colors.orange,
      Colors.amber,
      Colors.green,
      Colors.blue,
      Colors.purple,
      Colors.teal,
      Colors.pinkAccent,
    ];

    double start = -pi / 2;
    for (int i = 0; i < slices.length; i++) {
      final frac = slices[i].value / total;
      paint.color = colors[i % colors.length];
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        2 * pi * frac,
        true,
        paint,
      );
      start += 2 * pi * frac;
    }

    paint.color = holeColor;
    canvas.drawCircle(center, radius * 0.55, paint);
  }

  @override
  bool shouldRepaint(covariant _MultiSlicePiePainter oldDelegate) => true;
}
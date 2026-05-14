import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/dedup/dedup_engine.dart';
import '../../core/money_parser/parser.dart';
import '../../data/transaction_db.dart';
import '../../data/transaction_repo.dart';
import '../ingest/sms_ingestor.dart';
import '../transactions/transaction_details_page.dart';

class HomeTab extends StatefulWidget {
  final ValueNotifier<int> tabIndex;

  const HomeTab({super.key, required this.tabIndex});

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  late final TransactionRepo repo;
  late final SmsIngestor ingestor;

  bool _loading = true;
  bool _didInitialImport = false;

  int _income = 0;
  int _expense = 0;
  List<TransactionRow> _txns = const [];

  @override
  void initState() {
    super.initState();

    repo = TransactionRepo(TransactionDb.instance);
    ingestor = SmsIngestor(
      repo: repo,
      parser: MoneyParser(),
      dedup: DedupEngine(),
    );

    widget.tabIndex.addListener(_onTabChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.tabIndex.value == 0) {
        _onHomeSelected();
      }
    });
  }

  @override
  void dispose() {
    widget.tabIndex.removeListener(_onTabChanged);
    super.dispose();
  }

  void _onTabChanged() {
    if (widget.tabIndex.value == 0) {
      _onHomeSelected();
    }
  }

  Future<void> _onHomeSelected() async {
    if (!mounted) return;
    setState(() => _loading = true);

    final ok = await ingestor.ensurePermissions();

    if (ok) {
      if (!_didInitialImport) {
        await ingestor.importInbox(limit: 800);
        _didInitialImport = true;
      }
      ingestor.startListening();
    }

    await _refreshOnly();
  }

  Future<void> _refreshOnly() async {
    final cash = await repo.cashflowForThisMonth();
    final txns = await repo.thisEffectiveMonthLatest(limit: 5);

    if (!mounted) return;
    setState(() {
      _income = cash['income'] ?? 0;
      _expense = cash['expense'] ?? 0;
      _txns = txns;
      _loading = false;
    });
  }

  String _money(int paise) {
    final rupees = paise / 100.0;
    return NumberFormat.currency(locale: 'en_IN', symbol: '₹').format(rupees);
  }

  @override
  Widget build(BuildContext context) {
    final monthName = DateFormat('MMMM yyyy').format(DateTime.now());

    return Scaffold(
      appBar: AppBar(
        title: const Text('Home'),
        actions: [
          IconButton(
            onPressed: _onHomeSelected,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
        onRefresh: () async => _onHomeSelected(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              monthName,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 16),

            // ✅ Horizontal Summary Boxes
            Row(
              children: [
                Expanded(
                  child: _horizontalMetricBox(
                    label: 'Income',
                    value: _money(_income),
                    icon: Icons.call_received_rounded,
                    isPositive: true,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: _horizontalMetricBox(
                    label: 'Expense',
                    value: _money(_expense),
                    icon: Icons.call_made_rounded,
                    isPositive: false,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 24),

            Row(
              children: [
                const Icon(Icons.receipt_long),
                const SizedBox(width: 8),
                Text(
                  'Latest transactions',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            if (_txns.isEmpty)
              const Text('No transactions found.')
            else
              ..._txns.map(
                    (t) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _txnCard(context, t),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ✅ Horizontal Metric Box
  Widget _horizontalMetricBox({
    required String label,
    required String value,
    required IconData icon,
    required bool isPositive,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final fg = isPositive ? scheme.primary : scheme.error;
    final bg = fg.withOpacity(0.10);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: fg.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: fg, size: 18),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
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
        contentPadding:
        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TransactionDetailsPage(txnId: t.id, repo: repo),
            ),
          );
          await _refreshOnly(); // refresh after coming back
        },
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: (isIncome ? scheme.primary : scheme.error)
                .withOpacity(0.12),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            isIncome
                ? Icons.call_received_rounded
                : Icons.call_made_rounded,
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
      'Shopping',
      'Bills',
      'Travel',
      'Fuel',
      'EMI/Loan',
      'Rent',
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
                  // ✅ drag handle (nice UX + spacing from status bar)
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
                        await repo.learnCategoryForTxnUI(
                          txn: txn,
                          newCategory: c,
                        );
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
}
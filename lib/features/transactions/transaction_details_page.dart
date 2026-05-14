import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/transaction_repo.dart';
import '../../data/transaction_db.dart';

class TransactionDetailsPage extends StatefulWidget {
  const TransactionDetailsPage({
    super.key,
    required this.txnId,
    required this.repo,
  });

  final String txnId;
  final TransactionRepo repo;

  @override
  State<TransactionDetailsPage> createState() => _TransactionDetailsPageState();
}

class _TransactionDetailsPageState extends State<TransactionDetailsPage> {
  bool _loading = true;
  TransactionRow? _txn;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final t = await widget.repo.getTxnById(widget.txnId);
    if (!mounted) return;
    setState(() {
      _txn = t;
      _loading = false;
    });
  }

  String _money(int paise) {
    final rupees = paise / 100.0;
    return NumberFormat.currency(locale: 'en_IN', symbol: '₹').format(rupees);
  }

  Future<void> _changeCategory(TransactionRow txn) async {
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

    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final surface = Theme.of(sheetContext).colorScheme.surface;
        return SafeArea(
          top: true,
          child: Container(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(12),
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    margin: const EdgeInsets.only(top: 6, bottom: 10),
                    decoration: BoxDecoration(
                      color: Theme.of(sheetContext).colorScheme.onSurface.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
                const ListTile(
                  title: Text('Change Category', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
                const Divider(height: 1),
                ...categories.map((c) {
                  final selected = c == txn.category;
                  return ListTile(
                    title: Text(c),
                    trailing: selected ? const Icon(Icons.check) : null,
                    onTap: () => Navigator.pop(sheetContext, c),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );

    if (selected == null) return;

    await widget.repo.learnCategoryForTxnUI(txn: txn, newCategory: selected);
    await _load(); // ✅ reload updated txn
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final txn = _txn;
    if (txn == null) {
      return const Scaffold(body: Center(child: Text('Transaction not found')));
    }

    final dt = DateTime.fromMillisecondsSinceEpoch(txn.txnTimeMillis);
    final dateStr = DateFormat('dd MMM yyyy, hh:mm a').format(dt);

    final isIncome = txn.type == 'income';
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Transaction Details'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SizedBox(height: 8),
          Center(
            child: Text(
              _money(txn.amountPaise),
              style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              isIncome ? 'Income' : 'Expense',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: isIncome ? scheme.primary : scheme.error,
              ),
            ),
          ),
          const SizedBox(height: 20),

          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  _row('Merchant', txn.merchant ?? 'Unknown'),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Expanded(child: Text('Category', style: TextStyle(fontWeight: FontWeight.w700))),
                      Expanded(
                        child: Text(txn.category, textAlign: TextAlign.right),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () => _changeCategory(txn),
                        child: const Text('Edit'),
                      ),
                    ],
                  ),
                  _row('Date', dateStr),
                  if ((txn.refId ?? '').isNotEmpty) _row('Ref ID', txn.refId!),
                  _row('Source', txn.source),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),
          const Text('Raw SMS', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(txn.rawText),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String k, String v) {
    return Row(
      children: [
        Expanded(child: Text(k, style: const TextStyle(fontWeight: FontWeight.w700))),
        const SizedBox(width: 10),
        Expanded(child: Text(v, textAlign: TextAlign.right)),
      ],
    );
  }
}
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/transaction_repo.dart';
import '../../data/transaction_db.dart';
import '../transactions/transaction_details_page.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.repo});

  final TransactionRepo repo;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _q = TextEditingController();
  final _min = TextEditingController();
  final _max = TextEditingController();

  String? _type; // null/all | expense | income
  String _category = 'All';
  bool _excludeTransfers = true;

  // ✅ sorting
  String _sort = 'latest'; // latest | amt_desc | amt_asc

  bool _loading = true;
  List<TransactionRow> _rows = const [];

  Timer? _debounce;

  final _categories = const <String>[
    'All',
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

  @override
  void initState() {
    super.initState();
    _runSearch();
    _q.addListener(_onChanged);
    _min.addListener(_onChanged);
    _max.addListener(_onChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _onChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _runSearch);
  }

  double? _toDouble(String s) {
    final v = s.trim();
    if (v.isEmpty) return null;
    return double.tryParse(v);
  }

  Future<void> _runSearch() async {
    setState(() => _loading = true);

    final rows = await widget.repo.searchThisMonth(
      query: _q.text,
      type: _type,
      category: _category == 'All' ? null : _category,
      minAmount: _toDouble(_min.text),
      maxAmount: _toDouble(_max.text),
      excludeTransfers: _excludeTransfers,
      sort: _sort, // ✅ sorting
      limit: 300,
    );

    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  String _money(int paise) {
    final rupees = paise / 100.0;
    return NumberFormat.currency(locale: 'en_IN', symbol: '₹').format(rupees);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Search'),
        actions: [
          IconButton(
            icon: const Icon(Icons.clear_all),
            onPressed: () {
              _q.clear();
              _min.clear();
              _max.clear();
              setState(() {
                _type = null;
                _category = 'All';
                _excludeTransfers = true;
                _sort = 'latest';
              });
              _runSearch();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // Filters
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              children: [
                TextField(
                  controller: _q,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search merchant / category / raw SMS…',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _min,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          hintText: 'Min ₹',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _max,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          hintText: 'Max ₹',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                Row(
                  children: [
                    ChoiceChip(
                      label: const Text('All'),
                      selected: _type == null,
                      onSelected: (_) {
                        setState(() => _type = null);
                        _runSearch();
                      },
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Expenses'),
                      selected: _type == 'expense',
                      onSelected: (_) {
                        setState(() => _type = 'expense');
                        _runSearch();
                      },
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Income'),
                      selected: _type == 'income',
                      onSelected: (_) {
                        setState(() => _type = 'income');
                        _runSearch();
                      },
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                DropdownButtonFormField<String>(
                  value: _sort,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'Sort',
                  ),
                  items: const [
                    DropdownMenuItem(value: 'latest', child: Text('Latest')),
                    DropdownMenuItem(value: 'amt_desc', child: Text('Amount: High → Low')),
                    DropdownMenuItem(value: 'amt_asc', child: Text('Amount: Low → High')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _sort = v);
                    _runSearch();
                  },
                ),

                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: DropdownButtonFormField<String>(
                        value: _category,
                        isExpanded: true,
                        items: _categories
                            .map((c) => DropdownMenuItem(
                          value: c,
                          child: Text(
                            c,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ))
                            .toList(),
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => _category = v);
                          _runSearch();
                        },
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          labelText: 'Category',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: FilterChip(
                        label: const Text('Exclude transfers'),
                        selected: _excludeTransfers,
                        onSelected: (v) {
                          setState(() => _excludeTransfers = v);
                          _runSearch();
                        },
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 8),

                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${_rows.length} results',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 1),

          // Results
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _rows.isEmpty
                ? const Center(child: Text('No results'))
                : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final t = _rows[i];
                final dt = DateTime.fromMillisecondsSinceEpoch(t.txnTimeMillis);
                final dateStr = DateFormat('dd MMM, hh:mm a').format(dt);
                final isIncome = t.type == 'income';
                final sign = isIncome ? '+' : '-';

                return Card(
                  child: ListTile(
                    title: Text(
                      t.merchant ?? 'Unknown',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text('${t.category} • $dateStr'),
                    trailing: Text('$sign ${_money(t.amountPaise)}'),
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => TransactionDetailsPage(
                            txnId: t.id,
                            repo: widget.repo,
                          ),
                        ),
                      );
                      _runSearch();
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
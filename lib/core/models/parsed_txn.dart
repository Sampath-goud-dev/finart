enum TxnType { income, expense }

class ParsedTxn {
  final int amountPaise;
  final TxnType type;
  final String? merchant;
  final String? refId;
  final int txnTimeMillis;
  final String category;
  final String rawText;
  final String source; // SMS

  ParsedTxn({
    required this.amountPaise,
    required this.type,
    required this.merchant,
    required this.refId,
    required this.txnTimeMillis,
    required this.category,
    required this.rawText,
    this.source = 'SMS',
  });
}

import '../models/parsed_txn.dart';
import '../utils/hash.dart';

class DedupEngine {
  String buildUniqueKey(ParsedTxn txn) {
    final ref = (txn.refId ?? '').trim();
    if (ref.isNotEmpty) {
      return sha256Hex('ref|${txn.type.name}|$ref');
    }

    final minuteBucket = txn.txnTimeMillis ~/ 60000;
    final merchant = (txn.merchant ?? 'unknown')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final raw =
        '${txn.amountPaise}|${txn.type.name}|${merchant.substring(0, merchant.length.clamp(0, 40))}|$minuteBucket';
    return sha256Hex(raw);
  }
}
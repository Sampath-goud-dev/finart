import 'package:permission_handler/permission_handler.dart';
import 'package:telephony/telephony.dart';

import '../../core/dedup/dedup_engine.dart';
import '../../core/money_parser/parser.dart';
import '../../data/transaction_repo.dart';

final Telephony _telephony = Telephony.instance;

class SmsIngestor {
  SmsIngestor({
    required this.repo,
    required this.parser,
    required this.dedup,
  });

  final TransactionRepo repo;
  final MoneyParser parser;
  final DedupEngine dedup;

  Future<bool> ensurePermissions() async {
    final status = await Permission.sms.request();
    return status.isGranted;
  }

  /// Import latest SMS from inbox (best-effort).
  Future<int> importInbox({int limit = 1000}) async {
    final hasPerm = await ensurePermissions();
    if (!hasPerm) return 0;

    final messages = await _telephony.getInboxSms(
      columns: [SmsColumn.ADDRESS, SmsColumn.BODY, SmsColumn.DATE],
      sortOrder: [OrderBy(SmsColumn.DATE, sort: Sort.DESC)],
    );

    int imported = 0;
    for (final m in messages.take(limit)) {
      final body = m.body ?? '';
      if (body.trim().isEmpty) continue;

      if (!parser.looksLikeTransaction(body)) continue;

      final parsed = parser.parse(body, fallbackTimeMs: m.date);
      if (parsed == null) continue;

      final key = dedup.buildUniqueKey(parsed);
      final inserted = await repo.insertIfNew(parsed, key);
      if (inserted) imported++;
    }
    return imported;
  }

  /// Start listening for incoming SMS (background depends on device/OEM).
  void startListening() {
    _telephony.listenIncomingSms(
      onNewMessage: (SmsMessage msg) async {
        final body = msg.body ?? '';
        if (body.trim().isEmpty) return;
        if (!parser.looksLikeTransaction(body)) return;

        final parsed = parser.parse(body, fallbackTimeMs: msg.date);
        if (parsed == null) return;

        final key = dedup.buildUniqueKey(parsed);
        await repo.insertIfNew(parsed, key);
      },
      listenInBackground: false,
    );
  }
}

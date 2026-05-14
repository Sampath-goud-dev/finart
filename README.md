# FinArt-style SMS Expense Tracker (Flutter MVP)

This is a starter Flutter project that demonstrates:
- Reading incoming SMS (live) using `telephony`
- Optional inbox import (reads last N SMS)
- Parsing common transaction SMS patterns (India-focused)
- Deduplication to prevent double-counting
- Local persistence with `sqflite`
- Simple UI: permissions + dashboard + transactions list

## Important (Google Play policy)
Using `READ_SMS` / `RECEIVE_SMS` is restricted on Google Play for many apps. If you plan a public Play Store release, consider a Play-safe build flavor using Notification access + CSV import instead.

## Setup
1) Create a Flutter project (if you didn't already) and replace its `lib/` and `android/` folders with this repo content **OR** just unzip this and run:
```bash
flutter pub get
flutter run
```

2) On Android, grant SMS permission when prompted.

## Notes
- SMS ingestion works best when banks/UPI apps send transaction alerts as SMS.
- Dedup uses: refId (UPI Ref/UTR/Txn) if present; otherwise a hash key based on amount + minute bucket + merchant + type.
- Parsing is heuristic: improve `lib/core/money_parser/parser.dart` with more patterns.

## Files to customize
- `lib/core/money_parser/parser.dart` : parsing rules
- `lib/data/transaction_db.dart` : schema & queries
- `lib/features/ingest/sms_ingestor.dart` : inbox import + live listener


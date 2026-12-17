import 'package:sqflite/sqflite.dart';

import 'visit.dart';

class FakeApi {
  FakeApi(
    this.db, {
    this.offline = false,
    this.delay = const Duration(milliseconds: 450),
  });

  final Database db;
  final Duration delay;
  bool offline;

  Future<void> send(Visit visit) async {
    if (delay != Duration.zero) await Future<void>.delayed(delay);
    if (offline) throw const OfflineException();

    // Commit acceptance separately so a crash before local acknowledgement
    // exercises the same idempotency boundary as a lost reply.
    await db.insert('receipts', {
      'id': visit.id,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }
}

class OfflineException implements Exception {
  const OfflineException();
}

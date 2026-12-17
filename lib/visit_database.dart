import 'package:sqflite/sqflite.dart';

import 'visit.dart';

class VisitDatabase {
  VisitDatabase._(this.db);
  final Database db;

  static Future<VisitDatabase> open({String? path}) async {
    final db = await openDatabase(
      path ?? '${await getDatabasesPath()}/visits.db',
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE visits (
            id TEXT PRIMARY KEY NOT NULL,
            shopName TEXT NOT NULL,
            outcome TEXT NOT NULL,
            note TEXT NOT NULL,
            createdAt INTEGER NOT NULL,
            syncedAt INTEGER,
            attempts INTEGER NOT NULL,
            lastError TEXT
          )
        ''');
        await db.execute(
          'CREATE TABLE receipts (id TEXT PRIMARY KEY NOT NULL)',
        );
        await db.execute('CREATE TABLE settings (offline INTEGER NOT NULL)');
        await db.insert('settings', {'offline': 0});
      },
    );
    return VisitDatabase._(db);
  }

  Future<void> insert(Visit visit) async {
    await db.insert('visits', visit.toRow());
  }

  Future<List<Visit>> pending() async {
    final rows = await db.query(
      'visits',
      where: 'syncedAt IS NULL',
      orderBy: 'createdAt',
    );
    return rows.map(Visit.fromRow).toList();
  }

  Future<({List<Visit> today, int pending, int earlier})> summary(
    DateTime now,
  ) async {
    final local = now.toLocal();
    final start = DateTime(local.year, local.month, local.day);
    // A local calendar day can be shorter or longer than 24 hours.
    final end = DateTime(local.year, local.month, local.day + 1);
    final rows = await db.query(
      'visits',
      where: '(createdAt >= ? AND createdAt < ?) OR syncedAt IS NULL',
      whereArgs: [start.microsecondsSinceEpoch, end.microsecondsSinceEpoch],
      orderBy: 'createdAt DESC',
    );
    final today = <Visit>[];
    var pending = 0;
    var earlier = 0;
    for (final visit in rows.map(Visit.fromRow)) {
      if (visit.syncedAt == null) {
        pending++;
        if (visit.createdAt.isBefore(start)) earlier++;
      }
      if (!visit.createdAt.isBefore(start) && visit.createdAt.isBefore(end)) {
        today.add(visit);
      }
    }
    return (today: today, pending: pending, earlier: earlier);
  }

  Future<void> recordAttempt(Visit visit, {String? error}) async {
    await db.update(
      'visits',
      {
        'attempts': visit.attempts + 1,
        'lastError': error,
        'syncedAt': error == null
            ? DateTime.now().microsecondsSinceEpoch
            : null,
      },
      where: 'id = ?',
      whereArgs: [visit.id],
    );
  }

  Future<bool> readOffline() async =>
      (await db.query('settings')).single['offline'] == 1;

  Future<void> writeOffline(bool offline) async {
    await db.update('settings', {'offline': offline ? 1 : 0});
  }
}

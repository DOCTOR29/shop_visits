import 'dart:convert';
import 'dart:typed_data';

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

  Future<List<String>> pendingIds() async {
    final rows = await db.query(
      'visits',
      columns: ['id'],
      where: 'syncedAt IS NULL',
      orderBy: 'createdAt',
    );
    return [for (final row in rows) row['id'] as String];
  }

  Future<Visit> read(String id) async {
    // Android rejects a whole result row if it exceeds the SQLite cursor
    // window. Read immutable text in bounded pieces, normally just one.
    const size = 512 * 1024;
    final shop = BytesBuilder();
    final note = BytesBuilder();
    for (var start = 1; ; start += size) {
      final rows = await db.rawQuery(
        '''
        SELECT id, outcome, createdAt, syncedAt, attempts, lastError,
               substr(CAST(shopName AS BLOB), ?, ?) AS shopPart,
               substr(CAST(note AS BLOB), ?, ?) AS notePart
        FROM visits WHERE id = ?
      ''',
        [start, size, start, size, id],
      );
      final row = rows.single;
      final shopPart = row['shopPart'] as Uint8List?;
      final notePart = row['notePart'] as Uint8List?;
      if (shopPart != null) shop.add(shopPart);
      if (notePart != null) note.add(notePart);
      if (shopPart?.length == size || notePart?.length == size) continue;

      // A multibyte character may span two pieces.
      return Visit.fromRow({
        ...row,
        'shopName': utf8.decode(shop.takeBytes()),
        'note': utf8.decode(note.takeBytes()),
      });
    }
  }

  Future<({List<VisitPreview> today, int pending, int earlier})> summary(
    DateTime now,
  ) async {
    final local = now.toLocal();
    final start = DateTime(local.year, local.month, local.day);
    // A local calendar day can be shorter or longer than 24 hours.
    final end = DateTime(local.year, local.month, local.day + 1);
    // Keep previews small even for older rows that exceed Android's cursor window.
    final rows = await db.rawQuery(
      '''
      SELECT substr(shopName, 1, 512) AS shopName, outcome,
             substr(note, 1, 512) AS note, createdAt, syncedAt, lastError
      FROM visits
      WHERE (createdAt >= ? AND createdAt < ?) OR syncedAt IS NULL
      ORDER BY createdAt DESC
    ''',
      [start.microsecondsSinceEpoch, end.microsecondsSinceEpoch],
    );
    final today = <VisitPreview>[];
    final outcomes = Outcome.values.asNameMap();
    var pending = 0;
    var earlier = 0;
    for (final row in rows) {
      final createdAt = DateTime.fromMicrosecondsSinceEpoch(
        row['createdAt'] as int,
        isUtc: true,
      );
      final synced = row['syncedAt'] != null;
      if (!synced) {
        pending++;
        if (createdAt.isBefore(start)) earlier++;
      }
      if (createdAt.isBefore(start) || !createdAt.isBefore(end)) continue;
      today.add((
        shopName: row['shopName'] as String,
        outcomeLabel: outcomes[row['outcome']]?.label ?? 'Unknown outcome',
        note: row['note'] as String,
        createdAt: createdAt,
        synced: synced,
        lastError: row['lastError'] as String?,
      ));
    }
    return (today: today, pending: pending, earlier: earlier);
  }

  Future<void> recordAttempt(String id, {String? error}) async {
    await db.rawUpdate(
      '''
      UPDATE visits SET attempts = attempts + 1, lastError = ?, syncedAt = ?
      WHERE id = ? AND syncedAt IS NULL
    ''',
      [error, error == null ? DateTime.now().microsecondsSinceEpoch : null, id],
    );
  }

  Future<bool> readOffline() async =>
      (await db.query('settings')).single['offline'] == 1;

  Future<void> writeOffline(bool offline) async {
    await db.update('settings', {'offline': offline ? 1 : 0});
  }
}

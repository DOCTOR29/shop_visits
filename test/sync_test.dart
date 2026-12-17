import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_visits/fake_api.dart';
import 'package:shop_visits/sync_service.dart';
import 'package:shop_visits/visit.dart';
import 'package:shop_visits/visit_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class ControlledApi extends FakeApi {
  ControlledApi(super.db) : super(delay: Duration.zero);

  final sent = <String>[];
  String? reject;
  bool loseReply = false;
  final started = Completer<void>();
  Completer<void>? pause;

  @override
  Future<void> send(Visit visit) async {
    sent.add(visit.id);
    if (!started.isCompleted) started.complete();
    await pause?.future;
    if (visit.id == reject) throw Exception();
    await super.send(visit);
    if (loseReply) throw Exception();
  }
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  late VisitDatabase db;
  late ControlledApi api;
  late SyncService sync;
  final first = Visit(shopName: 'Corner shop', outcome: Outcome.noOrder);
  final second = Visit(shopName: 'Market', outcome: Outcome.orderPlaced);

  setUp(() async {
    db = await VisitDatabase.open(path: inMemoryDatabasePath);
    api = ControlledApi(db.db);
    sync = SyncService(db, api);
  });

  tearDown(() async {
    sync.dispose();
    await db.db.close();
  });

  test('failure stays pending and the next attempt clears the error', () async {
    await db.insert(first);
    api.offline = true;
    await sync.flush();
    expect(await db.pendingIds(), [first.id]);
    final failed = await db.read(first.id);
    expect(failed.lastError, 'No connection');
    expect(failed.attempts, 1);

    api.offline = false;
    await sync.flush();
    expect(await db.pendingIds(), isEmpty);
    final saved = await db.read(first.id);
    expect(saved.syncedAt, isNotNull);
    expect(saved.attempts, 2);
    expect(saved.lastError, isNull);
  });

  test('a lost reply produces two deliveries but only one receipt', () async {
    await db.insert(first);
    api.loseReply = true;
    await sync.flush();
    expect(await db.pendingIds(), hasLength(1));
    expect(await db.db.query('receipts'), hasLength(1));
    api.loseReply = false;
    await sync.flush();
    expect(api.sent, [first.id, first.id]);
    expect(await db.db.query('receipts'), hasLength(1));
    expect(await db.pendingIds(), isEmpty);
  });

  test('overlapping flushes deliver each visit once', () async {
    await db.insert(first);
    await db.insert(second);
    await Future.wait([sync.flush(), sync.flush()]);
    expect(api.sent, unorderedEquals([first.id, second.id]));
  });

  test(
    'save returns while a send is paused and triggers another pass',
    () async {
      await db.insert(first);
      api.pause = Completer<void>();
      final active = sync.flush();
      await api.started.future;
      await sync.save(second);
      expect(api.sent, [first.id]);
      api.pause!.complete();
      await active;
      expect(api.sent, [first.id, second.id]);
      expect(await db.pendingIds(), isEmpty);
    },
  );

  test('a rejected visit does not block other visits', () async {
    await db.insert(first);
    await db.insert(second);
    api.reject = first.id;
    await Future.wait([sync.flush(), sync.flush()]);
    expect(api.sent, unorderedEquals([first.id, second.id]));
    expect((await db.pendingIds()).single, first.id);
    expect((await db.db.query('receipts')).single['id'], second.id);
  });

  test(
    'a row that cannot be decoded stays pending without blocking the next',
    () async {
      await db.insert(first);
      await db.insert(second);
      await db.db.update(
        'visits',
        {'outcome': 'unknown'},
        where: 'id = ?',
        whereArgs: [first.id],
      );
      await sync.flush();

      expect(api.sent, [second.id]);
      expect(await db.pendingIds(), [first.id]);
      expect((await db.read(second.id)).syncedAt, isNotNull);
      final summary = await db.summary(first.createdAt);
      expect(summary.pending, 1);
      expect(
        summary.today.map((row) => row.outcomeLabel),
        contains('Unknown outcome'),
      );
    },
  );

  test('a preview never replaces the full saved note', () async {
    final note = '€' * 1000000;
    final visit = Visit(shopName: 'Shop', outcome: Outcome.noOrder, note: note);
    await db.insert(visit);
    final preview = (await db.summary(visit.createdAt)).today.single;
    expect(preview.note.length, lessThan(note.length));
    expect((await db.read(visit.id)).note, note);
  });

  test(
    'restart between acceptance and acknowledgement reuses the receipt',
    () async {
      final dir = await Directory.systemTemp.createTemp('visits');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/visits.db';
      final original = await VisitDatabase.open(path: path);
      await original.insert(first);
      await ControlledApi(original.db).send(first);
      // Simulate process death before recordAttempt runs.
      await original.db.close();

      final reopened = await VisitDatabase.open(path: path);
      addTearDown(reopened.db.close);
      final server = ControlledApi(reopened.db);
      final restarted = SyncService(reopened, server);
      addTearDown(restarted.dispose);
      expect(await reopened.pendingIds(), [first.id]);
      expect(await reopened.db.query('receipts'), hasLength(1));
      await restarted.flush();
      expect(server.sent, [first.id]);
      expect(await reopened.pendingIds(), isEmpty);
      expect(await reopened.db.query('receipts'), hasLength(1));
    },
  );

  test('pending visit and offline setting survive reopening a file', () async {
    final dir = await Directory.systemTemp.createTemp('visits');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/visits.db';
    final original = await VisitDatabase.open(path: path);
    await original.insert(first);
    await original.writeOffline(true);
    await original.db.close();

    final reopened = await VisitDatabase.open(path: path);
    addTearDown(reopened.db.close);
    expect(await reopened.pendingIds(), [first.id]);
    expect((await reopened.read(first.id)).toRow(), first.toRow());
    expect(await reopened.readOffline(), isTrue);
  });

  test(
    'local midnight starts today and earlier pending visits count',
    () async {
      final midnight = DateTime(2026, 7, 9);
      for (final hours in [-1, 0, 23, 24]) {
        await db.insert(
          Visit(
            shopName: '$hours',
            outcome: Outcome.followUp,
            createdAt: midnight.add(Duration(hours: hours)),
          ),
        );
      }
      final summary = await db.summary(midnight);
      expect(summary.today.map((v) => v.shopName), ['23', '0']);
      expect(summary.earlier, 1);
      expect(summary.pending, 4);
    },
  );

  test('retry doubles to 60 seconds, stops on success and resets', () async {
    await db.insert(first);
    api.offline = true;
    fakeAsync((time) {
      sync.flush();
      time.flushMicrotasks();
      for (final seconds in [2, 4, 8, 16, 32, 60, 60]) {
        final before = api.sent.length;
        time.elapse(
          Duration(seconds: seconds) - const Duration(milliseconds: 1),
        );
        expect(api.sent, hasLength(before));
        if (before == 7) api.offline = false;
        time.elapse(const Duration(milliseconds: 1));
        expect(api.sent, hasLength(before + 1));
      }
      expect(time.nonPeriodicTimerCount, 0);
      api.offline = true;
      sync.save(second);
      time.flushMicrotasks();
      time.elapse(const Duration(seconds: 2));
      expect(api.sent.where((id) => id == second.id), hasLength(2));
    });
  });
}

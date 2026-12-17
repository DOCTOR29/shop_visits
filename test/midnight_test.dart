import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_visits/fake_api.dart';
import 'package:shop_visits/sync_service.dart';
import 'package:shop_visits/visit.dart';
import 'package:shop_visits/visit_database.dart';
import 'package:shop_visits/visits_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  testWidgets(
    'midnight moves pending visits out of today without sending them',
    (tester) async {
      final db = await VisitDatabase.open(path: inMemoryDatabasePath);
      final sync = SyncService(db, FakeApi(db.db, delay: Duration.zero));
      addTearDown(db.db.close);
      addTearDown(sync.dispose);

      var now = DateTime(2026, 12, 31, 23, 59, 59);
      for (final shop in ['Market', 'Corner']) {
        await db.insert(
          Visit(shopName: shop, outcome: Outcome.noOrder, createdAt: now),
        );
      }
      await tester.pumpWidget(
        MaterialApp(home: VisitsScreen(sync, now: () => now)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Market'), findsOneWidget);
      expect(find.text('Corner'), findsOneWidget);
      expect(find.textContaining('earlier days'), findsNothing);

      now = DateTime(2027, 1, 1);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('No visits today'), findsOneWidget);
      expect(find.text('Market'), findsNothing);
      expect(find.text('Corner'), findsNothing);
      expect(find.text('2 visits waiting to sync'), findsOneWidget);
      expect(find.text('Including 2 from earlier days'), findsOneWidget);
      expect(await db.db.query('receipts'), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

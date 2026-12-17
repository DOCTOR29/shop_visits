import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_visits/fake_api.dart';
import 'package:shop_visits/sync_service.dart';
import 'package:shop_visits/visit_database.dart';
import 'package:shop_visits/visit_form_screen.dart';
import 'package:shop_visits/visits_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;

  testWidgets('two Save callbacks before a rebuild insert only one visit', (
    tester,
  ) async {
    final db = await VisitDatabase.open(path: inMemoryDatabasePath);
    final sync = SyncService(db, FakeApi(db.db, delay: Duration.zero));
    addTearDown(db.db.close);
    addTearDown(sync.dispose);

    await tester.pumpWidget(MaterialApp(home: VisitsScreen(sync)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log a visit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Market');
    await tester.tap(find.text('Outcome'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No order').last);
    await tester.pumpAndSettle();

    // Invoke twice before SQLite completes or the button rebuilds as disabled.
    final save = tester
        .widget<FilledButton>(find.byType(FilledButton))
        .onPressed!;
    save();
    save();
    await tester.pumpAndSettle();
    expect(find.text('Market'), findsOneWidget);
    expect(await db.db.query('visits'), hasLength(1));
    expect(await db.db.query('receipts'), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a rejected insert leaves a complete, editable form', (
    tester,
  ) async {
    final db = await VisitDatabase.open(path: inMemoryDatabasePath);
    final sync = SyncService(db, FakeApi(db.db));
    addTearDown(db.db.close);
    addTearDown(sync.dispose);
    await db.db.execute("""
      CREATE TRIGGER reject_insert BEFORE INSERT ON visits
      BEGIN SELECT RAISE(ABORT, 'write failed'); END
    """);

    await tester.pumpWidget(MaterialApp(home: VisitFormScreen(sync)));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a shop name'), findsOneWidget);
    expect(find.text('Choose an outcome'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'Corner shop');
    await tester.tap(find.text('Outcome'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Follow up').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'Back on Friday');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save'), findsOneWidget);
    expect(find.text('Corner shop'), findsOneWidget);
    expect(find.text('Follow up'), findsOneWidget);
    expect(find.text('Back on Friday'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).enabled,
      isTrue,
    );
  });
}

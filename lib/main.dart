import 'dart:async';

import 'package:flutter/material.dart';

import 'fake_api.dart';
import 'sync_service.dart';
import 'visit_database.dart';
import 'visits_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MaterialApp(
      title: 'Shop Visits',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF004B50),
          contrastLevel: 0.5,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
        filledButtonTheme: const FilledButtonThemeData(
          style: ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(64, 56))),
        ),
      ),
      home: const VisitApp(),
    ),
  );
}

class VisitApp extends StatefulWidget {
  const VisitApp({super.key});

  @override
  State<VisitApp> createState() => _VisitAppState();
}

class _VisitAppState extends State<VisitApp> {
  SyncService? _sync;
  bool _failed = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => _sync?.flush());
    _open();
  }

  Future<void> _open() async {
    setState(() => _failed = false);
    try {
      final database = await VisitDatabase.open();
      final api = FakeApi(database.db, offline: await database.readOffline());
      if (!mounted) return;
      final sync = SyncService(database, api);
      setState(() => _sync = sync);
      unawaited(sync.flush());
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _sync?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_sync != null) return VisitsScreen(_sync!);
    return Scaffold(
      body: Center(
        child: _failed
            ? FilledButton(
                onPressed: _open,
                child: const Text('Could not open visits. Try again'),
              )
            : const CircularProgressIndicator(),
      ),
    );
  }
}

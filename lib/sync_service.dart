import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'fake_api.dart';
import 'visit.dart';
import 'visit_database.dart';

class SyncService extends ChangeNotifier {
  SyncService(this.database, this._api);

  final VisitDatabase database;
  final FakeApi _api;
  Future<void>? _active;
  bool _runAgain = false;
  Timer? _retry;
  int _seconds = 2;
  bool _disposed = false;

  bool get offline => _api.offline;
  bool get syncing => _active != null;

  Future<void> save(Visit visit) async {
    await database.insert(visit);
    // A save can land after the active pass took its SQLite snapshot.
    _runAgain = true;
    if (syncing && !_disposed) notifyListeners();
    unawaited(flush());
  }

  Future<void> setOffline(bool value) async {
    await database.writeOffline(value);
    _api.offline = value;
    if (!_disposed) notifyListeners();
    if (!value) {
      _runAgain = true;
      unawaited(flush());
    }
  }

  Future<void> flush() {
    if (_disposed) return Future.value();
    final active = _active;
    if (active != null) return active;
    _retry?.cancel();
    _active = _drain();
    notifyListeners();
    return _active!;
  }

  Future<void> _drain() async {
    try {
      bool allSynced;
      do {
        _runAgain = false;
        allSynced = await _syncPending();
      } while (_runAgain && !_disposed);

      if (!allSynced && !_disposed) {
        _retry = Timer(Duration(seconds: _seconds), flush);
        _seconds = min(60, _seconds * 2);
      }
    } finally {
      _active = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> _syncPending() async {
    final List<String> pending;
    try {
      pending = await database.pendingIds();
    } on Exception catch (error) {
      debugPrint('Could not read the sync queue: $error');
      return false;
    }

    var allSynced = true;
    for (final id in pending) {
      if (_disposed) break;
      final error = await _send(id);
      try {
        await database.recordAttempt(id, error: error);
        if (error == null) {
          _seconds = 2;
        } else {
          allSynced = false;
        }
        if (!_disposed) notifyListeners();
      } on Exception catch (error) {
        // A lost local acknowledgement is safe to retry with the same ID.
        debugPrint('Could not update sync status: $error');
        allSynced = false;
      }
    }
    return allSynced;
  }

  Future<String?> _send(String id) async {
    // One unreadable row must not prevent delivery of the rest of the queue.
    final Visit visit;
    try {
      visit = await database.read(id);
    } catch (_) {
      return 'Could not read this visit on the phone';
    }

    try {
      await _api.send(visit);
      return null;
    } on OfflineException {
      return 'No connection';
    } on Exception {
      return 'No confirmation from server';
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    super.dispose();
  }
}

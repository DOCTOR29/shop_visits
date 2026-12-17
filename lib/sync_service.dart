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
    unawaited(flush());
  }

  Future<void> setOffline(bool value) async {
    await database.writeOffline(value);
    _api.offline = value;
    if (!_disposed) notifyListeners();
    if (!value) unawaited(flush());
  }

  Future<void> flush() {
    if (_disposed) return Future.value();
    // A save can land after the active pass took its SQLite snapshot.
    _runAgain = true;
    if (_active == null) {
      _retry?.cancel();
      _active = _drain();
    }
    notifyListeners();
    return _active!;
  }

  Future<void> _drain() async {
    try {
      while (_runAgain && !_disposed) {
        _runAgain = false;
        var failed = false;
        try {
          for (final visit in await database.pending()) {
            if (_disposed) return;
            final error = await _send(visit);
            await database.recordAttempt(visit, error: error);
            if (error == null) {
              _seconds = 2;
            } else {
              failed = true;
            }
            if (!_disposed) notifyListeners();
          }
        } catch (error) {
          // A database error can leave an accepted visit unacknowledged.
          debugPrint('Could not update the sync queue: $error');
          failed = true;
        }
        if (failed && !_runAgain && !_disposed) {
          _retry = Timer(Duration(seconds: _seconds), flush);
          _seconds = min(60, _seconds * 2);
        }
      }
    } finally {
      _active = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> _send(Visit visit) async {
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

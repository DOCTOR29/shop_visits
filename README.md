# Shop Visits

A two-screen Flutter app for logging shop visits during a day with patchy signal.
With Flutter stable and an Android or iOS device selected, run `flutter run`.
The simulated server runs inside the app.

## Try offline mode in a minute

1. Turn on **Simulate offline**. Log two visits, choosing an outcome for each.
2. Look for **2 visits waiting to sync** and **Retrying — No connection**.
   Tap **Sync now** to try again immediately.
3. Force-quit and reopen the app. The offline switch and both visits should remain.
4. Turn the switch off. Both rows should show **Synced** within a few seconds.

## How it works

Save waits for a SQLite insert. If that fails, the form keeps its values.
A visit with no `syncedAt` is pending. Today's list uses local midnight boundaries
over UTC timestamps. The pending count includes earlier days.

Startup, resume, save, **Sync now**, coming online and a retry timer all call
`flush()`. Concurrent calls share one operation. Saving or coming online during a
pass requests another scan so new work cannot get stranded. A failure leaves the
row pending and processing continues. One timer retries after 2, 4, 8, 16, 32
then 60 seconds. Success resets the delay. A drained queue has no retry timer.

Delivery is at least once. The stub commits a receipt keyed by the phone-generated
ID before the client records success. A lost reply can cause another send, but
the unique ID prevents a second receipt. No in-progress flag survives a crash.

## Checks

Run `flutter test`. Tests use `sqflite_common_ffi` for real SQLite and `fake_async`
to advance retry timers without sleeping. They cover failure isolation, retries,
lost replies, concurrent saves and flushes, reopening a file, midnight rollover
and preserving form input on a failed write.

Flutter stable 3.44.2 passed `dart format .`, `flutter analyze` and all ten tests.
The Android emulator retained both pending visits across force-stop and synced
both after reconnecting. The iPhone 17 simulator launched to the empty list.
The iOS debug simulator build also passed.

## Limits and next step

The stub keeps receipts on the same phone. Uninstalling can erase all data.
Sync runs only while the app is running. A separate one-shot timer refreshes the
list at local midnight without starting sync. The app recalculates the next
midnight on resume. iOS targets 15+ and debug builds with the iOS 27 simulator SDK use
arm64 to work around Xcode's architecture check.

Next, replace the stub with an endpoint that enforces the same unique visit ID.

## Codex use

Codex proposed the plan, implemented the approved design, wrote the tests,
ran the checks above and drafted this README.

## One thing I'd change

TODO

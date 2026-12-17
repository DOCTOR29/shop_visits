# Shop Visits

Field agents can log a visit offline and see today's visits, newest first.
With Flutter stable (Dart 3.12+) and a booted Android or iOS device, run
`flutter run`. The server stub runs inside the app.

## Try it in a minute

1. Start with an empty queue. Turn on **Simulate offline** and save two visits.
2. Look for **2 visits waiting to sync** and **Retrying — No connection**.
   When **Sync now** becomes available, tap it to retry immediately.
3. Force-quit and reopen. Both visits and the offline setting should remain.
4. Turn the switch off. Both rows should change to **Synced** automatically.

## How sync works

Save waits for SQLite to commit. If the insert fails, the form keeps its input.
A null `syncedAt` means pending. The list uses local midnight boundaries over
UTC timestamps. The summary also counts pending visits from earlier days.

**Rule 4 — one flush at a time.** Startup, resume, save, manual retry, coming
online and the retry timer call `flush()`. Callers share the active operation.
A save sets `_runAgain` after the insert commits. Even if the last send is in
progress, the loop scans SQLite again before it exits.

Each pass reads pending IDs, then loads and sends each visit independently.
A failed visit stays pending. One timer backs off from 2 seconds to 60 seconds
between failed passes. Success resets the delay. An empty queue needs no retry timer.

**Rule 7 — at-least-once delivery.** The stub commits a receipt keyed by the
visit ID before the client sets `syncedAt`. If the app dies in between, startup
sends the same ID. The unique key prevents a second receipt. Two separately
entered visits get different IDs, even if the details match.

## Checks and limits

Run `flutter test`. Tests use `sqflite_common_ffi` for real SQLite and
`fake_async` to exercise backoff without waiting. On Flutter stable 3.44.2,
formatting, analysis and all 14 tests passed from a fresh local clone.
The Android API 36 emulator passed the walkthrough above. The iOS debug
build launched on the iPhone 17 simulator. iOS targets 15+ and debug builds
with the iOS 27 simulator SDK use arm64 for Xcode compatibility.

The stub stores only receipt IDs on this phone. Uninstalling can erase all data.
Next, a real server would need to store the visit and enforce the same unique ID.

## Codex use

Codex proposed the plan, implemented the approved design, reviewed fresh clones,
wrote and ran the tests, recorded the Android walkthrough and drafted this README.

## One thing I'd change

If an agent gets signal back after closing the app, their visits wait until they
reopen it. I'd schedule the same SQLite queue with WorkManager on Android and
BGTaskScheduler on iOS. The OS would decide when it runs, so I'd keep the
foreground retry path and make sure both workers share the same sync guard.

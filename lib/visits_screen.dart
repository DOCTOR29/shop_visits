import 'dart:async';

import 'package:flutter/material.dart';

import 'sync_service.dart';
import 'visit.dart';
import 'visit_form_screen.dart';

class VisitsScreen extends StatefulWidget {
  const VisitsScreen(this.sync, {super.key, this.now = DateTime.now});
  final SyncService sync;
  final DateTime Function() now;

  @override
  State<VisitsScreen> createState() => _VisitsScreenState();
}

class _VisitsScreenState extends State<VisitsScreen> {
  SyncService get sync => widget.sync;
  late final AppLifecycleListener _lifecycle;
  Timer? _midnight;

  @override
  void initState() {
    super.initState();
    _scheduleMidnight();
    _lifecycle = AppLifecycleListener(onResume: _refreshDay);
  }

  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = widget.now().toLocal();
    // The next local midnight may be less or more than 24 hours away.
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(tomorrow.difference(now), _refreshDay);
  }

  void _refreshDay() {
    _scheduleMidnight();
    setState(() {});
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _setOffline(BuildContext context, bool value) async {
    try {
      await sync.setOffline(value);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save the offline setting. Try again.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Today's visits")),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => VisitFormScreen(sync)),
            ),
            icon: const Icon(Icons.add),
            label: const Text('Log a visit'),
          ),
        ),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: sync,
          builder: (context, _) => FutureBuilder(
            future: sync.database.summary(widget.now()),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: sync.flush,
                    child: const Text('Could not read visits. Try again'),
                  ),
                );
              }
              final data = snapshot.data;
              if (data == null) {
                return const Center(child: CircularProgressIndicator());
              }
              final count = data.pending;
              return ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  Text(
                    count == 0
                        ? 'All visits synced'
                        : '$count ${count == 1 ? 'visit' : 'visits'} waiting to sync',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (data.earlier > 0)
                    Text('Including ${data.earlier} from earlier days'),
                  if (count > 0)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: sync.syncing ? null : sync.flush,
                        icon: const Icon(Icons.sync),
                        label: const Text('Sync now'),
                      ),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Simulate offline'),
                    value: sync.offline,
                    onChanged: (value) => _setOffline(context, value),
                  ),
                  const Divider(),
                  if (data.today.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 32),
                      child: Text(
                        'No visits today yet. Tap “Log a visit” to save one, even offline.',
                      ),
                    ),
                  for (final visit in data.today) ...[
                    _VisitRow(visit),
                    const Divider(),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _VisitRow extends StatelessWidget {
  const _VisitRow(this.visit);
  final Visit visit;

  @override
  Widget build(BuildContext context) {
    final time = TimeOfDay.fromDateTime(
      visit.createdAt.toLocal(),
    ).format(context);
    final (icon, status) = switch ((visit.syncedAt, visit.lastError)) {
      (DateTime _, _) => (Icons.cloud_done_outlined, 'Synced'),
      (_, String error) => (Icons.sync_problem, 'Retrying — $error'),
      _ => (Icons.schedule, 'Waiting to sync'),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(visit.shopName, style: Theme.of(context).textTheme.titleLarge),
          Text('${visit.outcome.label} · $time'),
          if (visit.note.isNotEmpty)
            Text(visit.note, maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(status)),
            ],
          ),
        ],
      ),
    );
  }
}

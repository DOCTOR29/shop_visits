import 'package:flutter/material.dart';

import 'sync_service.dart';
import 'visit.dart';

class VisitFormScreen extends StatefulWidget {
  const VisitFormScreen(this.sync, {super.key});
  final SyncService sync;

  @override
  State<VisitFormScreen> createState() => _VisitFormScreenState();
}

class _VisitFormScreenState extends State<VisitFormScreen> {
  final _form = GlobalKey<FormState>();
  String _shop = '';
  String _note = '';
  Outcome? _outcome;
  bool _saving = false;
  bool _failed = false;

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await widget.sync.save(
        Visit(shopName: _shop.trim(), outcome: _outcome!, note: _note.trim()),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Log a visit')),
        body: SafeArea(
          child: Form(
            key: _form,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    enabled: !_saving,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Shop name'),
                    onChanged: (value) => _shop = value,
                    validator: (value) =>
                        value!.trim().isEmpty ? 'Enter a shop name' : null,
                  ),
                  const SizedBox(height: 20),
                  DropdownButtonFormField<Outcome>(
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Outcome'),
                    items: [
                      for (final outcome in Outcome.values)
                        DropdownMenuItem(
                          value: outcome,
                          child: Text(outcome.label),
                        ),
                    ],
                    onChanged: _saving ? null : (value) => _outcome = value,
                    validator: (value) =>
                        value == null ? 'Choose an outcome' : null,
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    enabled: !_saving,
                    decoration: const InputDecoration(
                      labelText: 'Note (optional)',
                    ),
                    textCapitalization: TextCapitalization.sentences,
                    minLines: 3,
                    maxLines: 6,
                    onChanged: (value) => _note = value,
                  ),
                  if (_failed)
                    Text(
                      'Could not save on this phone. Please try again.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Saving…' : 'Save'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

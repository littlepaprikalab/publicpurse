import 'package:flutter/material.dart';

import '../state/app_state.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.state});

  final AppState state;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _ember;
  late final TextEditingController _sam;
  late final TextEditingController _data;
  late final TextEditingController _profile;
  bool _showKeys = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final s = widget.state.settings;
    _ember = TextEditingController(text: s.emberKey);
    _sam = TextEditingController(text: s.samKey);
    _data = TextEditingController(text: s.dataUrl);
    _profile = TextEditingController(text: s.profile);
  }

  @override
  void dispose() {
    _ember.dispose();
    _sam.dispose();
    _data.dispose();
    _profile.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    await widget.state.saveSettings(widget.state.settings.copyWith(
      emberKey: _ember.text.trim(),
      samKey: _sam.text.trim(),
      dataUrl: _data.text.trim(),
      profile: _profile.text.trim(),
    ));
    if (!mounted) return;
    setState(() => _saving = false);
    messenger.showSnackBar(const SnackBar(content: Text('Saved on this device')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: widget.state,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Ember', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              controller: _ember,
              obscureText: !_showKeys,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Meta Model API key',
                helperText: 'Used for search and briefs. Without it the app runs in demo mode.',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(_showKeys ? Icons.visibility_off : Icons.visibility),
                  tooltip: _showKeys ? 'Hide keys' : 'Show keys',
                  onPressed: () => setState(() => _showKeys = !_showKeys),
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _sam,
              obscureText: !_showKeys,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'SAM.gov API key (optional)',
                helperText: 'Lets briefs read the full description and attachments. Low daily limit.',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            Text('Data', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              controller: _data,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Link to notices.json (optional)',
                helperText: 'Made by the pipeline script. Leave empty for made-up demo data.',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            Text('Your business', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            TextField(
              controller: _profile,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                helperText: 'A few sentences: what you do, where, size, certifications. Used for go/no-go.',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: Text(_saving ? 'Saving…' : 'Save'),
            ),
            const SizedBox(height: 24),
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: const Icon(Icons.payments_outlined),
                title: Text('Ember spend from this app: \$${widget.state.costUsd.toStringAsFixed(4)}'),
                subtitle: const Text('Counted from the token usage Ember reports, at list prices.'),
                trailing: TextButton(onPressed: widget.state.resetCost, child: const Text('Reset')),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Keys are kept in this device\'s secure storage. The Ember key is sent only to api.meta.ai and '
              'the SAM.gov key only to api.sam.gov. This is fine for your own phone, but don\'t hand out '
              'builds with a key filled in.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

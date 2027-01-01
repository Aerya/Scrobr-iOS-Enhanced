import 'package:material_ui/material_ui.dart' hide Text;

import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/seerrng.dart';
import '../l10n/strings.dart';

class SeerrSettings extends StatefulWidget {
  const SeerrSettings({super.key, required this.account});
  final String account;
  @override
  State<SeerrSettings> createState() => _SeerrSettingsState();
}

class _SeerrSettingsState extends State<SeerrSettings> {
  final _url = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  bool _local = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _url.text = ScrobScope.read(context).seerr?.base.toString() ?? '';
  }

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save({bool disconnect = false}) async {
    final app = ScrobScope.read(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = disconnect
          ? null
          : await SeerrSession.login(
              _url.text,
              _user.text,
              _password.text,
              local: _local,
              transport: app.httpClient,
            );
      if (!mounted) return;
      await app.setSeerr(widget.account, session);
      if (mounted) {
        _password.clear();
        _user.clear();
      }
    } catch (e) {
      if (mounted) setState(() => _error = seerrMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ScrobScope.of(context);
    final session = app.seerr;
    return Scaffold(
      appBar: AppBar(title: const Text('SeerrNG')),
      body: app.currentAccountKey != widget.account
          ? Center(child: Text(tr('Scrob account changed. Please try again.')))
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  tr('Scrob account: {0}', [app.displayName]),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                if (app.seerrReadFailed)
                  Text(tr('Secure storage unavailable. Try again.')),
                if (session != null) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.check_circle_outline),
                    title: Text(session.name),
                    subtitle: Text(session.base.toString()),
                  ),
                  Text(
                    tr(
                      'Direct requests and watchlist are active. Disconnect to use the Scrob server again.',
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _save(disconnect: true),
                    child: Text(tr('Disconnect SeerrNG')),
                  ),
                ] else ...[
                  Text(
                    tr(
                      'Optional. Use your own SeerrNG account for this Scrob profile. Without it, requests keep using your Scrob server.',
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _url,
                    enabled: !_busy,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: tr('SeerrNG server URL'),
                      hintText: 'https://seerr.example.org',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Jellyfin / Emby'),
                        selected: !_local,
                        onSelected: _busy
                            ? null
                            : (_) => setState(() => _local = false),
                      ),
                      ChoiceChip(
                        label: Text(tr('Local account')),
                        selected: _local,
                        onSelected: _busy
                            ? null
                            : (_) => setState(() => _local = true),
                      ),
                    ],
                  ),
                  TextField(
                    controller: _user,
                    enabled: !_busy,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: tr(_local ? 'Email' : 'Username'),
                    ),
                  ),
                  TextField(
                    controller: _password,
                    enabled: !_busy,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(labelText: tr('Password')),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : () => _save(),
                    child: Text(tr('Connect SeerrNG')),
                  ),
                ],
                if (_busy) const LinearProgressIndicator(),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

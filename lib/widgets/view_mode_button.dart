import 'package:material_ui/material_ui.dart' hide Text;

import '../core/actions.dart';
import '../core/app_state.dart';
import '../core/dashboard.dart';
import '../core/friendly_error.dart';
import '../l10n/strings.dart';

class ViewModeButton extends StatefulWidget {
  const ViewModeButton(this.page, {super.key});
  final String page;
  @override
  State<ViewModeButton> createState() => _ViewModeButtonState();
}

class _ViewModeButtonState extends State<ViewModeButton> {
  bool _saving = false;

  Future<void> _change(AppState app) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await app.updateSettings(toggleViewPatch(app.settings, widget.page));
    } catch (error) {
      if (mounted)
        showSnack(
          context,
          tr("Could not save setting: {0}", [friendlyError(error)]),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    if (!hasLayoutSetting(app.settings, 'view_modes', apiKey: app.isApiKeyMode))
      return const SizedBox.shrink();
    final list = listViewFor(app.settings, widget.page);
    return IconButton(
      tooltip: list ? tr("Grid view") : tr("List view"),
      onPressed: _saving ? null : () => _change(app),
      icon: Icon(list ? Icons.grid_view_rounded : Icons.view_list_rounded),
    );
  }
}

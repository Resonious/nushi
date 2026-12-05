import 'package:nushi/controls/controls.dart';
import 'package:nushi/controls/menu.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/settings/fonts.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/settings/settings_rows.dart';
import 'package:nushi/settings/settings_terminal.dart';
import 'package:nushi/theme/theme.dart';

/// The installed families [ask] answers with, as a font menu lists them
/// ([listedFamilies]) after [bundled]; none when there's no answer.
Future<List<String>> installedFamilies(
  Future<List<String>?> Function() ask, {
  required String bundled,
}) async {
  try {
    return listedFamilies(await ask(), but: bundled);
  } on Exception {
    return const [];
  }
}

/// A font setting's menu ([picked]: a family's name, or null for the
/// bundled one): [bundled] first, then [system] (the system's own font,
/// where a name reaches it) as "System", a line, and [families], the
/// installed ones. A picked family that isn't installed stays listed,
/// saying so: text set in it is drawn in the bundled font meanwhile. The
/// long list gets the menu's filter field.
class FontField extends StatelessWidget {
  const new({
    required this.picked,
    required this.bundled,
    required this.families,
    super.key,
    this.system,
  });

  final ValueNotifier<String?> picked;
  final String bundled;
  final Future<List<String>> families;
  final String? system;

  /// The field's widest: a family's name may be a hundred characters.
  static const maxWidth = 240.0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: picked,
    builder: (context, _) => FutureBuilder(
      future: families,
      builder: (context, found) {
        // The bundled one by name (a hand-edited file's) is the bundled one.
        final now = picked.value == bundled ? null : picked.value;
        final installed = found.data ?? const <String>[];
        MenuEntry family(String name, {String detail = ''}) => MenuEntry(
          name,
          detail: detail,
          checked: now == name,
          onPick: () => picked.value = name,
        );
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxWidth),
          child: MenuField(
            entries: [
              MenuEntry(
                bundled,
                detail: 'bundled',
                checked: now == null,
                onPick: () => picked.value = null,
              ),
              if (system case final system?)
                MenuEntry(
                  'System',
                  checked: now == system,
                  onPick: () => picked.value = system,
                ),
              MenuEntry.divider,
              // Known only once the list is in: an empty one is no answer.
              if (now != null &&
                  now != system &&
                  installed.isNotEmpty &&
                  !installed.contains(now))
                family(now, detail: 'not installed'),
              for (final f in installed) family(f),
            ],
            label: Text(
              now == null
                  ? bundled
                  : now == system
                  ? 'System'
                  : now,
            ),
          ),
        );
      },
    ),
  );
}

/// Settings › Appearance's Fonts (ADR 0114), every font in one place: the
/// family the app's text is set in, of every installed one and the
/// system's own; the one code is set in, of the monospaced ones; and the
/// terminal's family and size (Settings › Terminal has them too, beside
/// its preview: the same two settings).
class FontsGroup extends StatefulWidget {
  const new({super.key});

  @override
  State<FontsGroup> createState() => _FontsGroupState();
}

class _FontsGroupState extends State<FontsGroup> {
  final Future<List<String>> _all = installedFamilies(
    native.fonts.families,
    bundled: NushiTheme.uiFont,
  );
  final Future<List<String>> _monospaced = installedFamilies(
    native.fonts.monospaced,
    bundled: NushiTheme.codeFont,
  );

  @override
  Widget build(BuildContext context) => SettingsGroup(
    title: 'Fonts',
    children: [
      SettingsRow(
        'App',
        control: FontField(
          key: const ValueKey('app-font'),
          picked: appFont,
          bundled: NushiTheme.uiFont,
          system: native.fonts.system,
          families: _all,
        ),
      ),
      SettingsRow(
        'Code',
        description: 'Chats, diffs and files.',
        control: FontField(
          key: const ValueKey('code-font'),
          picked: codeFont,
          bundled: NushiTheme.codeFont,
          families: _monospaced,
        ),
      ),
      SettingsRow(
        'Terminal',
        control: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            FontField(
              key: const ValueKey('terminal-font'),
              picked: terminalFont,
              bundled: NushiTheme.codeFont,
              families: _monospaced,
            ),
            const TerminalSizeField(),
          ],
        ),
      ),
    ],
  );
}

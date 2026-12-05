import 'package:nushi/controls/menu.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/gen/nushi/v1/nushi.pb.dart' show Settings;
import 'package:nushi/settings/daemon_settings.dart';

/// A menu of a daemon setting's [choices], each a value and its words,
/// with the setting [now] among them even where it isn't one ([words] its
/// words), showing [label] (else [words]). A pick sets the setting
/// through [settings] with [set], its error shown.
class DaemonChoiceField extends StatelessWidget {
  const new({
    required this.settings,
    required this.choices,
    required this.now,
    required this.words,
    required this.set,
    super.key,
    this.label,
  });

  final DaemonSettings settings;
  final Map<int, String> choices;
  final int now;
  final String words;
  final String? label;
  final void Function(Settings settings, int value) set;

  @override
  Widget build(BuildContext context) => MenuField(
    entries: [
      for (final MapEntry(:key, :value) in {...choices, now: words}.entries)
        MenuEntry(
          value,
          checked: key == now,
          onPick: () =>
              tryOrShow(context, () => settings.change((s) => set(s, key))),
        ),
    ],
    label: Text(label ?? words),
  );
}

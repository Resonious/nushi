import 'package:nushi/pull_lights.dart' show PullSection;
import 'package:nushi/settings.dart';

// Each pull request's tab, kept across launches (ADR 0027's amendment of
// 2026-12-02): an update quits the app, and a pull request opens again
// on the tab it was left on.

/// Keeps [section] as the tab of the pull request [key] for the next
/// launch ([pullTabs]): the last changed last, the first past
/// [pullTabsKept] dropped.
void keepPullTab(String key, PullSection section) {
  if (pullTabs.value[key] == section.name) return;
  final next = {...pullTabs.value}
    ..remove(key)
    ..[key] = section.name;
  pullTabs.value = {
    for (final (i, e) in next.entries.indexed)
      if (i >= next.length - pullTabsKept) e.key: e.value,
  };
}

/// The tab the pull request [key] was left on in the last launch.
PullSection? keptPullTab(String key) =>
    PullSection.values.asNameMap()[pullTabs.value[key]];

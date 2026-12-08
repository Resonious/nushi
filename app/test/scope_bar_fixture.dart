import 'dart:math';

import 'package:nushi/gen/nushi/v1/nushi.pb.dart';

import 'fake_daemon.dart';
import 'settings_harness.dart';

/// Invented agents past the seven the daemon knows, for a row of tabs too
/// long for its pane.
const extraAgents = ['quill', 'marlin', 'tern', 'larkspur', 'bramble'];

/// The folder the Skills and MCP pages show in these tests.
const tallyFolder = '/Users/me/Developer/tally';

/// A long one, its last folder's name long too.
const longFolder =
    '/Users/me/Developer/clients/northwind/services/'
    'harbor-ledger-service-reconciliation-worker';

/// [settingsFake] with [count] agents installed (the daemon's first
/// [count], then [extraAgents]; the rest it knows listed but not
/// installed) and chat a, the one open, in [folder].
FakeDaemon scopeFake({int count = 7, String folder = tallyFolder}) {
  final fake = settingsFake();
  fake.chats.first.folder = folder;
  final known = fake.agents;
  fake.agents = [
    for (final (i, a) in known.indexed)
      if (i < count)
        a
      else
        a.deepCopy()
          ..path = ''
          ..ready = false,
    for (final name in extraAgents.take(max(0, count - known.length)))
      Agent(
        name: name,
        title: name[0].toUpperCase() + name.substring(1),
        path: '/bin/$name',
        ready: true,
      ),
  ];
  return fake;
}

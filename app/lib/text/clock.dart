import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// The months' names, January first; a short date takes each one's first
/// three letters ("Nov").
const months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// [n] in two digits, as a date or a clock writes it: 7 as "07".
String two(int n) => '$n'.padLeft(2, '0');

/// How long ago [when] was at [now] (the [clock]'s time unless given):
/// "just now", "5m ago", "3h ago", "2d ago", then the date.
String ago(DateTime when, [DateTime? now]) {
  final age = (now ?? clock()).difference(when);
  return switch (age) {
    _ when age.inMinutes < 1 => 'just now',
    _ when age.inHours < 1 => '${age.inMinutes}m ago',
    _ when age.inDays < 1 => '${age.inHours}h ago',
    _ when age.inDays < 30 => '${age.inDays}d ago',
    _ => '${when.year}-${two(when.month)}-${two(when.day)}',
  };
}

/// How long ago [when] (ms since the epoch, as GitHub's and the daemon's
/// times come) was at [now], as [ago] says it.
String agoAt(int when, DateTime now) =>
    ago(DateTime.fromMillisecondsSinceEpoch(when), now);

/// How long ago, in a list's narrow column: [ago]'s steps without "ago"
/// ("now", "5m", "3h", "12d"), then weeks ("5w", from 30 days), months
/// ("3mo", from 13 weeks) and years ("1y"); "11mo" is the longest.
String agoShort(Duration age) {
  final d = age.inDays;
  return switch (age) {
    _ when age.inMinutes < 1 => 'now',
    _ when age.inHours < 1 => '${age.inMinutes}m',
    _ when d < 1 => '${age.inHours}h',
    _ when d < 30 => '${d}d',
    _ when d < 91 => '${d ~/ 7}w',
    _ when d < 365 => '${min(d ~/ 30, 11)}mo',
    _ => '${d ~/ 365}y',
  };
}

/// [agoShort]'s longest form, which its column is sized for.
const agoShortLongest = '11mo';

/// A time as a hover says it: "2026-09-16 14:05".
String dateTime(DateTime when) =>
    '${when.year}-${two(when.month)}-${two(when.day)} '
    '${two(when.hour)}:${two(when.minute)}';

/// [at] as a date and time: "Nov 1, 2026, 8:45 AM".
String fullTime(DateTime at) {
  final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
  return '${months[at.month - 1].substring(0, 3)} ${at.day}, ${at.year}, '
      '$hour:${two(at.minute)} ${at.hour < 12 ? 'AM' : 'PM'}';
}

/// A time the daemon sent in milliseconds since the epoch; null for 0
/// (it didn't see it).
DateTime? msTime(int ms) =>
    ms == 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms);

/// "12s", "1m 04s".
String elapsed(Duration d) => d.inMinutes == 0
    ? '${d.inSeconds}s'
    : '${d.inMinutes}m ${two(d.inSeconds % 60)}s';

/// How long something ran, or runs while [runs]: from [started] to
/// [ended], or to now (ms since the epoch, 0 when not seen); '' unknown.
String ranFor(int started, int ended, {required bool runs}) {
  final since = msTime(started);
  final end = runs ? clock() : msTime(ended);
  return since == null || end == null ? '' : elapsed(end.difference(since));
}

/// The time now, for what the app shows counted from it (an age, "Updated
/// 3m ago", a pull request's last look); tests set their own, a fixed one
/// before each (`flutter_test_config.dart`), so a golden's ages never move.
DateTime Function() clock = DateTime.now;

/// The one clock what shows a running time ticks on (`LiveText`, a
/// turn's status): it tells its listeners once a second while any
/// listens, and stops as the last leaves, so no row keeps a timer of its
/// own.
final secondClock = _Ticker(const Duration(seconds: 1));

/// The one clock what shows an age ticks on ("2m ago": the sidebar's rows
/// and Date groups, the artifacts, Settings › Updates): once a minute
/// while any listens, as [secondClock].
final minuteClock = _Ticker(const Duration(minutes: 1));

class _Ticker extends ChangeNotifier {
  new(this.every);

  /// How often it tells its listeners.
  final Duration every;
  Timer? _timer;

  /// Whether it ticks: something listens.
  @visibleForTesting
  bool get ticking => _timer != null;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _timer ??= Timer.periodic(every, (_) => notifyListeners());
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners) return;
    _timer?.cancel();
    _timer = null;
  }
}

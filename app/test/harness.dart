import 'dart:io';

import 'package:connectrpc/connect.dart' show Transport;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nushi/chats/chat.dart';
import 'package:nushi/controls/controls.dart';
import 'package:nushi/controls/slow_toast.dart' show RouteMoves;
import 'package:nushi/controls/toast.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/main.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/phone/phone.dart';
import 'package:nushi/phone/phone_app.dart';
import 'package:nushi/phone/platform.dart';
import 'package:nushi/theme/theme.dart';

import 'fake_daemon.dart';
import 'phone_native_fixture.dart';

export 'fixture_now.dart';
export 'renders.dart';

/// A test run on the Mac only.
final onMac = TargetPlatformVariant.only(TargetPlatform.macOS);

/// A test run on Linux only.
final onLinux = TargetPlatformVariant.only(TargetPlatform.linux);

/// A test run as on a phone (iOS): touch, a phone's text selection.
final onPhone = TargetPlatformVariant.only(TargetPlatform.iOS);

/// A test run on the Mac and again on Linux.
const macAndLinux = TargetPlatformVariant({
  TargetPlatform.macOS,
  TargetPlatform.linux,
});

/// The test's window: [size] in logical pixels, [ratio] device pixels to
/// one, the system in [brightness] when given; as it was after the test.
void viewport(
  WidgetTester tester,
  Size size, {
  double ratio = 1,
  Brightness? brightness,
}) {
  tester.view
    ..devicePixelRatio = ratio
    ..physicalSize = size * ratio;
  addTearDown(tester.view.reset);
  if (brightness == null) return;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
}

/// [child] as a test shows a widget on its own: in a plain app in the
/// theme of [tokens], on a Scaffold, with the window's toasts. With
/// [still], Reduce Motion is that for it (the MediaQuery's
/// disableAnimations), the window's MediaQuery otherwise kept. Without
/// [banner], no debug banner in its corner.
Widget themed(
  Widget child, {
  Tokens tokens = Tokens.dark,
  bool? still,
  bool banner = true,
}) {
  final page = Scaffold(body: child);
  return MaterialApp(
    debugShowCheckedModeBanner: banner,
    theme: NushiTheme(tokens).toThemeData(),
    navigatorObservers: [RouteMoves()],
    builder: (context, child) => RunningHost(child: ToastHost(child: child!)),
    home: still == null
        ? page
        : Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: page,
            ),
          ),
  );
}

/// [count] frames, each [step] after the one before (none: at once): a
/// path frame by frame, or what never settles (a loop a test turns on,
/// `Shine.stopAt` null). A spinner and a turn's shine stand still in
/// tests (`flutter_test_config.dart`), so a view with one settles.
Future<void> frames(WidgetTester tester, int count, [Duration? step]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(step);
  }
}

/// [key] pressed with modifiers held, then settled, or one frame when
/// not [settle] (a test that looks at what the key did before it
/// settles, or pumps on its own). [cmd]
/// is the app's command key as `conventions` has it (⌘ on the Mac,
/// Control on Linux); [ctrl] is Control itself, [alt] Option (Alt).
Future<void> press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool cmd = false,
  bool shift = false,
  bool alt = false,
  bool ctrl = false,
  bool settle = true,
}) async {
  final held = {
    if (ctrl) LogicalKeyboardKey.controlLeft,
    if (cmd)
      switch (conventions.commandKey) {
        CommandKey.meta => LogicalKeyboardKey.metaLeft,
        CommandKey.control => LogicalKeyboardKey.controlLeft,
      },
    if (shift) LogicalKeyboardKey.shiftLeft,
    if (alt) LogicalKeyboardKey.altLeft,
  };
  for (final k in held) {
    await tester.sendKeyDownEvent(k);
  }
  await tester.sendKeyEvent(key);
  for (final k in held.toList().reversed) {
    await tester.sendKeyUpEvent(k);
  }
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

/// A mouse pointer added at [at] (the window's top left unless given), for
/// hovers and cursors; it goes when the test ends.
Future<TestGesture> addMouse(
  WidgetTester tester, [
  Offset at = Offset.zero,
]) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: at);
  addTearDown(mouse.removePointer);
  return mouse;
}

/// A new folder of the test's own in the system's temp folder, its name
/// starting with [prefix]; deleted with all in it when the test ends.
Directory tempDir(String prefix) {
  final dir = Directory.systemTemp.createTempSync(prefix);
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir;
}

/// Waits on the real clock for every image in the tree to decode, then
/// lays out a frame: until one has, it has no size (a project's tile
/// shows its initials).
Future<void> decodeImages(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await tester.pump();
}

/// The View menu's item labels, in order, after [pick] picks the item
/// labelled so when given.
List<String> viewMenuLabels(WidgetTester tester, {String? pick}) {
  final all = viewItems(tester);
  if (pick != null) all.firstWhere((m) => m.label == pick).onSelected!();
  return [for (final m in all) m.label];
}

/// Enter pressed with [holding] held, then one frame.
Future<void> pressEnter(
  WidgetTester tester, [
  List<LogicalKeyboardKey> holding = const [],
]) async {
  for (final k in holding) {
    await tester.sendKeyDownEvent(k);
  }
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  for (final k in holding.reversed) {
    await tester.sendKeyUpEvent(k);
  }
  await tester.pump();
}

/// What the app puts on the clipboard, each text in the order copied; a
/// paste reads [pasted] when given, and the platform channel answers
/// nothing else.
List<String> clipboardCopies(WidgetTester tester, {String? pasted}) {
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => switch (call.method) {
      'Clipboard.setData' => () {
        copied.add((call.arguments as Map)['text'] as String);
      }(),
      'Clipboard.getData' when pasted != null => {'text': pasted},
      _ => null,
    },
  );
  return copied;
}

/// The View menu's items in the menu bar, flattened, submenus as
/// themselves.
List<PlatformMenuItem> viewItems(WidgetTester tester) {
  final view = tester
      .widget<PlatformMenuBar>(find.byType(PlatformMenuBar))
      .menus
      .whereType<PlatformMenu>()
      .firstWhere((m) => m.label == 'View');
  Iterable<PlatformMenuItem> items(PlatformMenuItem m) => switch (m) {
    PlatformMenuItemGroup(:final members) => members.expand(items),
    _ => [m],
  };
  return view.menus.expand(items).toList();
}

/// The app on [fake]'s chat `c`, connected, in a window of [size] in
/// [brightness] (the system's unless given), settled: the way most tests
/// open it. Prefs (details shown, the sidebar) stay the caller's to set,
/// since every test starts with them as at launch; a test that opens
/// another chat, or none, or doesn't settle, opens the app itself.
Future<Daemon> openApp(
  WidgetTester tester,
  FakeDaemon fake, {
  Size size = const Size(1700, 900),
  Brightness? brightness,
}) async {
  viewport(tester, size, brightness: brightness);
  final d = await fake.connect(tester);
  d.select('c');
  await tester.pumpWidget(NushiApp(daemon: d));
  await tester.pumpAndSettle();
  return d;
}

/// Takes the app away and disposes [d], so its timers end with the test.
Future<void> closeView(WidgetTester tester, Daemon d) async {
  await tester.pumpWidget(const SizedBox());
  d.dispose();
}

/// Closes [phone] and takes its app away, then lets [wait] pass for the
/// timers that outlive it (a reconnect's backoff).
Future<void> endPhone(
  WidgetTester tester,
  Phone phone, {
  Duration wait = const Duration(seconds: 5),
}) async {
  await phone.close();
  await tester.pumpWidget(const SizedBox());
  await tester.pump(wait);
}

/// A phone on [platform] (unless given, one paired as [pairedRecord] has
/// it, or not paired without [paired]) whose daemon answers through
/// [fake], its app shown, started and pumped a few frames, its chats'
/// drafts kept as the phone keeps them, and no native edge (`PhoneNative`:
/// a native call fails the test, as it would in the browser). Its window
/// is [size] at [ratio] device pixels to one, the system in [brightness]
/// when given, with [insets] (logical pixels) as its safe area when given
/// (an iPhone's are in [iPhones]), and Reduce Motion on while [still] (the
/// MediaQuery's disableAnimations); all as they were after the test.
Future<Phone> startPhone(
  WidgetTester tester,
  Transport fake, {
  Size size = const Size(390, 844),
  double ratio = 2,
  Brightness? brightness,
  EdgeInsets? insets,
  bool still = false,
  bool paired = true,
  PhonePlatform? platform,
}) async {
  viewport(tester, size, ratio: ratio, brightness: brightness);
  if (insets != null) {
    final padding = FakeViewPadding(
      left: insets.left * ratio,
      top: insets.top * ratio,
      right: insets.right * ratio,
      bottom: insets.bottom * ratio,
    );
    tester.view
      ..padding = padding
      ..viewPadding = padding;
  }
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: still);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  native = PhoneNative();
  late final Phone phone;
  phone = Phone(
    platform ?? (PhonePlatform()..saved = paired ? pairedRecord() : null),
    connectTo: (_) =>
        Daemon(transport: fake, remote: true, drafts: phone.drafts),
  );
  await tester.pumpWidget(PhoneApp(phone));
  await phone.start();
  await frames(tester, 8);
  return phone;
}

/// A paired browser: what IndexedDB would hold.
Map<String, Object?> pairedRecord() => {
  'key': Uint8List(32)..[0] = 7,
  'name': 'iPhone',
  'relay': 'wss://relay.example.com',
  'daemon': 'ArJKFXeGeF5z4WCydMz-dOXinj4sE99eMxmb-oJ3qLE',
  'daemonKey': Uint8List(32)..[0] = 9,
};

/// iPhones a phone test runs on, by name: the screen in logical pixels and
/// its safe area's insets (the status bar and the home indicator; on its
/// side, the notch's side too).
const Map<String, ({Size size, EdgeInsets insets})> iPhones = {
  '390': (size: Size(390, 844), insets: EdgeInsets.only(top: 47, bottom: 34)),
  '430': (size: Size(430, 932), insets: EdgeInsets.only(top: 59, bottom: 34)),
  'landscape': (
    size: Size(844, 390),
    insets: EdgeInsets.only(left: 47, right: 47, bottom: 21),
  ),
};

/// Every text shown inside the window's [width]: none runs off its right
/// edge (a row too wide for a narrow window, or one pushed past it).
void expectTextInside(WidgetTester tester, double width) {
  for (final e in find.byType(RichText).evaluate()) {
    final box = e.renderObject! as RenderBox;
    if (!box.hasSize) continue;
    final right = box.localToGlobal(Offset(box.size.width, 0)).dx;
    // An inline widget past its line's ellipsis is cut, and has no place.
    if (right.isNaN) continue;
    expect(right, lessThanOrEqualTo(width + 0.5), reason: '${e.widget}');
  }
}

/// Lets real time pass, pumping between looks, until [done]: for work the
/// test's fake clock doesn't wait for (an isolate's). Fails after [limit].
Future<void> untilReal(
  WidgetTester tester,
  bool Function() done, {
  Duration limit = const Duration(seconds: 10),
}) async {
  const step = Duration(milliseconds: 10);
  for (var waited = Duration.zero; !done(); waited += step) {
    if (waited >= limit) fail('not done after $limit');
    await tester.runAsync(() => Future<void>.delayed(step));
    await tester.pump();
  }
}

/// The window narrowed from [from] to [to] (each 900 high), [check]
/// run at each width laid out, as a point at a time would, at a fraction
/// of the layouts: every 8th width, then every width between two
/// whose widget tree differs (a part folded, a pane gone), where the
/// layout jumps rather than glides. Those are walked in an app [reopen]
/// builds again at [from], so every width is still reached narrowing.
/// Between two that agree the layout only glides, so what goes wrong
/// there (an overflow, a part under another) shows at the narrower one.
Future<void> narrowing(
  WidgetTester tester, {
  required double from,
  required double to,
  required void Function(double width) check,
  required Future<void> Function() reopen,
}) async {
  const height = 900.0;
  const step = 8.0;
  Future<int> at(double w) async {
    viewport(tester, Size(w, height));
    await tester.pump();
    check(w);
    return _treeShape(tester);
  }

  final jumps = <(double, double)>[];
  var wider = from;
  var shape = await at(from);
  while (wider > to) {
    final w = wider - step < to ? to : wider - step;
    final next = await at(w);
    if (next != shape && wider - w > 1) jumps.add((wider, w));
    (wider, shape) = (w, next);
  }
  if (jumps.isEmpty) return;
  await reopen();
  for (final (a, b) in jumps) {
    for (var w = a - 1; w > b; w--) {
      await at(w);
    }
  }
}

/// The widget tree's shape: each element's widget type, in order.
int _treeShape(WidgetTester tester) {
  var hash = 0;
  void visit(Element e) {
    hash = Object.hash(hash, e.widget.runtimeType);
    e.visitChildren(visit);
  }

  tester.binding.rootElement!.visitChildren(visit);
  return hash;
}

/// A chat's file tabs, as each names its file, and its browser tabs, by
/// address.
extension TabNames on ChatState {
  List<String> get fileNames => [for (final f in files.tabs.value) f.path];
  List<String> get browserNames => [
    for (final b in browser.tabs.value) b.address.value,
  ];
}

/// The [Button]s labelled [label], whatever their look.
Finder buttonLabeled(String label) =>
    find.byWidgetPredicate((w) => w is Button && w.label == label);

/// The label of the [Button] that has the keyboard's focus.
String? focusedButton(WidgetTester tester) {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null) return null;
  final button = find.ancestor(
    of: find.byWidget(focused.widget),
    matching: find.byType(Button),
  );
  return button.evaluate().isEmpty
      ? null
      : tester.widget<Button>(button.first).label;
}

import 'package:nushi/alerts/alerts_macos.dart';
import 'package:nushi/composer/clipboard_files_macos.dart';
import 'package:nushi/daemon/app_install_macos.dart';
import 'package:nushi/daemon/login_item_macos.dart';
import 'package:nushi/markdown/mermaid_macos.dart';
import 'package:nushi/native/back_swipe_macos.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/native/desktop_macos.dart';
import 'package:nushi/native/file_mode_macos.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/native/window_drag_macos.dart';
import 'package:nushi/settings/fonts_macos.dart';
import 'package:nushi/spelling/speller_macos.dart';
import 'package:nushi/web/web_views_macos.dart';

export 'package:nushi/native/window_drag_macos.dart' show logMouseRepairs;

/// The Mac's implementation of each native capability (ADR 0097), each
/// over its Swift side in `macos/Runner`.
Native macosNative() => Native(
  alerts: const MacAlertCenter(),
  clipboard: const MacClipboardFiles(),
  conventions: macConventions,
  desktop: const MacDesktop(),
  diagrams: const MacDiagrams(),
  fileModes: const MacFileModes(),
  fonts: const MacFonts(),
  install: MacAppInstall(),
  loginItem: const MacLoginItem(),
  swipes: const MacPageSwipes(),
  web: const MacWebViews(),
  window: const MacWindow(),
  speller: const MacSpeller(),
);

import 'package:nushi/alerts/alerts_linux.dart';
import 'package:nushi/composer/clipboard_files_linux.dart';
import 'package:nushi/daemon/app_install_linux.dart';
import 'package:nushi/daemon/login_item_linux.dart';
import 'package:nushi/native/conventions.dart';
import 'package:nushi/native/desktop_linux.dart';
import 'package:nushi/native/file_mode_linux.dart';
import 'package:nushi/native/native.dart';
import 'package:nushi/native/session_bus_linux.dart';
import 'package:nushi/native/window_drag_linux.dart';
import 'package:nushi/settings/fonts_linux.dart';
import 'package:nushi/spelling/speller_linux.dart';
import 'package:nushi/web/web_views_linux.dart';

/// Linux's implementation of each native capability (ADR 0097, 0104), each
/// over GTK's runner in `linux/runner`, D-Bus, libc or a library of the
/// desktop's (enchant, whose dictionary in the user's language makes the
/// speller, none without it).
Native linuxNative() => Native(
  alerts: LinuxAlertCenter(reachedSessionBus, const LinuxWindow()),
  clipboard: const LinuxClipboardFiles(),
  conventions: linuxConventions,
  desktop: const LinuxDesktop(),
  fileModes: const LinuxFileModes(),
  fonts: const LinuxFonts(),
  install: LinuxAppInstall(),
  loginItem: LinuxLoginItem(),
  web: const LinuxWebViews(),
  window: const LinuxWindow(),
  speller: LinuxSpeller.open(),
);

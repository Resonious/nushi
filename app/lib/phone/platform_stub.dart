import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:nushi/phone/subscription.dart';

/// The browser, in memory: for tests and anything not in a browser.
final class PhonePlatform {
  new();

  /// The on-screen keyboard's height over the app (a test sets it).
  final keyboard = ValueNotifier<double>(0);

  /// What [save] kept.
  Map<String, Object?>? saved;

  /// The push subscription [subscribe] made, as a test sets it up.
  PushSub? sub;
  PushState push = PushState.off;
  bool installed = true;
  bool iPhone = false;

  /// A pairing link the page was opened with.
  String? openedWith;

  /// A pairing link that came while the app ran.
  void Function(String link)? onPairLink;

  /// The chat a notification asked to open.
  void Function(String chat)? onOpenChat;

  Future<Map<String, Object?>?> load() async {
    if (loadFails case final e?) throw e;
    return saved;
  }

  /// What [load] throws (a test sets it): the browser's storage failing.
  Error? loadFails;

  /// How many times [reload] was asked.
  int reloads = 0;

  /// Loads the page again.
  void reload() => reloads++;
  Future<void> save(Map<String, Object?> record) async => saved = record;
  Future<void> clear() async {
    if (clearFails case final e?) throw e;
    saved = null;
    drafts = null;
  }

  /// The chats' drafts as [saveDrafts] kept them.
  String? drafts;
  Future<String?> loadDrafts() async => drafts;
  Future<void> saveDrafts(String? json) async => drafts = json;

  /// What [clear] throws (a test sets it).
  Error? clearFails;

  /// How many times [registerWorker] was asked.
  int workerRegistered = 0;
  Future<void> registerWorker() async => workerRegistered++;

  /// Whether a newer version waits (a test sets it).
  final updateReady = ValueNotifier<bool>(false);
  bool updated = false;
  Future<void> checkForUpdate() async {}
  void applyUpdate() => updated = true;

  /// The page's origin's host.
  String host = 'relay.example.com';

  /// What [reset] and [closeNotifications] were asked.
  bool wasReset = false;
  final closed = <String>[];

  /// The VAPID key the subscription was made with.
  Uint8List? subscribedKey;

  Future<void> reset() async => wasReset = true;
  Future<void> closeNotifications(String chat) async => closed.add(chat);
  Future<Uint8List?> subscribedWith() async =>
      push == PushState.on ? subscribedKey : null;
  Future<PushState> pushState() async => push;

  Future<PushSub?> subscription() async => push == PushState.on ? sub : null;

  Future<PushSub?> subscribe(Uint8List key) async {
    push = PushState.on;
    subscribedKey = key;
    return sub;
  }

  Future<void> unsubscribe() async => push = PushState.off;

  /// Calls [f] when the page shows or hides; a test calls
  /// [visibilityChanged].
  // A method, as the browser's PhonePlatform has it.
  // ignore: use_setters_to_change_properties
  void onVisible(void Function({required bool visible}) f) =>
      visibilityChanged = f;

  /// What [onVisible] was given: the page shown or hidden.
  void Function({required bool visible})? visibilityChanged;

  /// Calls [f] when the network comes back; a test calls [networkBack].
  // A method, as the browser's PhonePlatform has it.
  // ignore: use_setters_to_change_properties
  void onOnline(void Function() f) => networkBack = f;

  /// What [onOnline] was given: the network back.
  void Function()? networkBack;

  /// Calls [f] when the page comes back from the back-forward cache; a
  /// test calls [pageRestored].
  // A method, as the browser's PhonePlatform has it.
  // ignore: use_setters_to_change_properties
  void onResume(void Function() f) => pageRestored = f;

  /// What [onResume] was given: the page restored.
  void Function()? pageRestored;

  /// The browser's history, as a test sees it: each entry's depth, the
  /// first the page's own (the root), and the one it's at.
  final entries = [0];
  int at = 0;

  /// The browser moved to an entry: its depth.
  void Function(int depth)? onEntry;

  /// A screen's entry over the current one (the ones after it go).
  void pushEntry(int depth) {
    entries
      ..removeRange(at + 1, entries.length)
      ..add(depth);
    at++;
  }

  /// How late a [go]'s popstate comes; null, at once (a test sets it: a
  /// page waking from the background is slower).
  Duration? goDelay;

  /// What a browser's `history.go` does: the move, and its popstate after.
  void go(int delta) {
    final to = at + delta;
    if (to < 0 || to >= entries.length) return;
    at = to;
    final landed = entries[at];
    if (goDelay case final d?) {
      Timer(d, () => onEntry?.call(landed));
    } else {
      scheduleMicrotask(() => onEntry?.call(landed));
    }
  }

  /// The browser's back (iOS's edge swipe, Safari's back button): at the
  /// first entry it would leave the page, false here.
  bool back() {
    if (at == 0) return false;
    at--;
    onEntry?.call(entries[at]);
    return true;
  }

  /// The chat a notification asked to open when the app started, if any.
  String? takeOpenChat() => null;
}

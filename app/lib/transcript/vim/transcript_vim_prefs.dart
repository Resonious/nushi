part of 'transcript_vim.dart';

/// The prefs the mode follows while it is on: the setting, turned off,
/// ends it; the bindings changed (Settings › Keyboard shortcuts) redraw
/// the pill, whose Reply and Side chat keys show as bound. A press reads
/// the bindings as they are then, so a change needs nothing more.
extension _Prefs on TranscriptVim {
  /// Starts following them ([on]), or stops.
  void _follow({required bool on}) {
    if (on) {
      vimKeys.addListener(_settingChanged);
      vimBindings.addListener(_changed);
    } else {
      vimKeys.removeListener(_settingChanged);
      vimBindings.removeListener(_changed);
    }
  }
}

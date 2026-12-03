# S4 lanes

Who owns which file while S4 (editing behind the switch, spec C.7.4) is built. Each lane touches only its own files, removes the `skip: 'lane (x)'` of its tests in the commit that makes them pass, and rebases on `sumi-s4`. A file under "Frozen" changes only through the stage's freeze owner. This file is deleted when the stage ends (no `skip: 'lane` left).

Paths: package files under `packages/sumi/`, app files under `app/`.

The web is read-only (decision 4), and the package's widget test folders also run in Chrome (`make test-packages` with Chrome found): a lane that unskips a test with an editable controller outside `test/vm` makes it return early under `kIsWeb` in the same commit (a test's own `skip: kIsWeb` would override its group's lane skip, so it is not set while the lane skip stands).

## Frozen

Package: `lib/src/widget/controller.dart` (the save surface and `attachInput`), `lib/src/widget/code_text.dart` (makes the input client, keeps it in step with focus and mode), `test/support/widget/*` (`editing.dart` is S4's; a lane adds helpers in a file of its own), `test/flutter_test_config.dart`.

App: `lib/settings.dart` (`newCodeEditor`), `lib/edit_buffer.dart`, `test/ime_helpers.dart`.

## (a) input client, IME window, composing (package)

Lib: `lib/src/input/input_client.dart`, `lib/src/state/ime_window.dart`, `lib/src/state/model.dart` (nothing to the worker while composing), `lib/src/render/semantics.dart` (value from `imeWindow`, editable cut and paste), `lib/src/render/painters/composing_painter.dart`, `lib/src/input/gestures.dart` (a press while composing).

Tests: `test/core/ime_window_test.dart`, `test/a11y/semantics_test.dart` (delete the S2 stand-in "selection across lines shows the caret line" when `imeWindow` lands), `test/input/client_config_test.dart`, `test/input/window_test.dart`, `test/input/composing_test.dart`, `test/input/newline_test.dart`, `test/input/geometry_test.dart`, `test/input/delta_fuzz_test.dart`, `test/widget/read_only_flip_test.dart`, `test/highlight/mapping_test.dart`, `test/highlight/whole_text_test.dart`, `test/vm/view/edit_cost_test.dart`, `test/vm/view/long_line_cost_test.dart` (its `lane (a)` group); app `test/sumi_golden_test.dart` (golden 3, images made with `--update-goldens`).

Waiting: 46 test runs in the package (variants counted), 2 in the app.

## (b) key routing, selectors, Linux and Windows maps (package)

Lib: `lib/src/input/key_router.dart` (one function per step of B.9.2, `performCodeSelector`), `lib/src/input/read_only_keys.dart`, `lib/src/input/key_tables.dart` (editing rows mapped to `EditCommand`), `lib/src/input/caret_moves.dart`, `lib/src/input/code_text_keys.dart`.

Tests: `test/input/key_router_test.dart`, `test/input/keys_mac_editable_test.dart`, `test/input/escape_test.dart`, `test/input/keys_linux_test.dart`, `test/input/keys_windows_test.dart`.

Needs: macOS selectors reach `performCodeSelector` only once (a)'s client attaches; edits through a selector need (c)'s `runEdit`. Waiting: 112 test runs (one per row of the macOS table, variants counted).

## (c) commands, undo, clipboard, folds while typing (package)

Lib: `lib/src/input/edit_commands.dart` (`runEdit`), `lib/src/input/kill_buffer.dart`, `lib/src/input/fold_moves.dart`, `lib/src/widget/clipboard.dart` (cut, paste), `lib/src/state/commands.dart` (`moveLines`, `deleteToLineEdge`), `lib/src/state/history.dart`, `lib/src/state/state.dart`.

Tests: `test/core/commands_test.dart`, `test/input/keys_mac_edits_test.dart`, `test/input/keys_pc_edits_test.dart`, `test/input/clipboard_test.dart`, `test/input/fold_behaviour_test.dart`.

Needs: key tests need (b)'s routing, and on macOS (a)'s client; typed text needs (a). Waiting: 54 test runs.

## (d) FileEdit on the seam (app)

Lib: `lib/file_edit.dart`, `lib/file_text.dart`, `lib/merge_lines.dart` (`mergeLineEdits`, counting `mergeRuns`), `lib/file_view.dart` (the engine picked when a `FileEdit` is made), `lib/re_edit_buffer.dart`, `lib/code_edit_buffer.dart`, `lib/settings_appearance.dart` (the "New code editor" row), `docs/adr/0096-*.md` (amendment), `docs/wiki/` Files page. FileCodec's chunked encoder for `rawChunks` (W1, K12) lives in `file_text.dart`.

Tests: `test/edit_switch_test.dart`, `test/file_edit_sumi_test.dart`, `test/file_text_test.dart`, `test/re_edit_buffer_test.dart`.

Needs: the package lanes for typing in `file_edit_sumi_test`; the editable view of (e) to show. Waiting: 14 test runs.

## (e) app keys, focus checks, go to line, onEscape (app)

Lib: `lib/sumi_view.dart` (editable path, `passing` moved here), `lib/source_editor.dart` (`passing` re-exported until S6), `lib/acts.dart` (`actKeyTaken`; Comment and Go to line Acts), `lib/type_to_box.dart` (`_passes`), `lib/key_rules.dart`, `lib/files_pane.dart` (`collapseFilesPane`), `lib/sumi_keys.dart`, `lib/composing.dart`, new `lib/go_to_line.dart` (not made yet).

Tests: `test/go_to_line_test.dart`, `test/sumi_edit_keys_test.dart`, `test/sumi_edit_view_test.dart`, `test/sumi_keys_test.dart`.

Needs: (d)'s `FileEdit` on the seam to open the editable view. Waiting: 9 test runs.

## (f) test variants, the driver helper, known differences (app, after (d))

Tests: `test/file_edit_helpers.dart` (the driver helper of both engines, `onMacEngines`), `test/sumi_edit_helpers.dart` (folded into the driver helper), `test/edit_differences_test.dart`, and the S4 rows of C.4.6 under both engines: `test/file_edit_test.dart`, `test/file_edit_saves_test.dart`, `test/file_edit_large_test.dart`, `test/tab_indent_test.dart`, `test/editor_find_test.dart`, `test/keys_linux_test.dart`, `test/files_expand_test.dart`, and the editor halves of `test/tab_stops_test.dart`, `test/whitespace_marks_test.dart`, `test/code_ink_renders_test.dart`, `test/change_marks_test.dart`, `test/blame_test.dart`, `test/file_places_test.dart`, `test/scroll_past_end_test.dart`; `editor_find_big_test` and `editor_find_cost_test` bounds moved to `find_marks_test` and K11, K16 on the new engine (`test/find_marks_test.dart`).

Waiting: 3 test runs written here; the variant runs come with the helper.

## The finishing step

`test/vm/view/long_line_cost_test.dart`'s `lane (finish)` group (K24: typing, Backspace, arrows, word moves and deletes, double-click in a 2 MB line needs (a), (b) and (c)). Waiting: 2 test runs. Then the stage's gate: no `skip: 'lane` left, this file deleted.

# S3 lanes

Stage S3 of the sumi package, folding in the read-only view (spec C.7.3). The freeze put the seams in place and wrote every gate test; each lane fills only the files listed for it, and removes the `skip: 'lane (x)'` of its own tests in the commit that makes them pass. Lanes run in parallel, each in its own worktree, rebased on the `sumi-s3` branch. No lane uses `git stash`. This file goes at the end of the stage.

## Lane (a): the package's fold view

Chevrons, the chip, the hover tint, chevron and chip presses, the fold keys, moves over a fold, the chip row and the Fold all anchor.

| Kind | Files |
|---|---|
| Lib (seams to fill) | `lib/src/render/fold_geometry.dart`, `lib/src/render/fold_hit.dart`, `lib/src/render/painters/fold_chevron_painter.dart`, `lib/src/render/painters/chip_painter.dart`, `lib/src/render/painters/fold_hover_painter.dart` |
| Lib (to change) | `lib/src/input/gestures.dart` (chevron and chip presses, hover, the `click` pointer, tooltips), `lib/src/input/caret_moves.dart` and `lib/src/input/text_rows.dart` (a fold is one unit), `lib/src/input/read_only_keys.dart` and `lib/src/input/key_tables.dart` (fold and unfold, numpad, Shift with `=`), `lib/src/render/rows_layout.dart` (the chip row), `lib/src/render/scroll/*` (a hidden anchor gives its y to its header). Any other file under `packages/sumi/` it needs: no other lane touches the package |
| Package tests | `test/view/fold_view_test.dart`, `test/view/fold_gutter_test.dart`, `test/gestures/gutter_tap_test.dart`, `test/input/fold_behaviour_test.dart`, `test/input/keys_mac_test.dart`, `test/input/keys_linux_test.dart`, `test/vm/view/fold_cost_test.dart`, `test/support/widget/folds.dart` |
| App | `app/test/sumi_golden_test.dart` (golden 6) and its new `app/test/goldens/sumi_fold_light.png`, `sumi_fold_dark.png` |
| Docs | `docs/design.md`: the fold column's exception line (painted, no focus, no button semantics; keys ⌥⌘[ and ⌥⌘]), beside the change-mark gutter's (spec B.8.2) |

Waiting: 18 tests (B-FOLD-4 and 5, 7, the chevron and chip clicks, the arrows over a fold, B-FOLD-8, K9, golden 6 light and dark).

## Lane (b): kept folds and the relaunch

| Kind | Files |
|---|---|
| App lib | `app/lib/file_folds.dart` (its bodies), `app/lib/settings.dart` (`fileFoldsKept`, already declared and in `chatPrefs`), `app/lib/main.dart` (`keepFileFolds(d)` beside `keepFilePlaces` at `:155` and `:168`) |
| App tests | `app/test/file_folds_test.dart`, `app/test/same_screen_test.dart` |
| Docs | `docs/agents/conventions.md` (the kept-files list gains `file_folds.dart`), the ADR 0027 amendment (`fileFolds`) |

Waiting: 7 tests (bounds, re-anchor by hash, the body hash tie, 300 a file, 50 chats and 64 KiB, a tab closing, pretty JSON; the same-screen fold row).

## Lane (c): keys, menu rows, folded-row marks

| Kind | Files |
|---|---|
| App lib | `app/lib/sumi_keys.dart` (`codeTextKeys`, the `foldKey` and `unfoldKey` Cmds with their Linux forms), `app/lib/acts.dart` (Fold and Unfold Acts, View group, settable ids `fold` and `unfold`), `app/lib/sumi_menu.dart` (Fold all, Unfold all), `app/lib/change_mark_column.dart` (a folded row's strongest mark, a press unfolds then opens the card), `app/lib/app_actions.dart` (the palette's Fold all and Unfold all), `app/lib/key_rules.dart` if a refusal needs it |
| App tests | `app/test/sumi_keys_test.dart` (its `lane (c)` group), `app/test/sumi_menu_test.dart`, `app/test/change_marks_test.dart` |
| Docs | the ADR 0131 amendment (marks on a folded row) |

Waiting: 5 tests.

## The finishing step

After (a), (b) and (c): `app/test/sumi_keys_test.dart`'s `lane (finish)` group (2 tests: the fold keys in a focused code view on macOS and Linux, and a chosen key, which need the package's fold commands and the app's bindings); the wiki's Files page; a grep for `skip: 'lane` (only the two `lane (j)` tests may stay); renders at about 1,700 and 720 wide looked at; this file deleted.

## Already green at the freeze (not skipped)

B-FOLD-1, B-FOLD-6's goTo, reveal and host selection, copy and re-read rows, B-API-8's fold rows, B-API-9, K10, K23's read-only part, and Ctrl+Shift+[ reaching the app from a code view on Linux. Each lane keeps them green.

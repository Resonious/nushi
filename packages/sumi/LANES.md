# Stage S2 lanes

Who owns which file during stage S2 (spec C.7.2). Lanes work in their own
worktrees and touch only their files; a test's `skip: 'lane (x)'` comes off
in the commit that makes it pass. This file is deleted at the end of the
stage, with the last skip.

**Frozen, no lane edits them:** `lib/sumi.dart`; `lib/src/widget/`
`code_text.dart`, `controller.dart`, `theme.dart`, `host.dart`,
`code_place.dart`, `stats.dart`; `lib/src/input/code_text_keys.dart`,
`kill_buffer.dart`; `lib/src/render/` `render_code_text.dart`,
`content_picture.dart`, `code_text_element.dart`, `overlay_children.dart`,
`frame.dart`; `lib/src/layout/line_measurer.dart`, `stub_measurer.dart`;
`lib/src/highlight/span_lookup.dart`; the painters of later stages
(`fold_hover_painter.dart`, `chip_painter.dart` at S3,
`composing_painter.dart` at S4); everything under `test/support/`,
`test/vm/support/`, `test/fonts/` and `test/flutter_test_config.dart`. In a
lane's own files the signatures are frozen too; the bodies are the lane's.

A lane adds new files only in its own folder below, and new test helpers in
a new file of its own beside its tests.

## (a) LineLayout, the cache, tabs and specials, long lines

16 tests waiting.

- lib: `lib/src/layout/line_layout.dart`, `layout_cache.dart`,
  `code_metrics.dart`, `lib/src/render/painters/plain_text_painter.dart`;
  new files under `lib/src/layout/`.
- test: `test/layout/locale_test.dart`, `display_line_test.dart`,
  `layout_cache_test.dart`; `test/view/text_scale_test.dart`;
  `test/widget/theme_test.dart`; `test/vm/layout/strut_test.dart`,
  `metrics_test.dart`, `wrap_test.dart`, `caret_geometry_test.dart`;
  `test/vm/view/long_line_cost_test.dart`; `test/vm/fonts_cover_test.dart`.
- Also: the CJK subset in `test/fonts/` (see `test/fonts/SOURCES`), which
  every CJK width test waits on.

## (b) Rows, scrolling, the anchor, reveal, goTo, the scrollbar

17 tests waiting.

- lib: `lib/src/render/rows_layout.dart`, `lib/src/widget/view_place.dart`,
  `scroll_frame.dart`; new files under `lib/src/render/scroll/`.
- test: `test/view/wrap_toggle_test.dart`, `scroll_clamp_test.dart`,
  `reveal_test.dart`, `place_test.dart`;
  `test/widget/controller_lifetime_test.dart`, `replace_all_test.dart`,
  `geometry_api_test.dart`; `test/vm/view/resize_cost_test.dart`,
  `long_line_scroll_test.dart`, `scroll_cost_test.dart`,
  `jump_cost_test.dart`, `open_cost_test.dart`, `replace_cost_test.dart`.
- Waits on: (c)'s ⌘↓ for one half of `jump_cost_test`.

## (c) Selection, gestures, read-only keys, copy, hits, semantics

98 tests waiting on the VM (the key tables' rows each count), and 1 more
in Chrome (`web_test`).

- lib: `lib/src/input/read_only_keys.dart`, `gestures.dart`;
  `lib/src/render/hit.dart`, `semantics.dart`;
  `lib/src/widget/clipboard.dart`, `caret_blink.dart`;
  `lib/src/render/painters/selection_painter.dart`, `caret_painter.dart`,
  `current_line_painter.dart`; new files under `lib/src/input/`.
- test: every file under `test/input/`, `test/gestures/` and `test/a11y/`;
  `test/render/caret_test.dart`, `selection_test.dart`;
  `test/widget/scope_test.dart` (runs already), `copy_test.dart`,
  `web_test.dart`.
- Waits on: the core's `imeWindow` (S1 lane (j)) for B-A11Y-5;
  `semantics.dart` carries the stand-in until then.

## (d) Gutter, mark, ink, whitespace, special and guide painters

18 tests waiting.

- lib: `lib/src/render/gutter_layout.dart`;
  `lib/src/render/painters/background_painter.dart`, `mark_painter.dart`,
  `guide_painter.dart`, `ink_painter.dart`, `whitespace_painter.dart`,
  `gutter_painter.dart`; new files under `lib/src/render/paint/`.
- test: `test/render/paint_order_test.dart`, `gutter_test.dart`,
  `ink_on_fill_test.dart`, `whitespace_test.dart`, `guides_test.dart`;
  `test/widget/mark_source_test.dart`, `rebuild_test.dart`;
  `test/vm/render/ink_cost_test.dart`.
- Waits on: (a)'s ink paragraphs for the ink tests; (c)'s selection and
  caret painters for `paint_order_test`.

## (e) The span scheduler

10 tests waiting.

- lib: `lib/src/highlight/highlight_scheduler.dart`; new files under
  `lib/src/highlight/` (pure Dart, PK1).
- app (new, after (f) adds the `sumi` dependency): `app/lib/syntax_spans.dart`
  and `app/test/syntax_spans_test.dart`.
- test: every file under `test/highlight/`; `test/widget/notify_test.dart`;
  `test/vm/view/edit_cost_test.dart`.

## (f) App host files against the frozen API

No test of this lane is in the tree yet: its tests import the host files
it creates, so they arrive with them, skip-free.

- app lib (new): `app/lib/sumi_view.dart`, `sumi_find.dart`,
  `sumi_menu.dart`, `sumi_theme.dart`, `find_marks.dart`,
  `change_mark_column.dart`, `blame_column.dart`.
- app lib (changed): `app/pubspec.yaml` (`sumi: path: ../packages/sumi`),
  `app/lib/file_places.dart` (`placeOpening`, `followPlace`,
  `leavePlace`).
- app test (new): `app/test/shown_source.dart`, `sumi_theme_test.dart`,
  `find_marks_test.dart`,
  `change_mark_column_test.dart`, `blame_column_test.dart`,
  `sumi_view_test.dart`, `sumi_menu_test.dart`, `sumi_scrollbar_test.dart`;
  changed `app/test/flutter_test_config.dart` (`startAfresh` sets a fresh
  `SyncExecutor`).

## The swap (one agent, after every lane)

- app: `app/lib/preview.dart` (the `!kIsWeb && codeTextReadOnly` branch),
  `app/lib/source_spans.dart` (`onFills` deleted), the re-pointed tests of
  C.4.6's S2 rows under `ValueVariant({true, false})`, the `onFills` cases
  of `source_spans_test.dart`, `app/test/sumi_golden_test.dart` (goldens
  1, 2, 4, 5, 7, 8, 9, B-PAINT-5, B-HL-9), the package's ADR (0156), the
  ADR 0152 amendment and the wiki's Files page; then this file goes.

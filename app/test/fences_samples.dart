// Invented messages that put a fenced block inside another one, as a reply
// pasted into a block of one's own makes them, for the fences tests.

/// (a) An outer block holding a block with a language.
const nestedWithLanguage =
    '```\n'
    'The oven needs a timer:\n'
    '```go\n'
    'func bake() { oven.Heat(220) }\n'
    '```\n'
    'Then let the loaf cool.\n'
    '```';

/// (b) Two inner blocks.
const nestedTwice =
    '```\n'
    'First the dough:\n'
    '```go\n'
    'knead(flour)\n'
    '```\n'
    'Then the glaze:\n'
    '```css\n'
    '.bun { color: gold; }\n'
    '```\n'
    'Done.\n'
    '```';

/// (c) An inner block with no language: bare fences each end.
const nestedBare =
    '```\n'
    'The recipe:\n'
    '```\n'
    'flour 500g\n'
    'water 350g\n'
    '```\n'
    'Knead well.\n'
    '```';

/// (d) Inline code with one and two backticks.
const inlineTicks = '```\nUse `rise()` and ``knead(`dough`)`` here.\n```';

/// (e) A line of four backticks inside a block of three.
const fourTicks = '```\nA fence looks like\n````\nthis line.\n```';

/// (f) Backtick fences inside tilde ones, and tildes inside tildes.
const tildesOutside = '~~~\n```go\nfunc bake() {}\n```\n~~~';
const tildesInside = '~~~\nTray notes:\n~~~yaml\ntrays: 4\n~~~\nCool.\n~~~';

/// (h) The nested block indented in a list item.
const nestedInList =
    '1. Mix:\n'
    '   ```\n'
    '   Notes:\n'
    '   ```go\n'
    '   mix(a, b)\n'
    '   ```\n'
    '   Rest.\n'
    '   ```\n'
    '2. Bake.';

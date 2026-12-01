/// One matcher and one sliced search for every find in Nushi's app, on
/// plain text, knowing no widget (ADR 0152): a [Query] finds typed text
/// case aside, a [Search] looks through a [Haystack]'s segments a slice at
/// a time between frames, keeping its hits packed ([PackedHits]), and
/// [countWords] says how far the find has come, as the bar shows it.
library;

import 'dart:async';
import 'dart:collection';

import 'package:meta/meta.dart';

part 'src/count.dart';
part 'src/hits.dart';
part 'src/query.dart';
part 'src/search.dart';

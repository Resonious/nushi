import 'package:sumi/src/highlight/span_lookup.dart';
import 'package:sumi/src/layout/line_measurer.dart';
import 'package:sumi/src/layout/stub_measurer.dart';
import 'package:sumi/src/state/model.dart';

/// The measurer a render box lays out [model]'s lines with, drawing
/// [spans]: `LineLayout` over the box's own `LayoutCache` (B.3.1), so the
/// box never names an implementation. Each call makes a new measurer and
/// cache, owned and disposed by its box.
// Stub until lane (a): measures by cells, builds no paragraph.
LineMeasurer newLineMeasurer(CodeModel model, SpanLookup spans) =>
    StubMeasurer(model);

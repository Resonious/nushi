import 'package:sumi/src/fold/profiles.dart';
import 'package:sumi/src/state/state.dart';

/// Toggles line comments on the lines the selection covers (A-D18): when
/// every non-blank covered line starts (after its indent) with the
/// profile's line comment token, removes it and one following space; else
/// inserts the token and a space at the smallest indent of those lines.
/// Blank lines are untouched. A profile with no line comment wraps each
/// line in its block comment pair; with neither, null. Event `comment`,
/// one undo step.
Transaction? toggleLineComment(CodeState s, LanguageProfile profile) =>
    throw UnimplementedError();

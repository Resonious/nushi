import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:markdown_view/src/streaming_markdown.dart';
import 'package:markdown_view/src/tags.dart';

// Marks in the render tree of what drawn Markdown was made from, read only
// when a selection is copied: a copy as Markdown parses a body's text again
// and matches its laid-out paragraphs to that parse, and these say which
// text, which choices, and which parts of it are not prose. A mark lays
// out and paints nothing of its own.

/// What a [MarkdownSource]'s body is of its message.
enum MarkdownSourceKind {
  /// A finished message, whole.
  whole,

  /// A finished group of blocks of a message still streaming in.
  piece,

  /// The open end of a message still streaming in, healed (its marks in).
  tail,
}

/// Marks [child], one Markdown body, with the text it parsed ([data]: its
/// nested fences widened, a tail healed) and what it was built with.
class MarkdownSource extends SingleChildRenderObjectWidget {
  /// [child] marked as built from [data] with [config].
  const new({
    required this.data,
    required this.config,
    required this.kind,
    required Widget super.child,
    super.key,
  });

  /// The text the body parsed.
  final String data;

  /// What the body was parsed and built with.
  final MarkdownConfig config;

  /// What the body is of its message.
  final MarkdownSourceKind kind;

  @override
  RenderMarkdownSource createRenderObject(BuildContext context) =>
      RenderMarkdownSource(data, config, kind);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMarkdownSource renderObject,
  ) => renderObject
    ..data = data
    ..config = config
    ..kind = kind;
}

/// [MarkdownSource]'s render object: its child as it is, and what it marks.
class RenderMarkdownSource extends RenderProxyBox {
  /// The mark of a body built from [data] with [config].
  new(this.data, this.config, this.kind) : super(null);

  /// The text the body parsed.
  String data;

  /// What the body was parsed and built with.
  MarkdownConfig config;

  /// What the body is of its message.
  MarkdownSourceKind kind;
}

/// Marks [child] as drawing [element] of its body's parse, something not
/// prose: a code block, an image, a link's chip, a piece of a file's link
/// (all pieces of one path share its element), a heading's mark, the
/// caret. Whatever it draws, its text is not matched as the body's.
class MarkdownAtom extends SingleChildRenderObjectWidget {
  /// [child] marked as drawing [element].
  const new(this.element, {required Widget super.child, super.key});

  /// The element of the parse it draws.
  final md.Element element;

  @override
  RenderMarkdownAtom createRenderObject(BuildContext context) =>
      RenderMarkdownAtom(element);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMarkdownAtom renderObject,
  ) => renderObject.element = element;
}

/// [MarkdownAtom]'s render object: its child as it is, and its element.
class RenderMarkdownAtom extends RenderProxyBox {
  /// The mark of something drawing [element].
  new(this.element) : super(null);

  /// The element of the parse it draws.
  md.Element element;

  /// Whether it draws an image, Markdown's or HTML's: within a line, as its
  /// words when it can't be shown.
  bool get image => element.tag == 'img' || element.tag == htmlImageTag;
}

/// Marks [child] as drawing [code] (a code block's, its tabs as written):
/// the paragraphs under it show [code] with each tab as four spaces, its
/// lines split among them in order when it is still streaming in.
class MarkdownCodeText extends SingleChildRenderObjectWidget {
  /// [child] marked as drawing [code].
  const new(this.code, {required Widget super.child, super.key});

  /// The code as written.
  final String code;

  @override
  RenderMarkdownCodeText createRenderObject(BuildContext context) =>
      RenderMarkdownCodeText(code);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMarkdownCodeText renderObject,
  ) => renderObject.code = code;
}

/// [MarkdownCodeText]'s render object: its child as it is, and its code.
class RenderMarkdownCodeText extends RenderProxyBox {
  /// The mark of code drawing [code].
  new(this.code) : super(null);

  /// The code as written.
  String code;
}

/// The element a Markdown image (`![alt](src "title")`) is marked with
/// where it is drawn: the image builder gets only its address, title and
/// alt text, so the mark is made from them, and a parse's image is
/// compared through the same ([imageAtomOf]).
md.Element imageAtom(Uri uri, String? title, String? alt) =>
    md.Element.empty('img')
      ..attributes['src'] = uri.toString()
      ..attributes['alt'] = alt ?? ''
      ..attributes['title'] = title ?? '';

/// [image] (an `img` of a parse) as [imageAtom] marks it where it's drawn,
/// or null where nothing is drawn for it (an address that doesn't parse).
/// The image's address is read as flutter_markdown_plus reads it: up to
/// a `#`, whose rest gives a size.
md.Element? imageAtomOf(md.Element image) {
  final uri = Uri.tryParse((image.attributes['src'] ?? '').split('#').first);
  if (uri == null) return null;
  return imageAtom(uri, image.attributes['title'], image.attributes['alt']);
}

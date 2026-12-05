import 'dart:async';

import 'package:flutter/services.dart';
import 'package:nushi/chats/chat_colors.dart';
import 'package:nushi/controls/folder_button.dart';
import 'package:nushi/controls/widgets.dart';
import 'package:nushi/daemon/daemon.dart';
import 'package:nushi/flutter_ui.dart';
import 'package:nushi/projects/project_tile.dart';
import 'package:nushi/projects/tile_crop.dart';
import 'package:nushi/projects/tile_framer.dart';
import 'package:nushi/projects/tile_frames.dart';
import 'package:nushi/projects/tile_images.dart';
import 'package:nushi/projects/tile_look.dart';
import 'package:nushi/projects/tile_picture.dart';
import 'package:nushi/projects/tile_trimmer.dart';
import 'package:nushi/settings/settings.dart';
import 'package:nushi/theme/theme.dart';

/// Change tile…, from a project's menu: an image of the user's own, an
/// emoji or one or two characters, and a color for [folder]'s tile, which
/// then shows them rather than the repository's icon ([projectTiles]).
/// [color] is the tile's place in the sidebar's colors while none is
/// chosen.
Future<void> changeTile(
  BuildContext context,
  Daemon daemon,
  String folder, {
  required int color,
}) => showDialog<void>(
  context: context,
  builder: (_) =>
      ChangeTileDialog(daemon: daemon, folder: folder, color: color),
);

/// The dialog of [changeTile]: the tile as it will be, a field for its
/// mark, the eight colors, and Choose image… (the system's panel: a PNG,
/// JPEG, GIF or WebP, checked as it's picked; one that can't be taken is
/// said in a line, and what was there stays), with Remove image, its
/// framing ([TileFramer]) and, for an animated one, its trim
/// ([TileTrimmer]) once there's one. Save keeps them, the image as
/// a copy in Nushi's data (`tile_images.dart`) and its framing beside its
/// name; Cancel keeps nothing, a picked image included.
/// Reset puts the tile back as it is by itself (the repository's icon,
/// else its initials).
class ChangeTileDialog extends StatefulWidget {
  const new({
    required this.daemon,
    required this.folder,
    required this.color,
    super.key,
  });

  final Daemon daemon;
  final String folder;
  final int color;

  @override
  State<ChangeTileDialog> createState() => _ChangeTileDialogState();
}

class _ChangeTileDialogState extends State<ChangeTileDialog> {
  late final TileLook _before =
      projectTiles.value[widget.folder] ?? const TileLook();
  late final _mark = TextEditingController(text: _before.mark);
  late ChatColor? _color = ChatColor.named(_before.color);

  /// The stored image it keeps ('' once removed, or with none), and one
  /// picked here and not stored yet, which comes before it.
  late String _image = _before.image;
  late TileCrop? _crop = _before.crop; // its framing; null for the middle
  PickedImage? _picked;
  int _picks = 0;
  TileFrames? _frames; // the image decoded to frame and trim; its trim
  String? _refused; // why the last file picked wasn't taken

  String get _pickedKey => 'picked:${widget.folder}:$_picks';

  @override
  void dispose() {
    _frames?.dispose();
    forgetPicture(_pickedKey);
    _mark.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    final file = await pickTileImage();
    if (file == null || !mounted) return;
    try {
      final picked = await readTileImage(file.path);
      if (!mounted) return;
      forgetPicture(_pickedKey);
      setState(() {
        _picks++;
        _picked = picked;
        _crop = null;
        _refused = null;
      });
    } on TileImageRefused catch (e) {
      if (mounted) setState(() => _refused = e.why);
    }
  }

  void _removeImage() => setState(() {
    _picked = null;
    _image = '';
    _crop = null;
    _refused = null;
  });

  TilePicture? get _picture => switch (_picked) {
    final p? => TilePicture.picked(_pickedKey, p.bytes),
    null => null,
  };

  /// The image it has, picked or stored, to frame.
  TilePicture? get _framed =>
      _picture ?? (_image.isEmpty ? null : TilePicture.stored(_image));

  /// [picture] decoded to frame and trim: once for each image, with the
  /// stored trim for the stored image, none for another.
  TileFrames? _framesOf(TilePicture? picture) {
    if (_frames?.picture.key == picture?.key) return _frames;
    // Let go once the views of it are gone.
    final before = _frames;
    WidgetsBinding.instance.addPostFrameCallback((_) => before?.dispose());
    _frames = null;
    if (picture == null) return null;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final frames = TileFrames(
      picture,
      side: (TileFramer.size * ratio * TileFramer.detail).ceil(),
      thumbSide: (TileTrimmer.height * ratio).ceil(),
      trim: picture.key == _before.image ? _before.trim : null,
    );
    // Once it's decoded, the trimmer if it has frames to trim.
    unawaited(frames.load().then((_) => mounted ? setState(() {}) : null));
    return _frames = frames;
  }

  /// As many characters as a tile shows, an emoji one. What's entered
  /// into a full field takes the place of what was there (an emoji from a
  /// picker over the two letters), where refusing it looked like a field
  /// that takes no emoji.
  static final _lettersOnly = RegExp(r'^[\p{L}\p{N}\s]*$', unicode: true);

  static TextEditingValue _fit(TextEditingValue old, TextEditingValue now) {
    if (now.text.trim().characters.length <= 2) return now;
    final (from, to) = (old.selection.start, now.selection.end);
    final entered = from >= 0 && to > from && to <= now.text.length
        ? now.text.substring(from, to)
        : now.text;
    // A third letter is still refused: typing on doesn't wipe the two.
    if (_lettersOnly.hasMatch(entered.trim())) return old;
    final kept = tileMark(entered);
    return TextEditingValue(
      text: kept,
      selection: TextSelection.collapsed(offset: kept.length),
    );
  }

  TileLook get _look => TileLook(
    mark: tileMark(_mark.text),
    color: _color?.name ?? '',
    image: _image,
    crop: _crop,
    trim: _frames?.trim,
  );

  /// Keeps what's set: a picked image is copied into Nushi's data only
  /// now, and the one it replaces deleted ([setProjectTile]).
  void _save() {
    final look = _look;
    try {
      setProjectTile(widget.folder, switch (_picked) {
        final p? => TileLook(
          mark: look.mark,
          color: look.color,
          image: keepTileImage(p),
          crop: look.crop,
          trim: look.trim,
        ),
        null => look,
      });
    } on Object {
      setState(() => _refused = 'That image couldn’t be kept.');
      return;
    }
    Navigator.pop(context);
  }

  void _reset() {
    setProjectTile(widget.folder, const TileLook());
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = NushiTheme.of(context);
    final t = theme.t;
    final name = folderParts(widget.folder).$1;
    final frames = _framesOf(_framed);
    final look = _look;
    return nushiDialog(
      'Change tile',
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 16,
        children: [
          // As it will be: with nothing set, the tile as it is by itself.
          ListenableBuilder(
            listenable: widget.daemon.projectIcons,
            builder: (context, _) => ProjectTile(
              key: const Key('tile preview'),
              name: name,
              color: widget.color,
              look: look,
              icon: widget.daemon.projectIcons.of(widget.folder),
              picture: _picture,
            ),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                SizedBox(
                  width: 180,
                  child: TextField(
                    controller: _mark,
                    autofocus: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      hintText: 'Emoji or two letters',
                    ),
                    inputFormatters: const [
                      TextInputFormatter.withFunction(_fit),
                    ],
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _save(),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: [
                    Swatch(
                      color: null,
                      tooltip: 'No color',
                      selected: _color == null,
                      onTap: () => setState(() => _color = null),
                    ),
                    for (final c in ChatColor.values)
                      Swatch(
                        color: c.ink(t),
                        tooltip: c.label,
                        selected: _color == c,
                        onTap: () => setState(() => _color = c),
                      ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Button(
                      label: 'Choose image…',
                      // design: the system's panel asks, the user (ADR 0153)
                      onPressed: () => unawaited(_choose()),
                    ),
                    if (_picked != null || _image.isNotEmpty)
                      Button(
                        label: 'Remove image',
                        kind: ButtonKind.quiet,
                        onPressed: _removeImage,
                      ),
                  ],
                ),
                if (frames != null) ...[
                  TileFramer(
                    frames: frames,
                    crop: _crop,
                    fill: ChatColor.named(look.color)?.ink(t) ?? t.lifted,
                    onChanged: (crop) => setState(() => _crop = crop),
                  ),
                  if (frames.loaded && frames.count > 1)
                    TileTrimmer(
                      frames: frames,
                      onChanged: () => setState(() {}),
                    ),
                ],
                if (_refused case final why?)
                  Text(why, style: theme.ui(t.crashed, size: 12)),
                Text(
                  'For $name. Unset, it’s the repository’s icon or its '
                  'initials.',
                  style: theme.ui(t.textMuted, size: 12),
                ),
              ],
            ),
          ),
        ],
      ),
      [
        Button(label: 'Reset', onPressed: _before.isEmpty ? null : _reset),
        Button(label: 'Cancel', onPressed: () => Navigator.pop(context)),
        Button(label: 'Save', kind: ButtonKind.primary, onPressed: _save),
      ],
    );
  }
}

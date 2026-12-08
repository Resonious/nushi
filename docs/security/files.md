# Files and folders

How Nushi reads files someone else chose, project icons and tile images, editing in the preview, and scratch folders.

Back to the [security notes](../security.md): the trust model, the other pages and how to add an entry.

### Files someone else chose

The daemon reads files that a repository, a skill author, a model or a background shell put in place. A crafted file could be a link, a fifo, a device or huge, to hang the daemon or fill its memory.

- **Reads:** these files, all through `internal/regularfile`:
  - a repository's settings
  - a skill
  - a file a model names
  - a background shell's output, only at the path below, its last 64 KiB
  - a folder's `.git` file and the worktree record it names, read for the trust key at 64 KiB
- **Reads:** the background shell's output path, as Claude names it:
  ```
  <tmp>/claude-<uid>/<project>/<session>/tasks/<id>.output
  ```
  `<tmp>` is `$CLAUDE_CODE_TMPDIR` as the daemon has it, or else `/tmp`.
- **Limits:**
  - Only a regular file.
  - It is checked before the open, and again on the open file.
  - A fifo isn't waited on. A device isn't opened.
  - A link is followed only where the agent follows one.
  - Each kind has a size cap:

    | File | At most |
    | --- | --- |
    | Agents' settings | 64 MiB |
    | A `SKILL.md` | 4 MiB |
    | A write's old text | 1 MB |
    | A preview | 5 MB |
    | A background shell's output | its last 64 KiB |
    | A `.git` file and its worktree record | 64 KiB |

  - A file that grows past its cap while read is refused, not cut.
  - Codex's `config.toml` is refused past 64 MiB the same way. It is never cut and decoded.
- **See:** [`internal/regularfile`](../../internal/regularfile/regularfile.go).

### A folder's files for the trust card

What a folder brings Codex, Ante, omp and opencode is read for the trust card by one walk. A huge folder could make that walk slow or large, so it stops at fixed caps.

- **Reads:** each file in the folder whole, for its hash.
- **Limits:**
  - At most 4,096 files, folders and links.
  - At most 64 MiB in all.
  - Past either cap the walk stops. The card's last row says the rest wasn't read.
  - Such a folder can't be remembered. It asks every time.
  - A file over 256 KiB is hashed and named. None of its text is kept.
- **See:** [`internal/folderfiles`](../../internal/folderfiles/folderfiles.go).

### A project's icon

For a project's tile in the Mac's sidebar, the daemon reads one small image out of the project's folder. That folder is a repository anyone may have written, so the file could be a link, a fifo, huge or not an image at all.

- **Reads:** one file from a fixed list of paths in the folder. The client names only the folder, an absolute path.
  ```
  icon
  logo
  .github/icon
  .github/logo
  assets/icon
  assets/logo
  docs/images/logo
  build/icon
  src-tauri/icons/icon
  public/icon
  public/logo
  public/favicon
  static/favicon
  web/favicon
  app/web/favicon
  ```
  - Each path is tried as `.png`, then `.jpg`.
  - Then the PNGs of `Assets.xcassets/AppIcon.appiconset`, alone or under `macos/Runner` or `app/macos/Runner`.
  - At most 64 names of each icon set are looked at.
- **Sends:** the image's bytes to the app. The type sent is the bytes' type, not the name's.
- **Limits:**
  - Read through `os.Root` and `internal/regularfile`.
  - Only a regular file inside the folder.
  - No link is followed, not even one that stays inside the folder.
  - A fifo or device is never opened.
  - An icon set is used only when `Lstat` shows a folder, not a link.
  - An icon set is opened as a folder that never waits.
  - 256 KiB at most. A larger file is passed over, not cut.
  - The first bytes must be a PNG's or a JPEG's.
  - The header must say 32 to 1,024 pixels a side.
  - It must be no more than half again as wide as high.
  - The header is read by `internal/imagesize`. Nothing is decoded in the daemon.
  - No SVG: it is a document, with its author's links and scripts.
  - No ICO.
  - The app draws the bytes with Flutter's own decoder, scaled into a tile.
  - If the bytes don't decode, the app shows the project's initials.
  - The app asks once per folder. It keeps the answer in memory until it quits, never on disk.
  - Nothing of the image is logged.
  - The folder isn't checked against a list of the sidebar's projects. The daemon doesn't know them; the app keeps them.
  - So the call is in `macOnly`. One guard, `api.serve`, refuses it on any server but the local socket's.
  - On the local socket, `ListFiles` and `GetFile` already read any folder.
- **See:** [ADR 0112](../adr/0112-project-tiles.md), `GetProjectIcon`, [`internal/projecticon`](../../internal/projecticon/projecticon.go), [`internal/imagesize`](../../internal/imagesize/imagesize.go).

### Editing in the preview

The Mac's app can write a file through the daemon. A bad path or a swapped link could make a save overwrite a file outside the chat, a read-only file or another user's file.

- **Writes:** a file, only through the daemon's `WriteChatFile`.
- **Sends:**
  - The watch sends each file's sha256, whether it may be edited, and whether it's read-only.
  - After a save, the chats holding the file tell their agent its path with their next prompt. This is kept in memory only.
- **Limits:**
  - Only a file `WatchChatFile` would read for that chat: `filewatch.Allowed`, looked up at each save.
  - That means the chat's folder or worktree, or a file its tool calls worked on.
  - A link is followed only to a target inside the same folder. This is `filesave.resolve`; then everything goes through `os.Root`.
  - Only a regular file with one hard link.
  - The daemon's user must own the file and have the write bit on it.
  - Why: otherwise the rename would get past a read-only file's permissions, or swap another user's file for one of yours.
  - 1 MiB at most, before and after.
  - Only while its sha256 is the one the app last read.
  - Or the file is absent, with `must_not_exist`. No folder is made.
  - Anything else is refused, or comes back Stale with the file's bytes, unwritten.
  - It writes a new file beside the old one and renames it over: `atomicfile.ReplaceIn`.
  - The permission bits are kept. A new file gets 0644.
  - Extended attributes and the inode aren't kept.
  - Saves take turns under one lock for all. A path's spelling doesn't name one file on APFS.
  - A paired device can't make the call. It's in `macOnly`.
  - One guard in `api.serve` refuses `macOnly` calls on every server but the local socket's.
  - That guard is decided by how the server was built, so a new way in fails closed.
  - The app never writes a file itself.
  - The app keeps no copy of unsaved text on disk.
- **Not covered:**
  - A paired device can still run anything as the user through a terminal or an agent. See ADR 0034.
- **See:** [ADR 0096](../adr/0096-editing-in-the-preview.md), [ADR 0034](../adr/0034-noise-between-phone-and-daemon.md), [`internal/filewatch`](../../internal/filewatch/filewatch.go), [`internal/filesave`](../../internal/filesave/filesave.go), [`internal/atomicfile`](../../internal/atomicfile/atomicfile.go).

### Empty scratch folders

The daemon removes an empty scratch folder by itself. A wrong check here could delete the user's files or follow a link out of Nushi's data.

- **Writes:** removes an empty scratch folder.
- **Limits:**
  - Only a real folder, not a link, checked with `lstat`.
  - Only a folder directly in `<data>/scratch`.
  - Only with `os.Remove`. It removes an empty folder and refuses one with anything in it, a `.DS_Store` too.
  - Never `RemoveAll`, never recursion, never a link's target.
  - A chat's folder is `<scratch>/<chat id>`, found by the chat's id, never by its record's folder.
  - It is removed when its chat is archived, its agent stopped, and no other chat's folder is in it.
  - As the daemon starts, it removes a folder no stored chat has, by id or folder, or an archived chat's own.
  - At the start the same terms hold: no other chat's folder may be in it.
  - Nothing is removed when the chats can't be read.
  - A folder the user picked is never in `<scratch>`.
  - A link there is skipped. So this can't reach the user's files.
  - At worst an empty folder Nushi made goes. Nushi makes it again (0700) before an agent or a shell starts in it.
  - The start's count of the folders kept is logged, with no names.
- **See:** [ADR 0067](../adr/0067-forking-a-chat-makes-a-new-chat.md), its 2026-12-03 amendment; [`internal/features/chats/scratch.go`](../../internal/features/chats/scratch.go).

### A tile's own image

This is the one file the app itself reads from a place the user picks. It comes through Change tile…'s Choose image…, in the system's file panel. A picked file could be huge or not an image.

- **Reads:** the picked file, once. The path picked isn't read again.
- **Writes:**
  - Nothing is kept until Save.
  - On Save, a copy goes to `tiles/` in Nushi's data folder, written whole.
  - The copy's name is 32 random hex digits and the kind's ending.
  - The file is 0600 and the folder 0700.
  - `app.json`'s `projectTiles` names the copy, never the path picked.
  - The copy is deleted when it's replaced or removed, on Reset and on Remove from sidebar.
- **Sends:** nothing. Nothing of it reaches the daemon, an agent or the network.
- **Limits:**
  - Only a regular file.
  - 16 MB at most. This is asked before it's read, and checked again on what was read.
  - Its first bytes must be a PNG's (its whole signature), a JPEG's, a GIF's (87a or 89a) or a WebP's, whatever its name.
  - The check is `images.dart`'s `imageKind`. It also says which prompt images go as they are.
  - Flutter's decoder must decode it.
  - Anything else is refused with a line in the dialog.
  - No SVG is taken.
  - A name of any other shape in `app.json`, say hand-edited, is no image.
  - Nothing outside `tiles/` is read or deleted by name.
- **See:** [ADR 0112](../adr/0112-project-tiles.md), [`tile_images.dart`](../../app/lib/projects/tile_images.dart), [`images.dart`](../../app/lib/images/images.dart).

### A tile image's memory

A huge picture could fill memory with its bitmap. So a tile's image is only ever kept at a tile's size.

- **Limits:**
  - Kept size: its shorter side to the tile's, in the screen's pixels.
  - A still is decoded at that size.
  - The engine decodes an animated image's frames whole, one at a time while it's decoded or plays.
  - Each frame is scaled down and let go.
  - So an animated image of more pixels than 4K (3840 × 2160) is refused.
  - That size is read from its header before a frame is decoded.
  - The file's bytes are in memory while it's decoded, and while an animated one plays under the pointer.
  - They are not in memory at rest.
- **See:** [ADR 0112](../adr/0112-project-tiles.md), [`tile_images.dart`](../../app/lib/projects/tile_images.dart).

### A tile image's framing and trim

A framing or a trim changes which part of the image shows. Neither changes the limits in the section above.

- **Limits:**
  - A framing is `TileCrop`: a zoom of at most 8 and a centre, kept in `projectTiles` beside the name.
  - A framing changes none of the limits above.
  - With a framing, a still is decoded so its framed square is the tile's size.
  - That is at most 8 times the tile's side. Only that square is kept.
  - Change tile…'s framing square decodes the first frame once.
  - Its shorter side is at most three times the square's pixels: 672 at a scale of 2.
  - It lets that frame go when the dialog closes.
  - A trim is `TileTrim`: two frame numbers. It changes none of the limits either.
  - The frames before its start are decoded and let go one at a time, never kept.
  - For an animated image, the dialog decodes every frame once, in order.
  - The dialog keeps only its strip's thumbnails, about 24 at once, at the strip's height, and the frame shown.
  - The dialog holds the file's bytes, 16 MB at most, until it closes.
- **See:** [ADR 0112](../adr/0112-project-tiles.md), [`tile_images.dart`](../../app/lib/projects/tile_images.dart).

# The daemon, its socket and token

The client token, what any holder of it can call, uploads, the launch helper, and bytes that aren't UTF-8.

Any client with the token can make the API calls on this page.

Back to the [security notes](../security.md): the trust model, the other pages and how to add an entry.

### The client token

The token lets a client call the daemon. Whatever reads it can call the daemon too.

- **Writes:** the token file, mode 0600, beside the socket in a 0700 folder.
- **Limits:**
  - The token is remade if it is empty or short.
- **Not covered:** anything running as you, the agent included, can read the token.
- **See:** [ADR 0024](../adr/0024-the-agent-can-read-the-token.md).

### The data folder lock

The daemon locks its folder so only one daemon uses it. Any process of yours can take the lock first.

- **Writes:** an exclusive lock on the folder's `nushid.lock`. It uses flock, and `LockFileEx` on Windows.
- **Limits:**
  - The lock is held from the folder's check to the daemon's exit.
  - It is taken before the daemon reads or makes the token.
  - A second daemon on the folder waits 5 s and stops.
  - So it never writes a token of its own or takes the socket.
- **Not covered:** any process of yours could take that lock first and keep the daemon from starting.
- **See:** `cmd/nushid/main.go` (`lockDataFolder`), `internal/filelock/`.

### Terminals

Any client with the token can open a shell as you, in any folder. A paired device can too, as a full client.

- **Runs:** a shell as you, anywhere.
- **Writes:** the data folder's `terminals.json`, whole and 0600. It holds only each tab's chat, id, name given by hand and folder.
  - The folders are paths the chat records hold already.
  - The tab comes back after a daemon restart as a new shell.
  - That shell starts only when a client attaches or types to it.
  - On Linux the folder is the shell's `/proc/<pid>/cwd` as the daemon stops.
- **Limits:**
  - Closing a terminal kills what has it as its controlling terminal.
  - The terminal's last 1 MB of output is kept in the daemon's memory only, never written.
  - The place of its latest clear is kept the same way: memory only, never written.
  - That place is set by `ClearTerminal` (API 159). It is one number.
  - Any client that may write to the terminal may set it.
  - Both go with the terminal.
- **See:** [ADR 0022](../adr/0022-the-daemon-owns-terminals.md), [ADR 0034](../adr/0034-noise-between-phone-and-daemon.md) for paired devices, [ADR 0027](../adr/0027-what-lives-only-in-memory.md)'s amendment, `internal/api/terminals.go`.

### Listing and reading any folder (`ListFiles`, `GetFile`)

Any client can list any absolute folder and read a regular file inside one.

- **Reads:** the names in any absolute folder (`ListFiles`). A regular file inside one (`GetFile`).
- **Limits:**
  - `ListFiles`: 20,000 names at most.
  - `GetFile`: 1 MB at most.
  - `GetFile` follows no link out of the folder.

### Uploads (`SendPrompt`'s `uploads`)

A device can send files whole with a message. Nushi saves them in the data folder and never opens or runs them.

- **Writes:** each file, 0600, in the data folder's `uploads/<chat>/<random>/`, under its name's last part.
- **Sends:** a refused or failed file's name reaches the app, never the log.
  - The log gets only `api.loggable`'s reason: too large, or the system's reason.
- **Limits:**
  - 8 MB each.
  - 10 a message.
  - 100 MB a chat. The oldest go first.
  - A file a queued message still links is never removed for space.
  - Control characters and bidi marks are dropped from the saved name.
  - The app shows any file's name with its bidi marks visible.
  - Files are saved only once the chat takes the message. A refused message leaves none.
  - Files are removed with the chat.
  - A fork, or a kept side chat, first hard-links the files it links into its own folder.
  - Where it can't hard-link, it copies.
  - Nushi never opens or runs them.
- **See:** `internal/features/chats/uploads.go`, `internal/api/logs.go` (`loggable`).

### Watching a chat's file (`WatchChatFile`)

Any client can read and watch a file in a chat's folder or worktree. A paired phone can too.

- **Reads:** one file in a chat's folder or worktree, through `os.Root`.
- **Limits:**
  - 5 MB at most.
  - No `..` and no link out of the folder.
  - Polled each second while open.
  - On the desktop (Mac, Linux), polled only while its window shows.

### The Files pane (`WatchChatFolder`)

Any client can list a folder inside a chat's folder or worktree. A paired phone can too.

- **Reads:** names, kinds, sizes and times of one folder, through `os.Root`.
- **Runs:** `git check-ignore` on the names, with hooks and fsmonitor off.
- **Sends:** a stat of each folder and entry. Git runs again only on a change.
- **Limits:**
  - 500 entries of one folder a call.
  - The path is relative and checked by `folderlist.Clean`.
  - `folderlist.Clean` allows no `..`, no `.git`, at most 4096 bytes, and no NUL.
  - A link out, a loop or a dangling link is shown as a link and never followed.
  - `.git` is never listed, nor entered through a link.
  - Polled each second while open.
  - On the desktop (Mac and Linux), polled only while its window shows.
- **See:** `internal/folderlist/folderlist.go`.

### Process memory (`GetMemory`)

Any client can read the memory use of any process tree it names.

- **Reads:** sizes only, for the process tree named.
- **See:** `internal/api/memory.go`.

### Log lines (`Log`)

Any client can add lines to the daemon's log.

- **Writes:** log lines, escaped so one can't pose as another.
- **Limits:**
  - 2 KB a message.
  - 16 KB a stack.
  - 16 attributes.
- **See:** `internal/api/logs.go`.

### Mentioned and attached files

Files the user mentions or attaches go to the agent as links, not contents. The agent reads them under its own rules.

- **Sends:** a `file://` link for each, outside the folder too.
- **See:** [ADR 0091](../adr/0091-attached-files-go-as-links.md).

### Bytes that aren't valid UTF-8

Git takes any bytes for a path, a branch or a subject, and a file's text is whatever it is. An agent chooses all of them, but a proto3 string can't hold them. One in an event would end the client's `Events` stream.

- **Sends:** every answer and stream message through `api.mended`. It replaces such bytes in its strings, so nothing shown can fail a call.
- **Limits:**
  - A path or branch a client reads something by is left out instead of mended.
  - Mended, it would name nothing, or something else.
  - Such a path or branch is left out of:
    - `GetDiff`
    - `ListFiles`
    - `ListBranches`
    - an item's paths and diffs
    - a chat's `Worktree`, which `git.Worktrees.Found` doesn't record
- **See:** `internal/api/utf8.go`, `internal/git/branches.go` (`Worktrees.Found`).

### The launch helper (`start-daemon`)

`start-daemon` is the launch agent's program. It is a script that only `open`s the helper.

- **Runs:** `open` on the helper, and nothing else.
- **Limits:**
  - The script is sealed as a resource of the app's signature.
  - launchd doesn't pin it to a hash.
- **Writes:** Start at login adds an item under Login Items.
- **See:** [ADR 0036](../adr/0036-the-daemon-is-a-background-helper-app.md), `app/macos/Daemon/start-daemon`.

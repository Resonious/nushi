# Linux and Windows

What differs off the Mac: data folders, /proc, the Windows DACL and job objects, D-Bus, runners, notifications and spell check.

The Linux app and daemon ship. The Windows daemon builds and isn't shipped ([ADR 0124](../adr/0124-the-daemon-builds-on-windows.md)). The Windows app isn't shipped ([ADR 0125](../adr/0125-the-app-runs-on-windows.md)).

Back to the [security notes](../security.md): the trust model, the other pages and how to add an entry.

## Linux

### The app's name on D-Bus

The window's app takes the name `com.nushihq.Nushi` on your D-Bus session bus. Any process of yours on that bus can activate it.

- **Limits:**
  - The name comes from GApplication's uniqueness.
  - It isn't taken with `NUSHI_DATA` set.
  - A second launch, or any process of yours on that bus, can activate the app.
  - Activation only brings its window to the front.
  - The app registers no actions and opens no files given that way.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md).

### Opening addresses on Linux (`nushi/browser`, `openMail`)

The runner opens pages and mail with GIO's default apps. A file address could otherwise be run by the app its type has.

- **Runs:** GIO's default apps, never `xdg-open` or `gio`'s command.
  - Either may be missing.
  - In a VM either may open on another machine.
- **Limits:**
  - `nushi/browser` opens only an http, https or file address.
  - It always uses the app that opens https.
  - So a file is shown by the browser, never run by the app its type has, as on the Mac.
  - No such app, or one that fails to start, is an error. Nothing else opens.
  - `openMail` opens only a `mailto:` address, with the default app for `mailto:`.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md), `app/linux/runner`.

### Links the Linux app opens

Links on Jira's, GitHub's, the agents' or an account's page, and a terminal's Ctrl-clicked link, open outside the app.

- **Runs:**
  - The runner's browser for those links, http and https only.
  - For a mailto link, the runner's default app for mailto: (see [Opening addresses on Linux](#opening-addresses-on-linux-nushibrowser-openmail)).
- **Limits:** none of these links opens through url_launcher or `xdg-open`.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md).

### Show in Folder, Open folder and Open as text on Linux

These hand a path to another app. Show in Folder hands it to whatever owns a name on your session bus.

- **Sends:**
  - Show in Folder sends the file's URI to whichever process owns `org.freedesktop.FileManager1` on your session bus, else opens its folder.
  - That is the session bus notifications use (see [Notifications on Linux](#notifications-on-linux)).
  - Open as text gives an absolute path to the default app for `text/plain`, whatever the file is.
  - Open folder gives a folder's path to the default app for folders.
  - So does Show in Folder without a file manager on the bus.
- **Not covered:** any process of yours could claim `org.freedesktop.FileManager1`, and so learn the path.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md), `app/linux/runner`.

### Notifications on Linux

The app posts to the desktop's notification service on your session bus. The text holds the agent's words, and other processes of yours can see it.

- **Sends:**
  - To `org.freedesktop.Notifications`: GNOME Shell's, KDE's, dunst, mako.
  - The bus is `DBUS_SESSION_BUS_ADDRESS`, else `$XDG_RUNTIME_DIR/bus`. It never starts a bus.
  - A notification says what the Mac's do: the agent's name and what happened, the chat's title, a failed turn's reason.
  - The badge is a broadcast signal on the bus: `com.canonical.Unity.LauncherEntry.Update`, for `com.nushihq.Nushi.desktop`.
  - The badge carries the number of chats that need you, nothing else.
- **Limits:**
  - The chat's title and the reason are the agent's words, in the body.
  - Where the service reads markup there (it says `body-markup`), `&`, `<` and `>` are sent escaped.
  - So the text can't style itself or add a link or an image.
  - The summary, the agent's name and what happened, is plain text to the service. The service escapes it itself.
  - A bus that doesn't answer the app's first ping is left alone for the run. Nothing is posted.
  - Only the notification service's own `ActionInvoked` for a notification the app posted acts.
  - It opens its chat and raises the window with the click's activation token.
  - Nothing else on the bus opens anything.
- **Not covered:**
  - The service sees each notification.
  - So does any process of yours that watches the bus (`dbus-monitor`).
  - The service may keep it until you dismiss it: dunst's history, GNOME's list.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md).

### Pasting in the composer on Linux

A Ctrl+V reads files and pictures from the clipboard, which another app owns.

- **Reads:**
  - The clipboard's copied files: only `file://` URIs of this machine.
  - A web link, another host's file or a name that isn't UTF-8 counts as none.
  - When the clipboard holds no text, its picture.
- **Limits:**
  - A PNG is taken as its owner gave it.
  - It is refused unless it starts as a PNG does.
  - Another kind is decoded by gdk-pixbuf and encoded as PNG.
  - Each read asks the clipboard's owner and waits for its answer, never blocking the window.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md), `app/linux/runner`.

### Apps the Linux runner starts

An app the runner starts could pass Nushi's variables on to programs it starts later.

- **Runs:** each app with the app's environment, without any `NUSHI_*` or `NUSHID_*` variable.
- **Limits:**
  - One the Mac's Launch Services starts gets none either.
  - So an editor or file manager started from a development run can't hand its data folder to a terminal it opens later.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md), `app/linux/runner`.

### How the Linux app starts and stops the daemon

The app starts the daemon when none answers. A restart stops the daemon of its data folder only.

- **Writes:** the app's own files, `app.json`, `app.log` and `themes/`, in the daemon's data folder.
  - That is `$XDG_DATA_HOME/nushi`, else `~/.local/share/nushi`, or `NUSHI_DATA`.
- **Runs:** its package's `lib/nushid -login` when no daemon answers.
  - It is detached, in a session of its own. No systemd.
  - It gets the app's environment, display and SSH agent included.
  - Every `NUSHI_*`/`NUSHID_*` variable is removed.
  - `NUSHID_DATA` is added, and the app's `NUSHI_DATA` in development.
- **Limits:**
  - `-login` marks every descriptor past stderr close-on-exec.
  - So the agents and terminals the daemon starts hold none the app opened.
  - The daemon keeps them open, unused, until it stops.
  - A restart connects to `nushid.sock` and asks the kernel for the listener's pid (`SO_PEERCRED`).
  - It sends SIGTERM only when `/proc/<pid>/comm` says `nushid`.
  - The daemon stops itself once its package's `lib/nushid`, with `nushi` above it, is missing at two checks 30 s apart.
  - `nushid` refuses arguments it doesn't know.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md).

### Start at login on Linux

Start at login writes a desktop entry that your session runs as you log in.

- **Writes:** `$XDG_CONFIG_HOME/autostart/com.nushihq.Nushi.daemon.desktop`, mode 0600.
  - Its `Exec` is the package's nushid, quoted as the desktop entry spec says.
  - It is removed when Start at login is turned off.
- **Not covered:** any program of yours can write such a file anyway.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md).

### The daemon's data folder on Linux

The daemon's data folder is 0700, as on the Mac. A dev daemon must not take the real one.

- **Writes:** the data folder, 0700 as on the Mac:
  - `$XDG_DATA_HOME/nushi`, an absolute one.
  - Else `~/.local/share/nushi`.
- **Limits:**
  - The folder is picked from the launcher's environment (`NUSHID_DATA`) before the login shell's is applied.
  - So a profile setting `XDG_DATA_HOME` doesn't move it.
  - The daemon unsets `NUSHID_DATA` once read.
  - A terminal, as an agent, gets no `NUSHI_*`/`NUSHID_*` variable.
  - So a dev daemon started from one can't take the real data folder.
- **See:** [ADR 0101](../adr/0101-the-daemon-runs-on-linux.md).

### The login shell on Linux

The login shell gives agents their environment, secrets included.

- **Reads:** your passwd entry's shell, from `getent passwd <uid>`, which asks NSS, else `/etc/passwd`.
- **Limits:**
  - Else `$SHELL`, else `/bin/sh`.
  - The last resort is `/bin/sh`, not zsh, which Linux often lacks.
  - `/bin/sh` is also used for a shell whose `-c` the login line isn't written for.
- **See:** [ADR 0101](../adr/0101-the-daemon-runs-on-linux.md).

### Proxies on Linux

The daemon's own connections take proxies from the environment only.

- **Reads:** the environment alone: the login shell's, as agents get it, over the one the daemon was started with.
- **Limits:**
  - HTTPS_PROXY or HTTP_PROXY by the URL's scheme.
  - ALL_PROXY for a scheme whose own is unset, as curl does.
  - Each with NO_PROXY.
  - No gsettings, no PAC file.
  - The relay's connection takes an http, socks5 or socks5h proxy, not an https one.
- **See:** [ADR 0101](../adr/0101-the-daemon-runs-on-linux.md).

### Keeping the machine awake on Linux

While remote access is on, the daemon holds locks that stop idle sleep. They end with the daemon.

- **Runs:** `systemd-inhibit --what=idle:sleep --mode=block tail --pid=<its pid> -f /dev/null`, found on `PATH`.
- **Limits:**
  - Idle and sleep block locks end with the daemon.
  - The sleep lock is what stops GNOME's idle suspend.
  - gsd-power ignores idle locks.
- **Not covered:**
  - Closing the lid still suspends.
  - A suspend you ask for may first ask to override it.
  - Without systemd, or when logind refuses it, the machine may sleep. The log says so.
- **See:** [ADR 0101](../adr/0101-the-daemon-runs-on-linux.md).

### Processes on Linux (`/proc`)

Where the Mac asks sysctl, the daemon reads `/proc`. It shows only what the kernel lets you see.

- **Reads:**
  - Each process's `stat`: parent, group, controlling terminal, start time.
  - `/proc/stat`'s boot time.
  - Those for the processes below an agent, a server's leftovers and a terminal's processes on its hang-up.
  - The `cmdline` of those below an agent and of a terminal's foreground program. It is never logged.
  - `smaps_rollup` for the memory widget, of your own processes only. The kernel refuses another user's.
  - `status`, which anyone may read, only on a kernel before 4.14, which has no `smaps_rollup`.
- **Writes:** nothing it reads.
- **See:** [ADR 0101](../adr/0101-the-daemon-runs-on-linux.md), `internal/procfs`.

### Sessions open elsewhere on Linux

To tell whether a Claude session is open elsewhere, the daemon matches its record against this machine.

- **Reads:**
  - A Claude record's process's `stat`, for its start time.
  - `/etc/machine-id`.
  - `/proc/self/ns/pid`.
- **Limits:** these are read to match Claude's `procStart` and `pidDomain`.
- **Writes:** nothing it reads, `/etc/machine-id` included.
- **See:** [ADR 0101](../adr/0101-the-daemon-runs-on-linux.md), [docs/facts/claude.md](../facts/claude.md), `internal/procfs`.

### Spell check on Linux

The app checks words with enchant inside its own process.

- **Runs:** enchant (`libenchant-2.so.2`, from the system's library path) and its providers, loaded into the app's process.
- **Reads:** your dictionaries, through enchant's providers.
- **Writes:**
  - Opening the dictionary at launch makes enchant's folder, `$XDG_CONFIG_HOME/enchant/`, if it isn't there.
  - `$XDG_CONFIG_HOME` is `~/.config` by default. The folder is made 0700 and empty.
  - Learn Spelling adds the word to enchant's personal list in it, `<language>.dic`.
  - Other enchant apps read that list too.
- **Limits:**
  - The words checked never leave the process.
  - Ignore keeps a word in memory for the session.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md).

### Font lists on Linux

The font menus run fontconfig's list command, nothing else.

- **Runs:** from the app's `PATH`, for Settings › Terminal and Settings › Appearance:

  ```
  fc-list :spacing=mono family
  fc-list : family
  ```

- **Limits:**
  - The first lists the monospaced fonts, the second all of them.
  - Nothing else is run.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md), [ADR 0114](../adr/0114-app-and-code-fonts.md).

## Windows

### The daemon's data folder and its DACL (`ownDataFolder`)

Windows has no mode bits for the 0700 the Mac sets. So at each start the daemon gives the folder a protected DACL.

- **Writes:** the data folder: `%LOCALAPPDATA%\Nushi`, else under the home's `AppData\Local`, or `NUSHI_DATA`.
  - Its DACL gives full access to you and SYSTEM.
  - Nothing is inherited from the folder above.
  - The files in it inherit it, the token's and the socket's included.
- **Limits:**
  - Without this, a `NUSHI_DATA` such as `C:\nd` would inherit Authenticated Users' Modify.
  - Then any account could read or plant the token and so reach the socket.
  - The daemon refuses to start when the folder is a link or junction.
  - It refuses when the folder belongs to another account. An elevated administrator's Administrators counts as yours.
  - It refuses when the DACL can't be set.
  - The link check is on the folder opened as itself.
  - That handle stays open, not shared for delete, until its DACL is set. So the folder can't be swapped in between.
  - A junction's DACL would land on its target. Whoever made the junction could point it elsewhere.
- **See:** [ADR 0124](../adr/0124-the-daemon-builds-on-windows.md).

### Entries planted in the Windows data folder

What another account put in the folder while it was open would stay that account's. A planted `agents` folder would run its code as you. A planted `nushid.sock` would get the app's token.

- **Reads:** every entry in the folder, once the DACL is set, when the folder wasn't already yours alone.
- **Limits:**
  - An entry's owner can always change its DACL.
  - The folder's DACL reaches neither an entry's own ACEs nor one whose DACL is protected. Hence the check.
  - Links and junctions are checked as themselves.
  - The daemon won't start, and names the entry, while one belongs to another account.
  - Or while one has a protected DACL.
  - Or while one has an ACE letting in anyone but you and SYSTEM.
  - Remove the entry and the daemon starts.
- **Writes:** `entries-checked` in the folder, after a clean check.
  - A folder already yours alone with that file in it isn't walked again.
  - No other account could have added anything since.
- **See:** [ADR 0124](../adr/0124-the-daemon-builds-on-windows.md).

### Windows Terminal fragments under `%ProgramData%` (`readMachineFragment`)

A terminal's program can come from a fragment under `%ProgramData%`. Any account may add a file there: Users may create files and folders in `C:\ProgramData`. Windows Terminal itself checks none.

- **Reads:** a fragment under `%ProgramData%` only when all of the checks below hold.
  - Every check is read from handles Nushi holds until the file is read.
- **Limits, on each folder:** `%ProgramData%` and each folder below it down to the fragment's: `Microsoft`, `Windows Terminal`, `Fragments`, its source's.
  - It is a real folder, not a link or junction.
  - It is opened as itself and not shared for delete. So none can be renamed or swapped meanwhile.
  - It is owned by SYSTEM, Administrators or TrustedInstaller.
  - Not by you: a file of yours there proves nothing about who else could have written its folder.
  - On a folder below `%ProgramData%`, no ACE lets anyone else add a file or folder, write, delete, rename or re-own what's in it, or change its access.
  - On `%ProgramData%` itself only the deleting, renaming and changing count.
  - Adding to `%ProgramData%` can't touch a folder already there.
- **Limits, on the file:**
  - It is opened once, not followed if it's a link.
  - On that handle it has one hard link only. A second could be another account's link to some other administrator's file.
  - Its owner is one of the three.
  - No ACE lets anyone else write, delete, re-own or change it.
  - Its resolved path (`GetFinalPathNameByHandle`) is the one looked for under `%ProgramData%`'s own.
- **Limits, on ACLs:** an ACE of a kind Nushi doesn't read counts as letting anyone in. So does a NULL DACL.
- **Not covered:**
  - Whether installers' fragments pass depends on the folders' ACLs on a real machine. That is unverified so far.
  - One under a folder that lets Users create files is refused.
- **See:** [ADR 0132](../adr/0132-terminals-on-windows-run-on-conpty.md).

### Terminals on Windows (ConPTY)

A terminal runs as you on a ConPTY pseudo-console. Its program is the one Windows Terminal's default profile opens.

- **Runs:** the program on a ConPTY pseudo-console, as you.
  - It gets the agents' environment, the registry's, not the daemon's.
- **Reads:** for each new terminal, Windows Terminal's `settings.json`: the installed app's, its preview's or an unpackaged one's.
  - Also the fragments other apps put in `Microsoft\Windows Terminal\Fragments`.
  - Fragments are regular files only, 4 MiB each at most.
  - Yours under `%LOCALAPPDATA%` are read first, then everyone's under `%ProgramData%`. That is the order Windows Terminal reads them in.
  - The first that names the profile wins.
  - A command line in the profile's own entry in `settings.json` is above both.
- **Limits:**
  - A fragment that fails is logged and skipped.
  - The profile then falls back as if it had none: PowerShell 7, else Windows PowerShell.
  - Closing the terminal closes its pseudo-console, which ends what is attached to it.
  - It kills the program should it outlast a grace.
  - The daemon turns Ctrl+C on in itself, under a lock, for that start alone.
  - So the program takes Ctrl+C while the daemon still ignores it.
- **Not covered:**
  - Whatever can write those files chooses your shell, as it chooses Windows Terminal's.
  - What left the console, a window of its own or a detached program, lives on, as on Unix.
- **See:** [ADR 0132](../adr/0132-terminals-on-windows-run-on-conpty.md).

### A terminal's command line on Windows

The command line a profile names isn't run as written. Nushi parses and rebuilds it.

- **Runs:** the profile's command line, after these steps:
  - Its `%NAME%`s are expanded from the daemon's own environment, not the terminal's.
  - It is split into arguments by the C runtime's rules (`DecomposeCommandLine`).
  - Its program is found on the terminal's Path.
  - It is started on a line joined again with Go's quoting (`ComposeCommandLine`).
  - It goes through `batchfile` as any other command does.
- **Not covered:**
  - A program that reads its own command line by other rules may be given a line that means something else than Windows Terminal would give it.
  - For example cmd.exe's `/c` with quotes inside quotes.
  - Windows Terminal passes the line on whole.
- **See:** [ADR 0132](../adr/0132-terminals-on-windows-run-on-conpty.md).

### Batch files on Windows (`batchfile`)

cmd.exe reads a batch file's command line again by rules of its own. A `"`, `&` or `%` in an argument would end it, start another command or expand a variable.

- **Runs:** no batch file (`.cmd`, `.bat`) with Go's quoting. This holds for:
  - every command through `procgroup.Own`
  - every agent through `agentproc.Start`
  - each claude Claude's agent starts
- **Limits:**
  - An npm shim is one where each line that passes on `%*` runs node on one script under the shim's folder.
  - It runs as `node.exe` and that script, with no cmd.exe.
  - That `node.exe` is the one beside the shim, else the first in an absolute Path folder.
  - A pnpm shim's `NODE_PATH` is set too: its folders as the shim names them, before any already set.
  - Any other batch file runs only when its path and every argument have none of `"%!^&|<>()` and no control character.
  - Otherwise it is refused, saying why.
- **See:** [ADR 0126](../adr/0126-agents-on-windows-start-with-the-registrys-environment.md).

### No programs from the current folder (`NoDefaultCurrentDirectoryInExePath`)

Windows can run a program by a bare name from the current folder. For an agent that folder is a chat's project.

- **Writes:** `NoDefaultCurrentDirectoryInExePath=1` in the daemon's own environment, first thing.
- **Limits:**
  - Every command and agent it starts gets it (`batchfile.Environ`).
  - So neither CreateProcess nor cmd.exe runs a program by a bare name from the current folder.
- **See:** [ADR 0126](../adr/0126-agents-on-windows-start-with-the-registrys-environment.md).

### Agents' environment on Windows

Agents start with the registry's environment, as they start with the login shell's on Unix.

- **Reads:** the system's and your `Environment` keys, with query rights only.
- **Limits:**
  - Their values are kept in memory and never logged, as the login shell's are on Unix.
  - An agent's program is found on that Path with `PATHEXT`'s extensions.
  - It is never found in a folder that isn't absolute.
- **See:** [ADR 0126](../adr/0126-agents-on-windows-start-with-the-registrys-environment.md).

### Commands bound to a job object

The daemon puts itself in a job object so a cancel can end what a command started. Tracking is best-effort.

- **Runs:** at the first command bound to its context (`procgroup.Bound`), the daemon puts itself in a job object.
  - The job's one limit is `JOB_OBJECT_LIMIT_BREAKAWAY_OK`.
  - It lets a process started with `CREATE_BREAKAWAY_FROM_JOB` leave the job.
  - Without it such a start would fail with access denied.
  - The job limits nothing else. Every process the daemon starts is in it.
- **Reads:** the job's completion port, which tells it of each process created below it and each exit.
  - It opens each new one with `SYNCHRONIZE`, `PROCESS_TERMINATE` and `PROCESS_QUERY_LIMITED_INFORMATION`.
  - It holds that handle while the process lives, so its pid can't name another process.
  - It reads its parent's pid and its start, and groups it with its parent.
  - Each child of the daemon starts a group.
- **Limits:**
  - A cancel ends the command's group: what it started, even a process whose parent ended first.
  - It also ends what the port tells of after.
  - On Unix, a helper meant to outlive the command leaves its group with `setsid`.
  - Here a cancel also ends such a helper, unless it was started with `CREATE_BREAKAWAY_FROM_JOB`.
  - Nothing is killed by the command's exit or the daemon's, as on Unix.
  - A lost exit is caught by a check of the held handles at each exit and kill.
  - That check closes the handles of processes that have exited.
- **Not covered:**
  - The job's messages aren't guaranteed to arrive.
  - A process whose new-process message is lost, and what it starts, isn't tracked or killed by a cancel.
  - A process that asks to break away leaves the job. It is then neither tracked nor killed by a cancel.
- **See:** [ADR 0133](../adr/0133-windows-reads-listeners-and-memory-and-binds-commands-to-a-job.md).

### A cancel without a job

When the system refused the job object, a cancel ends the command's process tree with taskkill.

- **Runs:** `taskkill /T /F /PID <pid>`, as `%SystemRoot%\System32\taskkill.exe` by its full path, never one from `PATH`.
- **Limits:**
  - It ends that process and every process whose parent chain leads to it.
  - The process's own handle is held through the kill, so its pid can't name another process meanwhile.
  - Once it has exited nothing is killed.
  - So a stop after the exit never reaches a process that has since been given its pid.
- **Not covered:** a process whose parent ended first isn't found and lives on.
- **See:** [ADR 0133](../adr/0133-windows-reads-listeners-and-memory-and-binds-commands-to-a-job.md).

### Programs a bridge pipes, and the Ante MCP check

A program a bridge pipes, such as pi or Ante's host (`agentproc.Pipe`), stays in the bridge's job object.

- **Limits:**
  - acp-go puts every agent in a job object, killed on close.
  - A process started with `CREATE_BREAKAWAY_FROM_JOB` may leave it.
  - The daemon's stop of the bridge ends the program and what it started.
  - The bridge's own stop of the program ends the program alone.
  - The Ante MCP check's host, which the daemon pipes itself, gets a job of its own the same way. The job is ended with it.
  - The host's exit ends what it left running.
  - With no job (the system refused one), stopping the host ends the program alone.
- **See:** [ADR 0133](../adr/0133-windows-reads-listeners-and-memory-and-binds-commands-to-a-job.md).

### A terminal's program and a dev server's stop on Windows

The daemon reads which program runs on a terminal, and stops a dev server without hitting a reused pid.

- **Reads:**
  - The system's process list (`NtQuerySystemInformation`), which opens no process.
  - A process's command line, with query rights only (`NtQueryInformationProcess`, `proctree`).
- **Limits:**
  - A dev server's stop is Ctrl+C typed on its terminal.
  - Then `TerminateProcess` for what's left under it whose start time still matches.
  - The start time is read (`GetProcessTimes`) on the one handle the process is then ended through.
  - So a pid given to another process meanwhile is never ended.
- **See:** [ADR 0133](../adr/0133-windows-reads-listeners-and-memory-and-binds-commands-to-a-job.md).

### The memory card on Windows

The memory card reads other processes with the least rights Windows offers.

- **Reads:**
  - Each process's private bytes (`GetProcessMemoryInfo`).
  - The process list from Toolhelp's snapshot: pids and parents' pids.
  - Each process is opened with `PROCESS_QUERY_LIMITED_INFORMATION` alone.
  - Its start time, only for the processes a walk down from a reported tree reaches.
- **Limits:** a process that can't be opened so, such as a service's or a protected one, counts 0.
- **See:** [ADR 0133](../adr/0133-windows-reads-listeners-and-memory-and-binds-commands-to-a-job.md).

### The daemon's log and console on Windows

The daemon's log is open to renames while it runs, and a daemon with no console restarts itself so nothing opens a window.

- **Writes:** `nushid.log`, opened shared for read, write and delete, so it can be renamed to rotate while open.
  - Its access is the data folder's inherited ACL, as Windows has no mode bits.
  - The process's standard output and error are a duplicate of its handle.
- **Runs:** a daemon started with no console, as the app starts it, starts its own program again and exits.
  - The new one gets the same arguments and environment, with `NUSHID_NO_WINDOW` set. It then clears that variable.
  - It is started with `CREATE_NO_WINDOW`.
  - What it starts shares that console, which has no window, rather than opening a window of its own.
- **Limits:**
  - That daemon's stderr is `nushid.log`.
  - The first opens it only after it has made the data folder and given it its DACL (`ownDataFolder`).
  - So why it couldn't start is in the log the app points at.
  - When `ownDataFolder` refuses the folder, the first starts nothing and stops on the same check itself.
  - It says why on its own stderr. The app reads that, at most about 4 KB, into `app.log`.
- **Not covered:** any process of yours may rename or delete `nushid.log` while it is open. On Unix any may anyway.
- **See:** [ADR 0124](../adr/0124-the-daemon-builds-on-windows.md).

### Sessions open elsewhere, and Ante's lock, on Windows

To match a Claude record, the daemon asks only whether its process is alive and when it started.

- **Reads:**
  - Whether a Claude record's process is alive, with `OpenProcess` and query rights only.
  - When it started (`GetProcessTimes`), to match the record's `procStartFt`.
  - Nothing else of the process.
  - The host's name (`os.Hostname`), matched against the record's `pidDomain`.
- **Limits:**
  - An open refused for access counts as alive, with no start time.
  - Ante's settings lock is `LockFileEx` on its `.lock` file.
  - No other agent's lock is read.
- **See:** [ADR 0124](../adr/0124-the-daemon-builds-on-windows.md), [docs/facts/claude.md](../facts/claude.md).

### Opening files without following links on Windows

A file opened without following a link must not reach the link's target.

- **Limits:**
  - `openflag.NoFollow` is CreateFile's `FILE_FLAG_OPEN_REPARSE_POINT`.
  - It opens the link or junction itself.
  - The file is refused by the stat after the open rather than by the open, as on Unix.
- **See:** [ADR 0124](../adr/0124-the-daemon-builds-on-windows.md).

### What is off on Windows

Some of the daemon's features are off on Windows.

- **Limits:** everything else that reads the keychain, proxies or keep-awake is off there.
- **See:** [ADR 0124](../adr/0124-the-daemon-builds-on-windows.md).

### How the Windows app starts and stops the daemon

The app starts the daemon from beside itself, and stops it only through an event the daemon made.

- **Writes:** the app's own files, `app.json`, `app.log` and `themes/`, in the daemon's data folder: `%LOCALAPPDATA%\Nushi`, or `NUSHI_DATA`.
- **Runs:** `nushid.exe` from beside `nushi.exe` when no daemon answers, never one from `PATH`.
  - It is detached. Its stderr, why it won't start, is read into `app.log`.
  - It gets the app's environment less every `NUSHI_*`/`NUSHID_*` variable, plus `NUSHID_DATA`.
- **Limits:**
  - The app stops a daemon only by its stop event.
  - The daemon makes an event named `Local\nushid-<pid>-stop` in the session's namespace.
  - The event has the default DACL: your processes only.
  - One that exists already, made by another process, isn't watched.
  - The daemon stops as on SIGTERM when the event is set.
  - The app sets the one named by the pid the daemon's Ping gave over the socket, with only the right to set it.
  - A paired device isn't told the pid.
- **See:** [ADR 0125](../adr/0125-the-app-runs-on-windows.md), [ADR 0134](../adr/0134-the-apps-capabilities-on-windows.md).

### Programs and pages the Windows app opens

The app hands pages, mail, files and folders to other programs. A file address could otherwise be run by the app its type has.

- **Runs:**
  - Every program on its own, with the same environment less Nushi's variables.
  - A system program by its full path under `%SystemRoot%`, never one from `PATH`:

    ```
    explorer.exe
    notepad.exe
    System32\reg.exe
    ```

- **Limits:**
  - A page opens only when its address is http, https or file.
  - It opens in the program Windows associates with `https`, your choice, read with `AssocQueryStringW`.
  - That program gets the address as one argument.
  - So a file is shown by the browser, never run by the app its type has.
  - A `mailto:` address only goes to Explorer, which hands it to your mail app.
  - Open as text gives a path to what `.txt` opens, else Notepad, whatever the file is.
  - Show in Explorer asks the shell to show the file selected: shell32's `SHOpenFolderAndSelectItems`, in-process, the path whole.
  - Open folder gives a folder's path to Explorer.
- **See:** [ADR 0125](../adr/0125-the-app-runs-on-windows.md), [ADR 0134](../adr/0134-the-apps-capabilities-on-windows.md).

### Pasting on Windows

Ctrl+V reads the clipboard in-process, through user32.

- **Reads:**
  - Explorer's copied files, as their paths (`CF_HDROP`).
  - When it holds no text, a picture: an app's PNG, or its bitmap (`CF_DIB`) drawn as PNG by the app.
- **Writes:** nothing to the clipboard.
- **See:** [ADR 0134](../adr/0134-the-apps-capabilities-on-windows.md).

### Spell check on Windows

Spell check is Windows's own checker, so the words checked go only to it.

- **Runs:** `ISpellChecker` through COM, in-process. Its providers read your dictionaries.
- **Writes:** Add to dictionary writes the word to Windows's user dictionary for your language:

  ```
  %APPDATA%\Microsoft\Spelling\<language>\default.dic
  ```

  - Every app that checks with Windows's checker reads it.
- **Limits:** Ignore lasts the session.
- **See:** [ADR 0125](../adr/0125-the-app-runs-on-windows.md), [ADR 0134](../adr/0134-the-apps-capabilities-on-windows.md).

### Font menus on Windows

The font menus list installed fonts from the registry.

- **Runs:** `reg query` on the registry's font lists, names only.
- **Limits:** each name is kept only if it can be a family's name.
- **See:** [ADR 0114](../adr/0114-app-and-code-fonts.md), [ADR 0125](../adr/0125-the-app-runs-on-windows.md).

### Not on Windows yet

Some of the app's features do nothing on Windows yet.

- **Limits:**
  - Notifications and Start at login do nothing there yet.
  - Pages have their own entries, in [Web views](web-views.md#pages-on-windows-the-folder-served-as-a-site).
- **See:** [ADR 0125](../adr/0125-the-app-runs-on-windows.md), [ADR 0134](../adr/0134-the-apps-capabilities-on-windows.md).

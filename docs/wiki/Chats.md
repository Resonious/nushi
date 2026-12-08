# Chats

A chat is a conversation with one coding agent, working in one folder. This page covers the everyday work: sending messages, answering the agent, and finding old chats.

![Nushi with a chat open: the sidebar of chats on the left, the conversation in the middle](https://raw.githubusercontent.com/afrase/nushi/main/docs/images/hero.png)

The shortcuts below are the Mac's. On Linux, use Ctrl where the Mac uses ⌘.

## Start a chat

1. Press **⌘N**, or click the **+** next to a project in the sidebar.
2. Pick an agent. The one you used last is already picked.
3. Press Enter.

The sidebar lists your chats by project. Click one to open it.

## Tell projects apart

Each project in the sidebar has a small square tile before its name, so you can tell projects apart at a glance. The tile shows the repository's own icon if it has one (an `icon.png` or `logo.png`, an app's icon, a site's favicon). Otherwise it shows the folder's initials on a color.

To change a project's tile:

1. Right-click the project's name.
2. Pick **Change tile…**.
3. Type an emoji or one or two letters, pick a color, and click **Save**. **Reset** puts the tile back.

To use a picture of your own:

1. Right-click the project's name and pick **Change tile…**.
2. Click **Choose image…** and pick a PNG, JPEG, GIF or WebP file (up to 16 MB; an animated one up to 4K, 3840 × 2160).
3. To show only part of it, zoom in with the **Zoom** slider (or scroll, or pinch), then drag the picture in the square below it. The tile beside it shows the result. **Reset framing** shows the middle again.
4. To play only part of a GIF, drag the handles at the ends of the strip of frames under it. Click **Play** to watch the part you kept; drag the line between the handles to look at one frame.
5. Click **Save**.

A GIF plays while the pointer is on the tile, framed and trimmed the same way. Nushi doesn't change the picture itself, so you can frame or trim it again later. To keep every frame again, drag the handles back to the ends. To take the picture off, open **Change tile…** again, click **Remove image**, then click **Save**. Nushi keeps its own copy of the picture, so you can move or delete the file you picked.

To add a project before it has a chat, click the Arrange button at the top of the sidebar, pick **Add project…** and pick its folder.

## Hide the sidebar

Press **⌘\**, or click the sidebar button at the top left of the window, to the right of the window's own buttons. The chat takes the whole window. The button stays in the same place, so the same click brings the sidebar back.

To glance at the sidebar while it's hidden, point at the sidebar button (or rest the pointer on the window's left edge). The sidebar slides in over the chat, and you can pick a chat or use its menus there. It slides away when the pointer leaves it. To keep it shown, click the button while it's out.

In a narrow window (about 600 points wide or less), the sidebar hides itself so the chat has room. It comes back on its own when the window is wider. While it's hidden this way, **⌘\** or the sidebar button slides it in over the chat, as above.

## Go back to a chat

The **<** and **>** buttons to the right of the sidebar button work like a browser's Back and Forward. **<** goes back to the chat you had open before, and **>** goes forward again. The Jira and GitHub views count as places too. Back and Forward skip a chat you've since deleted or archived.

- **⌘[**: Back (on Linux, **Alt+Left**).
- **⌘]**: Forward (on Linux, **Alt+Right**).
- **⌥⌘↑** and **⌥⌘↓**: the chat above or below in the sidebar (on Linux, **Ctrl+Page Up** and **Ctrl+Page Down**).

## See one project's chats

The project rail is a column of larger tiles at the sidebar's left, one for each project. It's off at first.

1. Open **Settings**, then **Appearance**.
2. Turn on **Project rail**.
3. Click a project's tile. The sidebar shows only that project's chats.
4. Click **All projects**, the tile at the top, to see every project again.

Your pinned chats stay at the top whichever project you pick, so you can always see them. A pinned chat from another project shows that project's tile before its title and its name after it. Opening one doesn't change the project you picked, so you can look in on it and stay where you were. To see only the picked project's pinned chats, turn off **Pinned from every project** in **Settings**, **Appearance**.

To change the projects' order, drag a tile up or down the rail. The sidebar's list takes the same order, as dragging a project's header there changes the rail.

A number on a tile counts that project's chats that need you. Hover over a tile for the project's name and folder. While the rail is on, the sidebar can't be dragged narrower than the rail needs. The rail isn't there in a very narrow window, or while the sidebar is grouped by something other than Project; its setting then says why.

## Sort a project's chats

Each project can sort its chats its own way. Projects you don't change keep the order set in the Arrange menu's **Sort by**.

1. Point at the project's name in the sidebar.
2. Click the **⇅** button beside its **+**.
3. Pick **Last updated**, **Date created**, **Name** or **Manual** (the order you drag them into), and which way.

While the project sorts its own way, the ⇅ button stays visible, in color. To go back to the sidebar's order, pick **Sidebar’s sort**.

## Find an archived chat

Archived chats wait at the bottom of the sidebar, newest archived first, so a chat you just put away is at the top of the list.

1. Click **Archived** at the bottom of the sidebar.
2. Click the chat to read it, or right-click it and pick **Unarchive**.

If you've picked a sort in the Arrange menu's **Sort by**, Archived uses it too. Chats archived before Nushi recorded archive times come after the rest, newest first.

## Change the theme

Nushi comes in a few color themes, each with a dark and a light look. Settings stays open over the window, so you see a theme on your chats as you pick it.

1. Open **Settings**, then **Appearance**.
2. Under **Theme**, pick **System**, **Light** or **Dark** beside **Mode**. **System** follows your computer.
3. Click a theme's card. The picked one has a ring and a check.

To make your own, click **New from** and the theme's name: Nushi writes a JSON file of its colors to the themes folder, which **Show folder** opens. Change the colors in the file; Nushi reads it again as you save it. If a save breaks the file, Nushi keeps its last good colors and says what's wrong on its card.

## Change the fonts

Nushi comes with its own fonts. You can use any font installed on your computer instead: one for the app's text, one for code, and one for the terminal.

1. Open **Settings**, then **Appearance**.
2. Under **Fonts**, click the menu beside **App** and pick a font. The whole window changes at once.
3. Beside **Code**, pick a font for code in chats, diffs and files.
4. Beside **Terminal**, pick the terminal's font and its size.

The list is long: type a few letters to find a font. To go back, pick the first font in the list, the one marked **bundled**. On a Mac, **System** is the font macOS itself uses.

**Settings**, then **Terminal** has the terminal's font and size too, beside a preview. The phone always uses Nushi's own fonts.

## Change a keyboard shortcut

You can give any action its own key, or none. The menu bar, the command palette and the tooltips then show your key.

1. Open **Settings**, then **Keyboard shortcuts**. To find an action, type in **Search actions and keys**: part of its name, its group, or a key as shown or in words (`cmd k`, `ctrl tab`). Esc empties the search.
2. Click the action's key, at the right of its row (or anywhere on the row). It reads **Press keys…**.
3. Press the new keys. Hold ⌘, ⌃ or ⌥ with them (Ctrl or Alt on Linux), or press a function key. Esc leaves the key as it was.

If another action has that key, the row says which: click **Take it** to move it here, or **Cancel**. A key macOS, your desktop or a text box needs is refused, with the reason under the action's name.

A key you chose is tinted in the accent colour, with an arrow beside it that puts the action's own key back. Point at a row (or Tab to it) for the **×**, which leaves its action with no key: its key then reads **None**. **Reset all to defaults** puts every key back.

Some actions have a second key, shown in their row as **Also** and the key: ⇧⌘] and ⇧⌘[ for the next and previous tab, and ⇧⌘P for the command palette. You can't change them. Each works only while its action keeps its own key: give the action another key or none, or give the second key to another action, and it stops working and goes from the row. It comes back once that's undone.

The keys at the bottom, under **Fixed**, can't be changed.

## Send a message

Type in the box at the bottom and press **⏎** to send. **⇧⏎** starts a new line.

Rather press Enter for new lines? Turn on **Enter starts a new line** in **Settings › General**. Then **⏎** starts a new line and **⌘⏎** (or the Send button) sends. This goes for every box where Enter sends: a reply, a review comment and a subagent's box too. The phone always sends with Return.

Typing Japanese, Chinese or Korean, **⏎** first confirms what the input method is composing and sends nothing; press it again to send. **Esc**, the arrows and **Tab** go to the input method too until it's done.

Misspelled words get a dotted underline once you move on from them. Click one for suggestions, or press **⌘;** for the next one; **⏎** takes the first suggestion. The same goes for the boxes where you write to people: comments, replies, reviews and a pull request's description. Turn it off with **Check spelling while typing** in **Settings › General**.

The box shows Markdown as you write it: `**bold**`, `*italic*`, `~~struck~~`, `` `code` ``, `[links](https://example.com)`, headings, quotes and lists. The stars, backticks and brackets fade away once a pair is closed and come back, dimmed, when the cursor is inside it, so you can still edit them. A heading's `#`, a quote's `>` and a list's `-` always show, dimmed. What's sent is exactly what you typed, markers and all. Reviews, replies, comments and a subagent's box do the same.

You don't have to click the box first. Start typing anywhere in the chat and the letters go into the box. (A menu, a dialog or another text field keeps what you type.)

- **Attach files or images**: click the **+** in the box and pick **Add files or photos** (**⌘U**), drop files on the chat, or paste a picture. If the agent can't take pictures, Nushi says so and leaves the picture out.
- **Mention a file**: type `@` and pick one.
- **Slash commands**: type `/` to see the agent's commands.
- **Paste a reply into a code block**: type three backticks and **⏎**, paste, then type three backticks to close it. The reply's own code blocks have fences too, so the box makes your block's fences one backtick longer (four) as you paste, and the reply shows as one block when sent. **⌘Z** undoes the paste and the longer fences together.

## Run a command

Start a message with **!** to run it as a command instead of sending it, as in Claude Code. Its output goes to the agent with your next message, so you can ask about it.

1. Type `!` and the command, for example `!git status`. The box is in command mode: a darker fill, a coloured ring all round, a terminal mark where the `!` is, and **Run** in place of Send.
2. Press **⏎** (or click **Run**). The command runs in the chat's folder, in a terminal of its own, and a card with its output appears over the box.
3. Write your message and send it. The card's command and output go with it. Click **✕** on the card to drop it instead.

- **While it runs**, the card has a spinner. Its terminal icon (**Show in the terminal**) opens its terminal, to answer a question it asks; **✕** stops it, and then nothing is sent.
- **It runs right away**, even while the agent is working. Other cards and files in the box stay for your message.
- **Your login shell runs it**, as a new terminal would, but not your interactive setup: aliases and functions you set up only in `.zshrc` or `.bashrc` aren't there.
- **To send a message that starts with !**, put a space before it.
- Only in the desktop app, and only in the chat's own box. On the phone or in a side chat a message starting with `!` is sent as it is.

## Send while the agent is working

You can send a message before the agent finishes. Type your message, then:

- **⏎, or the Queue button,** puts it in line, as a pill over the box. If the agent takes input while it works, it gets the message right away. Otherwise the message goes when the current turn ends. You can edit or remove a pill, or send it now: the turn stops and it goes. If it can't go, it stays in line.
- **⌘⏎, or the Stop and send button,** stops what the agent is doing and sends your message at once.

With **Enter starts a new line** on, **⌘⏎** queues and **⇧⌘⏎** stops and sends. The box's hint and the buttons' tooltips show the keys.

## Stop the agent

Press **Esc**, or click the round red **Stop** button at the end of the box's row. Queued messages wait until you send again. With Vim mode on, press **⌃C** instead (Ctrl+C on Linux and Windows).

## Copy text from a chat

Text you select in a chat copies as Markdown, so code keeps its backticks and a list its markers when you paste it into a prompt, a pull request or a note.

1. Select the text with the mouse (or with Vim mode's keys).
2. Press **⌘C** (Ctrl+C on Linux), or right-click it and click **Copy**.

To copy it as it shows instead, press **⇧⌘C** (Ctrl+Shift+C on Linux) or click **Copy as shown**. A word you select inside bold text or a code span copies bare, with no markers. To make as shown the default, set **Copy selected text as** to **As shown** in **Settings › General**; then ⇧⌘C and **Copy as Markdown** give the Markdown. A Markdown preview, a GitHub issue or pull request and a Jira issue copy the same way. **Reply** and **Side chat** always quote the Markdown, which is what the agent reads.

## Select text from the keyboard

With Vim mode on, you can move a cursor through the transcript and select text as in Vim, then copy it, reply to it or ask a side chat about it.

1. Open **Settings**, then **General**, and turn on **Vim mode**.
2. In the message box, press **Esc**. A cursor shows in the transcript, and a pill at its bottom left says **Normal**.
3. Move with `h` `j` `k` `l`, `w` `b` `e`, `0` `$`, `{` `}`, `gg` `G`, or ⌃D and ⌃U, and `f` with a character to jump to it on the line. A number first repeats a move (`3j`). Press `/` to search: type, then press Enter to put the cursor on the match, and `n` or `N` for the next or previous one.
4. On a folded thing, such as a **Thought** or a tool call's row, press `zo` to open it, `zc` to close it, or `za` or Enter to do either. Inside what's open, `zc` closes it and the cursor goes back to its header.
5. Press `v` to select characters or `V` to select whole lines, and move to grow the selection. The pill then shows the keys to reply and to ask a side chat.
6. Press `y` to copy it, `r` to reply to it, or `s` to ask a side chat about it. In Normal mode, `yy` copies the cursor's line. `y` copies as Markdown unless you chose **As shown**; **⇧⌘C** copies the other form.
7. Press `i` (or click the box) to go back to writing.

With Vim mode on, Esc never stops the agent: ⌃C does. Settings › Keyboard shortcuts lists every Vim key while the setting is on, and you can change any of them there, Esc and ⌃C included: click a row and type the new key, or two keys in turn. A key that clashes with another is refused, with the reason.

## Get back to the latest

Scrolled up, a small round button at the bottom middle of the chat takes you back down. Click it and the chat follows the agent again. Its tooltip says **Jump to latest**.

- **Idle**, it shows a down arrow.
- **While the agent works**, the same button shows Nushi's mark in the colour of a working chat's dot, its rings turning. Point at it and it shows the arrow. With Reduce Motion the mark stands still.
- **When something below needs you**, it turns amber and says **Needs you**, whatever the agent is doing.
- **On the phone** it's at the bottom right, where your thumb is: a round down arrow, or the mark while the agent works.

## See how long the agent has worked

While the agent works, the line under the chat says what it's doing and how long it has worked, such as **1m 04s**. A turn you watch end says how long it took, such as **Done in 2m 30s**.

- While a permission or a question waits on you, the line says **Waiting for you** and the time stops. Your wait isn't in the time, nor in **Done in**.
- While an older Nushi still runs in the background, the time counts from the turn's start, your waits included, until Nushi restarts on its own.

## See how long a step took

Each step the agent takes (a tool call) has a row that ends with how long it ran, such as **12s**. While the step runs, the time counts up. A folded group of calls, such as **Ran 3 commands**, ends with the time from its first call's start to its last call's end.

- A call that asked your permission counts from when you allowed it. A call you denied shows no time.
- Nothing shows for a call that took under a second.
- Calls from before Nushi saw the chat (resumed from a terminal, or replayed by the agent) have no time.
- A call still running when the turn ends stops counting there.

A call to an MCP server's tool reads as the tool and then its server in brackets, such as **search_issues (github)**, in Claude and Codex chats alike. Click it to see what the agent sent (**Input**) and what came back (**Output**). Calls made while an older Nushi ran show as the agent named them until Nushi restarts on its own.

A subagent is a helper the agent starts for part of a task. Its row shows how many tools it used and the time it actually worked, such as **6 tools, 3m 12s**. Its clock stops while it waits for a message. Once a Claude subagent is done, its row also shows the tokens it used, before the time: **39 tools, 182k tokens, 7m 55s**, then a check mark. Other agents don't report tokens, so their subagents show only the tools and the time. No cost shows: Claude counts a subagent's cost in the chat's total, not on its own.

## Follow the agent's plan

When the agent keeps a to-do list, its plan stays over the box until every step is done, even after the turn ends. It shows "Plan 2 of 5 done", a progress bar, and the steps, with a dot on the one being worked on.

- **To make it one line**, click the plan's bottom line (or press Enter on it). Collapsed, it shows the count and the step being worked on. Click it again to see every step.
- Your choice holds for every chat, and after you quit.
- On the phone the plan shows as one line. Tap it to see the steps.

In the conversation, the plan's place says "shown over the box" while it's there. Once it's done or a new plan replaces it, its card shows there again.

## Follow a workflow

Claude can run a workflow: a script that has many subagents work in phases, in the background. Its card shows in the chat where Claude started it. The chat counts as working until the workflow ends.

1. Read the card: its name, the phase it's in with its progress ("Review 5/7"), how many agents run, the tokens they've used so far, and how long it has run. No cost shows: Claude doesn't report one for a workflow. At the end a check mark says it's done; otherwise it says failed or stopped.
2. To see its phases without leaving the chat, click the card, or the chevron (›) at its start. The card opens in place: what the workflow does, then each phase with its progress and the subagents running in it. The phases still to come follow, each with an empty circle and **planned**. Click again to close it.
3. Click the pane button at the card's end to open the **Workflow pane**. It lists each phase with all its subagents, their state, tokens and time, then the phases still planned. A phase the workflow ended before reaching says **not reached**.
4. Click a subagent to read its steps. **All agents** (←) goes back.
5. To stop it, point at the card and click **Stop**, or use Stop in the pane's header. It stops at once, even while Claude works, and nothing is added to the conversation.

If a workflow writes nothing for an hour, it says "no activity for 1h" and shows an amber warning sign, on its card, in its pane and on its worktrees' rows, and it no longer counts as working. It still ends only when Claude says so.

While a workflow runs, you can't move or rewind the chat, because that would stop the workflow. Stop it first, or wait for it to end. The same goes for a subagent or a background command (Claude's Monitor too) still running in the background.

## Pick the mode, model and effort

The agent's own options are in the box's bottom row, after the **+**. (In a side chat and on the phone, they're under the box.)

- **First, the mode.** The agent's permission mode (for example Auto or Plan) decides what it may do without asking. It's the only permission control; Nushi has none of its own.
- **Then the model** and its effort. Click to switch models. The menu also has **Effort** and **More models**. With Ante, when you have more than one provider set up, the models are grouped by provider, and picking one from another provider moves the chat to it.
- **The ⋯ button** holds any other options the agent offers.

A chat remembers your picks, and a new chat starts with the ones you last picked for that agent.

## Answer the agent ("Needs you")

When the agent asks permission to run something, or asks a question, the chat **needs you**:

- A card shows in the chat: a **Permission** card with the agent's choices (such as Allow or Deny), or a question card with **Send** and **Skip** (**Submit** once it asks several questions).
- The chat's dot in the sidebar turns amber and its row says **Needs you**, and Nushi's app icon shows how many chats need you.
- If you've scrolled up, a **Needs you** chip takes you down to the card.

Nushi never answers for you.

### Answer a question

Click an option to pick it. Nothing is sent until you press **Send** or **⏎**, so you can add to your pick first. Your pick is highlighted and the other options dim; on a question that takes several answers, each pick gets a check instead.

- Type in the box under the options to add context. A bar under the box shows your pick, and **With note** once you've typed.
- Click **×** on the bar (or press **Esc**) to unpick. Your text is then the answer itself, and the options dim.
- With nothing picked, the box's text is your answer.

The agent gets your pick as the answer and your text beside it: as a note on the pick with Claude and Codex (questions with one answer) and Ante (any question), and as one more answer otherwise. The answered card shows **Note:** and your note after your pick, greyed.

### Answer a question from the keyboard

A new question card takes the keyboard when nothing else is using it.

- Press an option's number to pick it. If the box is empty, that sends it at once (or goes on to the next question); with text in the box it only picks.
- **↑** and **↓** pick the option above or below, round again at either end. They work in the box too, so you can keep typing.
- Start typing to write in the box. You don't need to reach it first: the letters go there. In the box, numbers and spaces are just text.
- **Esc** unpicks. With nothing picked, Esc in the box takes you back to the options and keeps what you typed.
- **⏎** sends, or goes on to the next question. **←**, **→** and **Tab** move between questions.
- On a question with several answers, **↑** and **↓** move through the options and the box, and **Space** ticks the one you're on.

### Pick or type, with OpenCode and oh-my-pi

On a question with one answer, OpenCode and oh-my-pi take text in the box in place of a pick, so Nushi sends one or the other.

- There's no bar under the box: your pick or your text is sent, not both.
- Typing in the box unmarks the option you picked. The box says **Type your own answer in place of your pick…** while an option is picked.
- Picking an option keeps what you typed, greyed, with **Not sent:** in front of it. Type in the box again to send your text instead; deleting text keeps your pick.
- The answered card shows only what was sent.

### See every option of an answered question

Once you answer, the question card shrinks to your answers. To see everything it offered:

1. Click the answered card's title line, or the chevron at its end.
2. Each question shows in full with all its options; the ones you chose are marked, the rest are greyed.
3. Click the line again to close it.

Skipped questions open the same way. Nothing in the open card can be clicked to change an answer.

## Get notified

Nushi notifies you when a chat needs you, a turn ends, or a turn fails, and when one of Claude's workflows finishes, fails or stops. Click one to open its chat. Pick which you get, and the sound, in **Settings › General › Notifications**: a workflow that finishes goes with **A turn ends**, one that fails or stops with **A turn fails**.

## Rewind a message

Rewinding takes the chat back to just before one of your messages.

1. Point at one of your messages and click its rewind button (**Rewind to here**).
2. Click **Rewind** to confirm.

Or press **Esc** twice in the box and pick a message. That rewinds at once.

The agent forgets everything from that message on, and the message goes back in the box for you to edit. Files are not rewound: the agent's changes on disk stay.

## Fork a chat

A fork is a new chat that starts with this chat's conversation so far and then goes on separately. The original chat stays as it was.

- **Fork** in the chat's **⋯** menu (or **Fork chat** in ⌘K, or **Fork** in the phone's **⋯**) forks all of it.
- **Fork from here**, under one of the agent's messages on hover, forks up to that message.

The fork opens, and a toast says **Forked into a new chat**. If you forked by mistake, click **Undo** in the toast within ten seconds. Nushi deletes the fork and the agent's session for it, and takes you back to the chat you forked from. The original chat and its history are never touched. Once you send a message in the fork, or it starts working, Undo goes away. Delete the fork from its menu instead. If the delete fails, the toast says why and the fork stays in the sidebar.

## Ask a side question

Press **⇧⌘B** to open a **side chat** beside the main one. It knows the conversation but doesn't add to it, so you can ask "why did you do that?" without sidetracking the agent; an empty one says so. ⇧⌘B hides it again. **Keep as chat** makes it a chat of its own.

**×** ends it at once. If it has messages, Nushi archives it instead of deleting it, and a toast says **Archived side chat**:

- Click **Undo** in the toast (within ten seconds) to bring it back beside the chat, as it was.
- Later, find it in **Archived** as "Side chat of" the chat's title. Delete it there if you don't need it.

If Undo can't bring it back (the chat was deleted or archived, or has another side chat open), the toast says so.

An open side chat outlives an update: it comes back beside its chat, as you left it, with what you'd written in its box. If its agent no longer has it, Nushi archives it as **×** would and the chat says so.

## Work in a worktree

A worktree is a separate copy of your repository on its own branch. To keep a chat's work apart from your checkout, click **New worktree** under the box before the first message. It shows only when the chat's folder is a git repository. The chat gets its own worktree, on a new branch named after the chat. Review its work in the **Changes** tab: see [Reviewing changes](Reviewing-changes).

Claude can also enter a worktree on its own. The chat doesn't follow it by itself, so its folder, **Changes** and terminals stay where they were. To move the chat into that worktree:

1. Find the call's row (**EnterWorktree**) in the chat.
2. Click **Move chat here** at the row's end.

The button is greyed out while the agent works or waits on you; it works once the agent is done. It goes away once the chat is in that worktree, or after Claude leaves the worktree again.

## Find text in a chat

Press ⌘F in a chat to find text in it, all of it, even the part of a long chat you haven't scrolled up to yet.

1. Press **⌘F**. The find bar opens at the chat's top right.
2. Type. It goes to the newest match, the one nearest the end, and counts the matches in the whole chat from there ("1 of 9").
3. Press ⏎ (or ↑) for the next older match, ⇧⏎ (or ↓) for the next newer one. Past the oldest it goes round to the newest.
4. Press **Esc** to close it.

A match further up than what's loaded takes a moment: Nushi loads that part of the chat and goes to it. It finds in what the chat shows (messages, thoughts, tool rows and their output), not in diffs, plans or images, and ignores case.

## Find an old chat

- **⌘K** finds any chat by title. Press it again to close the palette; ⌘P there opens a file instead.
- **Settings › Chat history** lists past chats, searchable by title and folder. Click a title to open it.
- For a session you started in a terminal, press **⌘N**, highlight the agent and click **Sessions** (or →).

## See what the agents used

Settings has a Usage page (today's spend at the bottom of the sidebar opens it): what your chats spent and the tokens they used, by day, agent, model and project, and the chats that cost the most. Where an agent reports your account's limits (Claude's 5-hour and weekly ones), they show there too.

1. Open **Settings**, then **Usage**.
2. Pick **7 days**, **30 days**, **90 days** or **All**. Nushi remembers your pick.
3. Point at a day in the chart for its spend, tokens, cached tokens and turns.
4. Click a chat under **Costliest chats** to open it.

Spend is what the agent reports. On a subscription that's what the API would charge for the same tokens, not what you pay. Codex and Ante report no cost, so the page says so and counts their tokens. Tokens are what was sent and received fresh. **Cached** is what the agent read back from its cache, apart from the tokens: it's often many times the tokens, and much cheaper. A limit shows as the agent last said it, and changes only while one of its chats runs. Usage counts from the first turn after you updated to a version that keeps it; turns Nushi runs out of sight, such as a commit message it drafts or a workflow's agents, aren't counted. The phone doesn't have this page.

## Good to know

- **Chats belong to your agent.** Each is the agent's own session, so its own resume command, run in the chat's folder, picks it up in a terminal.
- **Quitting Nushi doesn't stop your agents.** A background helper (the daemon) keeps them and the chat's terminals running. More on terminals in [Previews and terminals](Previews-and-terminals).
- **The card at the bottom of the sidebar** shows what today's turns cost and how much memory Nushi uses. Click the spend to open **Settings › Usage**. Click the memory to see each awake chat's share, with **Sleep** beside it. The spend counts from midnight and doesn't show on a day with no cost, such as when your agents report none.
- **Two dots mean work goes on in the background.** When a turn has ended but its subagents or commands still run, the chat's dot in the sidebar and on the phone is two dots side by side in the working colour; every few seconds they spin like two droplets, merge into one and split again. Hover over them to see how many tasks run; they're listed in the chat's **Background tasks**.
- **Idle chats sleep** after 30 minutes: the agent stops, and your next message wakes it. A sleeping chat's row in the sidebar has no dot and is faint and in italics (unless a turn it finished is still unseen); its header says **Asleep**. Change it in **Settings › General › Sleep idle chats**.
- **Tasks cut short are named.** If a chat's agent stopped while its background tasks ran (you chose **Sleep**, **Reload** or **Restart now** anyway, or the agent crashed), the chat says which when it next opens, once. Claude is told with your next message; Nushi sends nothing itself.
- **Wake a chat without sending anything**: open its **⋯** (or right-click it in the sidebar) and choose **Wake**, where **Sleep** is while it's awake. The chat shows it's opening, as after a restart; if it can't, it says why and offers what helps: **Try again**, **Move…** when its folder is gone, or **Agents…** (Settings › Agents) when its agent isn't installed or is too old.
- **Old chats stay asleep after Nushi restarts.** Looking at one doesn't start its agent. Your next message does, or **Wake**. A chat you used in the hour before the restart wakes when you open it.
- **An agent that quits says why.** The chat's notice, or the error when a chat can't start, gives how it ended (`exit 1`) and the error line it printed last, with anything that looks like a key masked; when its CLI is a version Nushi wasn't tested with, it also says which versions it was. In **New chat** that agent is dimmed with its reason beside it, on up to two lines; hover over it for all of it. Its whole output is in the daemon's log: **Settings › Logs & advanced › Show logs**.
- **A dialog that asks something keeps the keys.** While it's open, the app's keys and the menu bar's items do nothing (but Quit), so the chat it names can't change under it. Answer it or press **Cancel** first.
- **Rewind, forks and side chats** show only for agents that support them.
- **Don't use a session in Nushi and a terminal at once.** Both would write to it.
- **Chats outlast Claude's cleanup.** Claude Code deletes sessions after 30 days by default. Nushi never removes a chat because of it: the chat stays, read-only, showing Nushi's copy of its transcript, with **Delete…** and **Start a new chat here**. Only you delete a chat. A chat with no copy yet (last used before Nushi kept them) gets one first: a few an hour, Nushi opens such a chat for a moment, Claude replays it from its own files (no prompt, no tokens), and it goes back to sleep. For a chat Claude has compacted, that copy starts at Claude's summary, since Claude no longer has the earlier part. A copy you cleared in **Settings › Chat history** isn't made again until you use that chat.

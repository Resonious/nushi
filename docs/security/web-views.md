# Web views, previews and diagrams

Mermaid, the show tool, page previews, browser tabs and the local-network block, find in a page, and pages on Linux and Windows.

Entries run from the most exposed to the least.

Back to the [security notes](../security.md): the trust model, the other pages and how to add an entry.

### Browser tabs: what a tab loads

A tab is a WKWebView that loads any site, as a browser does. A page could try to read the disk, open apps or leak what's typed.

- **Runs:** any http or https site's page, with its scripts and the network, as in a browser.
- **Limits:**
  - The main frame loads http or https to any host, and `about:blank` (`browserNavigation`).
  - What a page links, redirects or sends `location` to loads in the tab, as in a browser.
  - `file:` goes nowhere, frames included, so the page can't read the disk.
  - A `file:` address the user types opens that file's preview instead. The daemon's watch decides on it, as for a click in the Files pane.
  - In the main frame every other scheme goes nowhere too. No app opens for `zoommtg:` and the like.
  - A frame loads what it likes but a file: another site, `data:`, `about:srcdoc`.
  - A `mailto:` opens Mail only within a second of a pointer's press in a web view. So a page can't open an app by itself.
  - A key press counts for nothing there. People type into a page, and its script sees Space or Return first.
  - The address field searches nothing. Text that isn't an address loads nothing, so what's typed goes to no search engine.
  - No script message handlers, JavaScript channels or console handler. Nothing from a page reaches Nushi.
  - Scripts can't open windows (`javaScriptCanOpenWindowsAutomatically` off). A link with a target loads in the tab.
- **See:** [ADR 0094](../adr/0094-browser-tabs-for-local-web-servers.md), `Browser.swift`.

### Browser tabs: the local-network block

A site's page can't reach this Mac or the local network. WebKit has no private-network check of its own, so a page in Safari can.

- **Limits:**
  - A content rule list on the tab's web view blocks the addresses below: `localNetworkRules` in `browser_local.dart`, `LocalNetwork` in `Browser.swift`.
  - It is put on before the tab's first load. A tab that can't have it loads nothing.
  - It blocks every load of any kind: frames, scripts, images, fetch, XHR, WebSockets.
  - The addresses are listed below, with a user name or a trailing dot or not.
  - It does not apply when the page on top is at such an address itself. A dev server keeps the whole network.
  - It does not apply when the page on top is at a site the user let through. See the next entry.
  - Only the latest list of sites let through goes on a tab. An older one that finishes compiling after it is dropped, so a site taken off stays off.

  ```
  localhost, *.localhost, 127.0.0.0/8, [::1]   loopback
  0.0.0.0/8, [::]                               reach this Mac
  10.0.0.0/8
  172.16.0.0/12
  192.168.0.0/16
  100.64.0.0/10                                 carrier-grade NAT, where a VPN mesh such as Tailscale puts its devices
  169.254.0.0/16                                a cloud's metadata server among them
  fc00::/7
  fe80::/10
  [::ffff:…]
  *.local
  ```

  - Tested in a probe app (2026-11-06): a page at `http://public.example/`, and loopback servers that logged each request.
  - The rules stopped a site's images to `127.0.0.1`, `localhost`, `localhost.`, `app.localhost`, `[::1]` and with a user name.
  - They stopped a site's fetch, XHR, frame and WebSocket to localhost.
  - They let all of them through for a site let through, and for a page at `127.0.0.1`.
  - They let a typed load of localhost from the site's page go.
  - A script's `location` to localhost went past them. That is why the navigation rule exists.
- **Not covered:**
  - Untested: a subresource's server redirect to a local address. Apple says WebKit checks a redirect's address against its rules.
  - Untested: fetches from a worker or a service worker, and which top URL they match.
  - A content rule list can't close a public name that resolves to a local address: `127.0.0.1.nip.io`, `localtest.me`, DNS rebinding.
  - It can't close WebRTC's ICE and STUN to the network.
  - A dev server should check the `Host` and `Origin` of what it's sent.
- **See:** [ADR 0094](../adr/0094-browser-tabs-for-local-web-servers.md).

### Browser tabs: sites let through to the local network

The user can let a site reach the local network. The content rule list doesn't apply when the page on top is at a site let through.

- **Writes:** `localNetworkSites` in `app.json`. Hosts only, each its own `unless-top-url` pattern.
- **Limits:**
  - The ⋯ menu's Local network access lets the site showing through, or takes it off.
  - In that menu, a local page's row is fixed at Allowed.
  - A host a rule can't hold is fixed at Blocked.
  - Manage allowed sites… lists the sites, each removable.
  - It clears them all after a confirmation.
  - It adds one the user types, read as the address field reads it (`addressOf`).
  - A typed site is held to the same rules (`siteToAllow` in `allowed_sites.dart`).
  - A local address needs no entry. A host a rule can't hold is refused.
  - Nothing else adds a site.
- **See:** [ADR 0094](../adr/0094-browser-tabs-for-local-web-servers.md).

### Browser tabs: a site's page navigating to a local address

WebKit treats a main frame's load as its own top page, so the content rules would let it pass. A navigation rule closes that path.

- **Limits:**
  - `browserNavigation` drops a site's page sending the tab to a local address. The pane says the site can't open it.
  - That covers a link, a form, a script's `location` or `history`, and a redirect.
  - Only two main-frame loads reach a local address from a site's page.
  - One: a load the user typed, or a chat's link opened.
  - Two: the history item the user's Back, Forward or Reload goes to.
  - Each is let go only within a second of the ask.
  - Each is let go only for that address and WebKit's kind of navigation for it (`NavigationSource`).
  - `CommitWatch` in `Browser.swift` keeps each main-frame navigation's `WKNavigationType` for the app. `historyItem` names the item.
  - So a script that navigates while the user's load waits gets nothing.
  - A Back or Forward with no item asks nothing.
  - A navigation is judged by the page last committed, not an address typed and still loading.
  - A server's redirect is judged by the address that redirected. So a site a local page linked to can't redirect the tab to the network.
  - WebKit says a navigation is a redirect only privately, by `_isRedirect`. It is read only where it's there.
  - Without it, a navigation while a load is let go is judged by the stricter of the page on screen and that load.
  - So a missing flag can't let a site's redirect pass as a local page's.
  - Tested in a probe: it saw the kind and redirect flag of typed loads, redirects, Back, Reload and a script's `location`.
- **See:** [ADR 0094](../adr/0094-browser-tabs-for-local-web-servers.md), `Browser.swift`.

### Browser tabs: the address bar

The bar must show the page really on screen. A page could otherwise start a load to a site that never answers and keep its own form up under that site's name.

- **Limits:**
  - The bar's address is the page on screen (`PageAddress`).
  - It moves when a load commits, told by `CommitWatch` in `Browser.swift`.
  - `CommitWatch` stands in front of the plugin's navigation delegate and passes it everything.
  - Between commits it moves only within the shown page's origin.
  - The reason: WebKit's URL, the plugin's only report, is a navigation's from its start.
  - A tab whose watch can't be set loads nothing.
  - An address with a user name in it loads nothing, typed or followed.
  - The bar and a failure's heading never show a user name.
  - Out of the field's focus, the host is set apart.
  - A host too long is cut from its start, so its end stays in sight.
  - A page over plain http from another machine has "Not secure" in the bar (`notSecure`).
  - This Mac's pages, `*.localhost` included, don't.
  - A page's title and address are shown with their bidi and control marks visible.
- **See:** [ADR 0094](../adr/0094-browser-tabs-for-local-web-servers.md).

### Browser tabs: plain http

Web content may load over plain http. The exemption reaches every web view of the app.

- **Limits:**
  - `Info.plist` exempts web content from App Transport Security (`NSAllowsArbitraryLoadsInWebContent`).
  - Without it, http to `example.com` failed with -1022 in a probe app.
  - Apple documents localhost, IP addresses, unqualified and `.local` names as exempt already.
  - A file's preview keeps its main frame on its file. Only its subresources gain http.
  - The diagrams' web view keeps its main frame on mermaid.html. Only its subresources gain http.
- **See:** [ADR 0094](../adr/0094-browser-tabs-for-local-web-servers.md).

### Browser tabs: certificates, sign-in prompts, downloads and permissions

A tab takes WebKit's defaults where the plugin offers no hook. There is no way past a bad certificate.

- **Limits:**
  - A certificate WebKit doesn't trust fails the page, with no way past it.
  - The pane names the address that failed and says its certificate isn't valid, over WebKit's reason.
  - There is no `setOnSSlAuthError`, so WebKit's default handling applies.
  - The probe saw this for a self-signed and an expired certificate (-1202).
  - Basic auth gets WebKit's default too, which fails.
  - The plugin has no downloads. A response WebKit can't show stops the load.
  - Camera and microphone requests are refused. The app declares neither to macOS.
  - A location request gets WebKit's default.
- **Not covered:**
  - Untested: that a response WebKit can't show stops the load.
  - Untested: what a location request does.
- **See:** [ADR 0094](../adr/0094-browser-tabs-for-local-web-servers.md).

### Browser tabs: logins and stored site data

Tabs keep a site's cookies and storage, so its logins last. Any tab's page of that site uses them, and there is no private window.

- **Writes:** WebKit's default persistent data store, the only one the plugin reaches. It is apart from Safari's.
- **Limits:**
  - A site's cookies, so its logins, and its storage stay there for any tab's page of that site.
  - File previews use that store too, but send and keep no cookies. So a page the agent wrote can't act on what a tab signed in to.
  - Between sites, WebKit's own third-party cookie blocking held in the probe.
  - The ⋯ menu's Clear browsing data asks first. The confirmation says it signs you out.
  - It removes every kind of website data of every site from that default store (`BrowserData` in `Browser.swift`).
  - That is `WKWebsiteDataStore.allWebsiteDataTypes`: cookies, local and session storage, IndexedDB, caches, service workers.
  - It then reloads the tab showing.
  - It takes the storage of file previews' pages too. They keep no cookies.
  - It never takes the diagrams' own store in memory, and never Safari's.
- **Not covered:** there is no private window.
- **See:** [ADR 0094](../adr/0094-browser-tabs-for-local-web-servers.md), `Browser.swift`.

### Browser tabs: Save screenshot

Save screenshot writes a picture of the page. It reads nothing else of the page.

- **Reads:** WebKit's `takeSnapshot` of the part of the page in sight.
- **Writes:** a PNG, only where the user picks in the save panel.
- **See:** `Browser.swift`.

### Web links clicked in a chat

A link in an agent's message or tool output can open a page. Where it opens decides which logins it gets.

- **Limits:**
  - A link to this Mac or the local network opens in a browser tab, not the default browser.
  - That holds while Open local links in built-in browser is on (Settings › General, on at first).
  - The page then gets the tab's store and its logins there, and none of the default browser's.
  - A link to any other site opens in the default browser.
  - The same check of a link whose text names another address comes first.
  - A link with a user name goes to the default browser.
  - Only http and https open, either way.
- **See:** [ADR 0094](../adr/0094-browser-tabs-for-local-web-servers.md).

### Page previews on the Mac

An agent's HTML, SVG or PDF runs in a WKWebView with its scripts and the network on, as a page opened in a browser would.

- **Runs:** the page's scripts, with the network on.
- **Reads:** files only inside the chat's folder or the worktree holding it, else the file's own folder.
- **Limits:**
  - Only WebKit's free defaults hold, and the ones below.
  - No script message handlers. Nothing from the page reaches Nushi.
  - No cookies sent or kept. See the next entry.
  - The daemon's watch still decides which files may show: the folders through `os.Root`, or `Wrote`.
  - The web view then reads from disk itself.
  - A link inside the folder pointing out is WebKit's to refuse. Its sandbox follows the resolved path.
  - Its storage (`localStorage`, IndexedDB) is the `file:` origin's, apart from any site's.
  - Closed, a preview loads `about:blank`, so its page stops.
- **Not covered:**
  - Previews follow one rule: "we can trust what the agent writes and it's the user's responsibility".
  - So previews have no ADR, and hardening comes later.
- **See:** `Browser.swift`.

### Page previews: no cookies

Previews share WebKit's default data store with browser tabs. WebKit treats a `file:` page's frames and requests as first party, so without the rule a page could use a tab's logins.

- **Limits:**
  - A content rule list of `block-cookies` on the preview's web view (`PreviewCookies` in `Browser.swift`).
  - It is added before anything loads (`CookielessLoads`).
  - A preview whose rule can't be added loads nothing.
  - A load still waiting on the cookie rule never starts once the preview is closed.
  - Tested in a probe app (2026-11-06): a `file:` page's frame of a site another web view had signed in to got that site's cookie.
  - A frame of the same site inside another https site got none.
  - With the rule, the `file:` page's frame got none.
- **See:** `Browser.swift`.

### Page previews: leaving the page

A page could send itself, or open tabs, somewhere else. The main frame stays on its file; only a user's press lets one navigation out.

- **Limits:**
  - A navigation of the main frame away from the file opens in the default browser instead, under the rules below.
  - Only within a second of a press, or its release, in a web view.
  - Or of Return, Enter or Space pressed there: a click on a link, or a key that follows one.
  - A held key's repeats let none.
  - Each press lets one navigation out and no second. Typing in a page lets none.
  - Any other navigation is dropped. So a page that leaves on its own, by a script's `location` or a refresh, opens no tabs.
  - The window's event monitor sees these presses. Flutter doesn't, and the plugin doesn't give WebKit's navigation type.
  - Only http, https and file open, through the app that opens https. So a linked `.command` isn't run by Terminal.
  - mailto opens in Mail.
- **See:** `Browser.swift`.

### The show tool: opening a file

An agent can open a file in the preview with no click. So on the Mac a page runs on the harness's ask alone.

- **Reads:** only what a tool row's Preview could open (`filewatch.Allowed`, `filewatch.Artifact`, `filewatch.Check`).
- **Limits:**
  - That is a regular file, links followed but not out of the folder.
  - Its path is bounded: 4096 bytes, no NUL.
  - A refusal uses fixed text, because `tools.Service` logs a tool's error.
  - Its answer carries nothing of the file.
  - A show call never counts in `Wrote`.
  - The path reaches the app in the `show` event and the row's input.
  - Both only ask `WatchChatFile`, which checks again.
  - The card and row mark control and bidi characters in the path.
- **Not covered:**
  - Nushi adds no allow rule and lists no annotations.
  - With Bypass permissions or "don't ask again", pages open unasked.
- **See:** [ADR 0068](../adr/0068-an-agent-opens-a-preview.md).

### Files a chat wrote outside its folder (`Wrote`)

`Wrote` lets a chat open files it worked on outside its folder, such as a worktree beside it. A paired phone can read those paths too.

- **Reads:** these paths, from the preview, the show tool, file links and Mac editing.
  - A paired phone can read them too. It may call `WatchChatFile`.
- **Limits:**
  - `Wrote` counts any tool call's locations, reads and refused calls too.
  - It counts a file a workflow's agent wrote (`Workflow.written`): only its finished writes that weren't errors.
  - A path matches by exact name, never as a prefix of a path.
  - An absolute path matches once cleaned.
  - A relative path matches only inside the run's folder, else the chat's.
  - A path with `..` leading out never matches.
  - A phone's read is 5 MB at most.
  - The file's folder is opened by its path, links in that path followed.
  - The file itself, if a link, is followed only inside that folder.
  - A chat's own files outside its folder are read the same way.
  - A file whose folder is gone, such as a worktree removed after its merge, reads as not there, not as a failure.
- **Not covered:** a folder swapped for a link since the write is read through.
- **See:** [ADR 0068](../adr/0068-an-agent-opens-a-preview.md), [ADR 0034](../adr/0034-noise-between-phone-and-daemon.md).

### The show tool: opening a local address (`url`)

The show tool takes a `url` in place of the path. An agent could aim it at another machine, so only this Mac's loopback is allowed.

- **Limits:**
  - http or https to this Mac's loopback only: localhost, `*.localhost`, 127.0.0.0/8, `[::1]`.
  - No user name, and no space, control character or backslash.
  - Its host is read as a browser reads it (`launchfile.LoopbackURL`), so no spelling reaches another machine.
  - The daemon sends the url as it read it (`show_url`).
  - The app opens it in a browser tab. The tab's rules apply as to a typed address.
- **See:** [ADR 0100](../adr/0100-agents-run-dev-servers-and-their-logs-show.md), [ADR 0068](../adr/0068-an-agent-opens-a-preview.md).

### Which call is a show call

A file a tool call worked on may be shown. So a show call not known for one would allow the file it names.

- **Limits:**
  - Which call is a show call is read by the agent's harness, by its `ToolReader`.
  - A harness that reads no tool calls gets none of Nushi's tools.
  - A test holds every agent given them to reading its show calls (`knownagents`).
- **See:** [ADR 0068](../adr/0068-an-agent-opens-a-preview.md).

### Pages on Windows: the folder served as a site

A preview's folder is served as an ordinary https origin. The page's own script can read any file under it and, with the network, send it out.

- **Reads:** any file inside the preview's folder, the chat's or the file's own. None outside.
- **Sends:** whatever the page's script sends. The page may use the network, as on the Mac.
- **Limits:**
  - The folder is a host of its own, `https://p<hash>.nushi.example/`.
  - That host reaches no network: `.example` is reserved.
  - The host is the first 64 bits of the folder's SHA-256. Pages of two folders don't share an origin.
  - A view moved to another folder stops serving the one before.
- **Not covered:** the page's script can read any file under its folder and send it out.
  - For example a `fetch` of `.env` or `.git/config`.
  - On the Mac the page is a `file:` page instead.
- **See:** [ADR 0134](../adr/0134-the-apps-capabilities-on-windows.md).

### Pages on Windows: WebView2 and its profile

A file's preview, a Mermaid file's diagram and the transcript's diagrams show in WebView2, hosted by the app's runner. A page carries none of a browser's sign-ins.

- **Writes:** the `pages` profile's data, beside Nushi's data folder, not in it: `%LOCALAPPDATA%\Nushi.WebView2`.
- **Limits:**
  - WebView2 is Edge's engine, the runtime Windows has.
  - Browser tabs aren't in it yet. They open in the default browser, as on Linux.
  - Each web view is in-private, in a profile of its own (`pages`).
  - Nothing a page stores outlives the web views.
  - The data sits outside Nushi's folder because Chromium gives its cache folders access entries of their own. The daemon refuses those in its folder.
  - A runtime that can't make an in-private web view (no `ICoreWebView2Environment10`) makes none. The page opens in the default browser instead.
  - The diagrams' page is the app's own `mermaid.html` and the pinned `mermaid.min.js`, served from its assets the same way.
  - Nothing else loads in the diagrams' page.
  - The build downloads WebView2's SDK from NuGet at a pinned version, checked against its SHA-256 before it's used.
- **Not covered:** cookies aren't blocked, unlike the Mac's preview. In-private only keeps them from being written to disk.
  - They are sent and kept for the `pages` profile, shared by every preview and diagram, while any web view is open.
- **See:** [ADR 0134](../adr/0134-the-apps-capabilities-on-windows.md).

### Pages on Windows: leaving the page

The main frame shows the file alone. A navigation the user started opens in the default browser; any other is cancelled.

- **Limits:**
  - Any navigation but the file is cancelled.
  - One the user started opens in the default browser, by WebView2's `IsUserInitiated`.
  - That is a link clicked, or the page's script within the few seconds a browser counts a click for.
  - Never one a page starts with no click.
  - It opens http and https.
  - A file under the folder opens as itself.
  - A `file:` address opens only for a file inside the folder.
  - Never one with a host or any other UNC path. Windows would open it over SMB and so send the user's NTLM credentials.
  - Mail opens with the mail app.
  - Downloads are cancelled.
  - Every permission is refused: camera, microphone, location, notifications.
  - No web message or host object reaches the app.
- **Not covered:** every navigation inside that activation window counts as the user's. So one click can let several out, as several browser tabs. The Mac lets one navigation out per press.
- **See:** [ADR 0134](../adr/0134-the-apps-capabilities-on-windows.md).

### Page previews on the phone

On the phone a page runs in a sandboxed frame with an origin of its own. It can't reach the app's storage or device key.

- **Runs:** the page's scripts, with the network, inside a frame of `frame.html`.
- **Limits:**
  - The relay serves `frame.html` sandboxed: `sandbox allow-scripts`. The iframe has the same sandbox.
  - So it has an origin of its own: no IndexedDB, no device key, no reach into the app.
  - It has a CSP of its own that lets scripts and the network run.
  - Only the app may frame it: `frame-ancestors 'self'`, `X-Frame-Options: SAMEORIGIN`.
  - The app's CSP has `frame-src 'self'`.
  - A `srcdoc` or `blob:` frame doesn't work: WebKit gives it the app's CSP, so no inline script runs.
  - The page can post messages to the app, which listens for none.
- **Not covered:**
  - The phone's previews follow the same rule as the Mac's: "we can trust what the agent writes and it's the user's responsibility".
  - So they have no ADR, and hardening comes later.
- **See:** [Page previews on the Mac](#page-previews-on-the-mac).

### Mermaid diagrams

An agent's diagram text runs through mermaid.js in a hidden web view. A hostile diagram could try to run links or script, or hold a core busy.

- **Runs:** mermaid.js at its strict level: labels as text, no clicks or links.
- **Limits:**
  - The web view loads only Nushi's page and the pinned script. Every other navigation is refused.
  - On the Mac one hidden WKWebView draws every transcript block, one at a time.
  - Each block gets 10 s at most. A slower one fails.
  - Its web view then goes, and its WebContent process is killed by WebKit's private `_webProcessIdentifier`.
  - So someone else's diagram can't hold the rest or keep a core busy.
  - On Windows one hidden WebView2 works the same way: 10 s each at most, every call into its page included.
  - A slower one fails. Its web view is closed and a new one made for the next, so it can't hold the rest.
  - On the phone diagrams use the sandboxed frame of the page previews.
  - The phone's script comes from the relay, with `Cross-Origin-Resource-Policy: cross-origin` for that one file.
  - A parse error's message is mermaid's, about the text. It is shown as text.
  - The diagrams' hidden web view (`Diagrams.swift`) has a store of its own, in memory.
  - A Mermaid file's preview (`WebKitDiagram`) sends and keeps no cookies, as a page's preview does.
  - Closed, it loads `about:blank`, so its page stops. The diagram's filter lets that through only then.
- **Not covered:**
  - A WebKit without `_webProcessIdentifier` leaves the process to run until mermaid's own limits end it.
  - On Windows the renderer process is WebView2's to end, not killed by Nushi.
  - So a busy core may stay busy until mermaid's own limits end it.
- **See:** [ADR 0057](../adr/0057-mermaid-diagrams.md), `Diagrams.swift`.

### Pages on Linux

The app has no web view on Linux. No page an agent wrote, and no site, runs inside Nushi.

- **Runs:** GIO's app for https, started by the runner (`nushi/browser`). Never `xdg-open`.
- **Limits:**
  - A page's preview and a browser tab are placeholders.
  - A page opens only on the user's click: the placeholder's button, Open in browser, the address bar's button or Return in it, a show row's Open, a chat's link.
  - Never on the agent's `show` or a dev server's start.
  - A preview opens only the path the daemon's watch confirmed.
  - The runner opens http, https and file only. So a file isn't run by the app for its type.
  - A chat's link goes that way too, http and https only, as everywhere.
  - A show row's Open takes the agent's own argument, not the daemon's checked address.
  - So it's there only for what a browser tab would show: http or https, no user name, as on the Mac.
- **Not covered:**
  - The page opens in the default browser, in the user's own profile with its cookies and logins, under that browser's rules.
  - The Mac's preview limits don't apply: no cookie rule, no read limit to the chat's folder for a `file:` page.
  - There is no block on the local network for a site's page.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md).

### Find in a page

⌘F in an HTML preview or a browser tab on the Mac runs Nushi's find script in the page's web view. A page can learn what was searched for on it.

- **Runs:** Nushi's find script in a content world of its own (`WKContentWorld.defaultClient`).
- **Reads:** the page's visible text.
- **Sends:** nothing anywhere. Nothing from the page reaches Nushi but the count and the current match's number.
- **Limits:**
  - The code is `PageFind` in `app/macos/Runner/PageFind.swift`, its script `PageFind.js`.
  - The query and the colours are passed as arguments, never pasted into the script.
  - The colours are checked to be `rgba()` before they go in its style sheet.
  - It marks matches with the CSS Custom Highlight API in an adopted style sheet.
  - It changes nothing in the page's DOM.
  - The page's own scripts can't see or change the script's variables.
  - Nothing the find does fires an event or changes the page's DOM or selection.
  - WebKit keeps a page's own view of the registry once the page has read it. A delete from Nushi's world doesn't reach it.
  - So the script empties every range before it takes the marks away, on a new query or Esc.
  - The page keeps empty ranges, not the last query.
  - WebKit's own find (`WKWebView.find`, and the private `_findString:options:maxCount:`) is not used, and is no more private.
  - It sets the page's selection to the match (`selectionchange`, `getSelection()`).
  - It reveals `hidden="until-found"` text (`beforematch`), and focuses or blurs the window.
- **Not covered:** **a page can learn what was searched for on it** while the marks show.
  - Its scripts can read `CSS.highlights`, under the names `nushi-find` and `nushi-find-now`, and their ranges.
  - So it learns each match's text as on the page, and which is current.
  - It can read the adopted style sheet, so the colours.
  - It sees the scroll that brings a match into view.
- **See:** [ADR 0143](../adr/0143-a-page-finds-with-a-script-of-its-own.md), `app/macos/Runner/PageFind.swift`.

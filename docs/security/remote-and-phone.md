# Remote access, the relay and the phone

The Noise key, pairing, Revoke and reset, the phone web app's key and CSP, the relay's host, and Web Push.

A paired phone is a full client. Whoever serves the phone's web app can take its key. Entries run from the most exposed to the least.

Back to the [security notes](../security.md): the trust model, the other pages and how to add an entry.

### Whoever serves the web app

Whoever serves the phone's web app can serve code that takes the device key. Use the app only from a relay you run.

- **Not covered:** each of these can serve code that takes the key:
  - the relay's operator;
  - whoever takes the Pi;
  - anyone with a certificate for its name;
  - whoever can publish or replace a release's assets.
- **Not covered:** the relay's tarball has the app built in, and its sha256 sits in the same release.
- **Limits:**
  - A relay that serves the app (`-origin`) is trusted for code, not only as a pipe.
  - `-origin` is https except on this machine.
  - Its host is a name of letters, digits and hyphens, an IP address, or localhost.
  - Reason: the host goes into the CSP and the origin check as written.
- **See:** [ADR 0054](../adr/0054-the-phone-is-a-web-app-with-web-push.md), [ADR 0113](../adr/0113-the-relay-has-the-web-app-built-in.md), `relay/web.go`.

### Cloudflare in front of the project's relay

Cloudflare fronts the project's own relay since 2026-10-27. It terminates TLS for `nushi.example.com`, so it can serve altered app code that takes the device key.

- **Not covered:** Cloudflare, and anyone with that Cloudflare account, can do this, as the relay's host can.
- **Limits:**
  - Its Rocket Loader once rewrote the page's script.
  - The CSP's Trusted Types refused its loader.
  - Tailscale on the phone would keep TLS on the Pi.
- **See:** [ADR 0054](../adr/0054-the-phone-is-a-web-app-with-web-push.md).

### The phone's device key

The device's X25519 key sits raw in IndexedDB with the pairing. Script on the app's origin can take it and act as a paired device until revoked. That is code execution as you on the Mac.

- **Writes:** the X25519 key, raw, in IndexedDB, beside the pairing.
- **Limits:**
  - The relay's CSP, in the table below.
  - No third-party code.
  - An origin used for nothing else.
  - Reason: another service mounted on the same host would share IndexedDB.
  - Revoke on the Mac.
- **See:** [ADR 0054](../adr/0054-the-phone-is-a-web-app-with-web-push.md), reviewed by subagents on 2026-10-27. `relay/web.go`.

The relay's CSP:

| Part | Value | Why |
| --- | --- | --- |
| Default | `default-src 'none'` | |
| Scripts, images, fonts, connections | its own origin only | |
| Connections and images | also its own `blob:` URLs | The app reads a picked file or photo through them. Only this origin mints them. |
| Also allowed | `wasm-unsafe-eval` | CanvasKit |
| Styles | `unsafe-inline` | The engine needs it. |
| Trusted Types | required | Safari 26+ |

### Static files on the relay

The relay serves the app's files. Clients that ask for big files and never read them could try to fill its connections.

- **Limits:**
  - Static files have no bandwidth cap of their own.
  - They fall under the per-address and per-/48 connection caps.
  - They fall under a write deadline.
  - When the relay's plain connections are all open, an answer from the most crowded /48 makes way.
  - So clients that ask for big files and never read them can't keep everyone out.
- **See:** [ADR 0033](../adr/0033-the-relay-is-a-dumb-pipe.md) (2026-11-21), `relay/web.go`.

### The service worker's cache

The service worker keeps the app's files on the phone. An altered file left in its cache could outlive the server being fixed.

- **Limits:**
  - It serves from its caches only the server's own answers whose SHA-256 is the build's.
  - The build's sums are written into `sw.js`.
  - The fallback fonts' sums come from fonts.lock.
  - It installs only matching files and keeps only matching ones.
  - So nothing a script or one altered answer left there outlives the server being put right.
  - Every file goes out `Cache-Control: no-transform`.
  - Reason: a proxy in front that honours it won't rewrite a file into one whose sum fails every install.
- **Not covered:**
  - It can't tell whether the server is right.
  - Recovering from altered code means removing the app from the Home Screen, not Forget.
- **See:** [remote.md](../remote.md), [ADR 0054](../adr/0054-the-phone-is-a-web-app-with-web-push.md).

### The pairing link and QR code

The pairing link carries a one-time secret. Someone who sees the QR code within its 5 minutes but has no token is stopped only by the six-digit code.

- **Sends:** the link travels through one of these:
  - the QR code, which iOS's Camera opens as a link in Safari; the fragment stays on the phone;
  - the clipboard, which Universal Clipboard shares with your other Apple devices;
  - AirDrop.
- **Limits:**
  - The secret is in the link's fragment.
  - The app takes it out of the address once read.
  - The link is single-use for 5 minutes.
  - The six-digit code still stands.
- **See:** [ADR 0034](../adr/0034-noise-between-phone-and-daemon.md), [ADR 0054](../adr/0054-the-phone-is-a-web-app-with-web-push.md).

### Scanning a QR code in the web app

The web app can read a QR code with the phone's camera.

- **Reads:** the camera, only from a tap.
- **Runs:**
  - Frames are read in the page or in `qr_worker.js`, then dropped.
  - The decoder is jsQR 1.4.0, vendored unchanged from the npm registry's tarball, sha512 checked.
  - It is pure computation.
- **Limits:**
  - The stream stops when the screen goes.
  - The relay's Permissions-Policy allows the camera for its own origin only.
- **See:** [ADR 0054](../adr/0054-the-phone-is-a-web-app-with-web-push.md).

### Approving a pairing on the Mac

The Mac app asks Allow or Deny for any pairing it sees, whoever started it. That prompt is the app's alone, so it does not stop code that holds the token.

- **Limits:**
  - A device paired without the Mac app's own Allow is saved as unconfirmed.
  - The app's own Allow is ConfirmPairing's `here`.
  - The flag is `Device.unconfirmed` in Remote.
  - The Mac flags the device until it is marked known with It's mine.
  - The flag shows in its row's chip, in the pairing dialog, and in a notification.
  - The notification comes once per run of the app, whatever the notification switches say.
  - Every pairing is pushed to the other devices.
  - A reset never keeps a flagged device, nor names it to pair again.
  - The pairing's log line has the device's id, not its name.
- **Not covered:**
  - Anything holding the client token can turn remote access on, start a pairing and confirm it itself, before anyone answers.
  - An agent in a permissive mode holds the token. See [ADR 0024](../adr/0024-the-agent-can-read-the-token.md).
  - With the app closed no prompt is seen at all.
  - Code running as you can set `here`, mark a device known, or quit the app.
  - A later push can replace the pairing push on today's phone, because every push uses one tag.
  - So the flag shows a pairing made through Nushi while nobody looked. It does not show a pairing by a determined attacker.
- **See:** [ADR 0159](../adr/0159-revoke-and-reset-for-a-lost-phone.md), [ADR 0034](../adr/0034-noise-between-phone-and-daemon.md), `internal/api/remote.go`.

### A paired phone

A paired phone is a full client: chats, permissions, terminals, MCP, adapters. Anyone holding it can do what any client can.

- **Limits:**
  - Its own channel refuses the Mac's calls: SetRemote, StartPairing, ConfirmPairing, RevokeDevice and the others in `macOnly`.
  - The remote API has no token check, because the handshake authenticated the device.
- **Not covered:**
  - The `macOnly` refusal is a guard, not a boundary.
  - Through a terminal the phone reads the token and can make those calls.
  - Among them, it can pair a second device of its own.
- **See:** [ADR 0034](../adr/0034-noise-between-phone-and-daemon.md), `internal/api/api.go` (`macOnly`).

### The Noise key (`remote-key.json`)

The Mac's Noise key proves to a phone that it reached the Mac. Anyone who reads it can pose as the Mac.

- **Writes:** `remote-key.json`, mode 0600.
- **Not covered:**
  - Any process of yours can read it.
  - A paired device can read it too, through `GetFile` or a terminal.
- **See:** [ADR 0033](../adr/0033-the-relay-is-a-dumb-pipe.md), [ADR 0034](../adr/0034-noise-between-phone-and-daemon.md). Reviewed in milestone V and on 2026-11-04. `internal/store/remote.go`.

### Revoke

Revoke unpairs a device and makes a new Noise key and rendezvous id. A revoked device that read the key can still pose as the Mac or push to the other phones.

- **Writes:** a new Noise key and rendezvous id.
- **Limits:**
  - The old id answers with the old key for 30 days.
  - It answers only for the devices still to move.
  - A phone on a copy of the app from before 2026-11-04 moves only once it takes the update.
  - The new id goes in `Remote.id`.
  - Reason: such a phone would move to `Remote.rendezvous` with its old key.
- **Not covered:**
  - A revoked device that read `remote-key.json` can pose as the Mac to a phone that hasn't moved yet.
  - Revoke keeps the push (VAPID) key in `vapid.json`.
  - Pairing again keeps it too, because a phone sends its same subscription back.
  - So a revoked device that read `vapid.json` and `devices.json` can still push to the other phones.
  - Revoke and reset, below, replaces both keys. It has gaps of its own, listed there.
- **See:** [ADR 0033](../adr/0033-the-relay-is-a-dumb-pipe.md), [ADR 0034](../adr/0034-noise-between-phone-and-daemon.md), `internal/features/remote/remote.go`.

### Revoke and reset (`ResetRemote`)

For a lost or stolen phone. It is Mac only. It replaces the Noise key and the VAPID key and unpairs every device but the few it keeps, under Limits. A thief holding the token can call it too.

- **Writes:**
  - A new Noise key, listen key and VAPID key.
  - `remote-key.json` first, with an unfinished mark.
- **Limits:**
  - Every device is unpaired except those connected at that moment over a channel they opened.
  - A kept device must also have paired before the lost one.
  - Kept devices hear the new id on that channel.
  - The old id is waited at, with the old key, for the kept devices alone.
  - Every other id given up is dropped at once.
  - Each kept device's subscription is dropped.
  - A failure writing `remote-key.json` changes nothing.
  - A failure after it leaves the unfinished mark.
  - The mark refuses pairing until a second call or the daemon's next start finishes the reset.
  - The daemon's start finishes it before push reads `vapid.json`.
  - So nothing pairs under the old key or the old VAPID key.
  - A reset never keeps a flagged device, nor names it to pair again.
  - Start over keeps no devices.
  - The log says what it did in counts.
- **Not covered:**
  - The lost device can still answer, as the Mac, a device not yet paired again that dials the old id.
  - It can also push to that device's old subscription.
  - Both last until Forget this Mac on that device. The Mac says to do that before typing anything there.
  - A kept device whose channel was already dead is left as after a plain revoke.
  - Example: a phone put away still shows connected until the relay's 90-second idle close.
  - A kept device whose channel drops before it hears the new id is left the same way.
  - Settings names such a device as not moved yet until it connects at the new id.
  - The keep rule trusts dates and flags that the lost phone can change through the token.
  - Revoking itself and pairing its own key again makes it newer than a device of its own.
  - A key paired again otherwise keeps its first date.
  - So the reset's done step names the devices kept.
  - A kept device's old subscription still takes the old key's pushes at the push service until its next connection drops it.
  - So the done step says to reopen Nushi there before turning notifications on.
  - A thief holding the token can call it, cutting the user's devices, as RevokeDevice already allows.
- **See:** [ADR 0159](../adr/0159-revoke-and-reset-for-a-lost-phone.md), `internal/features/remote/remote.go`, `internal/api/remote.go`.

### Web Push: the VAPID key and subscriptions

The daemon signs pushes with a VAPID key and keeps each phone's push subscription. A copy of either lets someone push to the phones.

- **Writes:**
  - The VAPID private key in `vapid.json`, mode 0600. It is never logged.
  - Subscriptions, endpoint and keys, in `devices.json` with their device.
- **Limits:**
  - Subscriptions are never sent to clients. The API says only on or off.
  - A subscription is removed by Revoke, Revoke and reset, or a 404/410.
  - Only a device's own channel sets its subscription or view.
  - Only the Mac sends a test.
- **Not covered:**
  - A removal makes the daemon forget the subscription. At the push service it still takes pushes signed with the old VAPID key.
  - That lasts until its device unsubscribes: Forget this Mac, or a kept device's next connection.
  - Revoke and reset replaces the VAPID key. See [ADR 0159](../adr/0159-revoke-and-reset-for-a-lost-phone.md).
- **See:** [ADR 0054](../adr/0054-the-phone-is-a-web-app-with-web-push.md), `internal/features/remote/push.go`.

### Web Push: sending a push

Each push goes to a third-party push service. That service sees some metadata in clear, but none of the chat.

- **Sends:**
  - Only to https on 443 at Apple's, Google's, Mozilla's or Microsoft's push services.
  - The host must be a plain host name: no IP literal, zone or port.
  - Through the Mac's proxy.
  - No redirects followed.
- **Sends:** the payload is the title, the kind, the agent and the chat's id. Nothing of the chat's.
- **Sends:** a new pairing's push has kind `paired` and goes to the other devices.
  - Its title carries the new device's name.
  - Its topic is a hash of that device's id.
- **Writes:** a failure is logged without the endpoint. The push service's answer is logged by status only.
- **Not covered:** the push service sees these in clear:

| Seen | What it tells |
| --- | --- |
| `Topic` | A hash of the chat's id and the kind. It links a chat's pushes of a kind. Not reversible. |
| `Urgency` and `TTL` | They tell a prompt or question from a turn's end. |
| VAPID `sub` | The relay's host. |
| Time | When each push was sent. |
| Padded size | The size after padding. |

- **See:** [ADR 0054](../adr/0054-the-phone-is-a-web-app-with-web-push.md), `internal/webpush/webpush.go`.

### The proxy's PAC file

The Mac's proxy setting can point at a PAC file. That file is code, and Nushi runs it to pick a proxy.

- **Reads:** the PAC file, fetched directly.
- **Runs:** the PAC file, by CFNetwork in osascript.
- **Limits:** it is asked only `scheme://host:port/`.
- **See:** [ADR 0033](../adr/0033-the-relay-is-a-dumb-pipe.md), [ADR 0034](../adr/0034-noise-between-phone-and-daemon.md).

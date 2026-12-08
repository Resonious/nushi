# Updates, releases and signing

The update check, Homebrew updates, the relay's self-update, the release workflow's tokens, release signing, and known advisories.

Most entries here come back to one fact: whoever can publish a release on `afrase/nushi` or push to `afrase/homebrew-tap` decides what users run.

Back to the [security notes](../security.md): the trust model, the other pages and how to add an entry.

### Releases and the Homebrew tap

The Mac app is signed with Nushi's own certificate and is not notarized. The cask clears the quarantine, so the tap stands in for Gatekeeper.

- **Limits:**
  - The app is signed with Nushi's own certificate. See [The release signing key](#the-release-signing-key).
  - It is not notarized.
- **Not covered:**
  - The cask clears the quarantine, so Gatekeeper does not check the app.
  - Whoever can push to `afrase/homebrew-tap` or publish a release here decides what `brew install` runs.
- **See:** [ADR 0055](../adr/0055-releases-and-the-homebrew-cask.md), `.github/workflows/release.yml`.

### The release workflow

`.github/workflows/release.yml` builds and publishes a release. The tag's own commit decides the jobs, so whoever writes that commit controls the release.

- **Runs:**
  - On a published release, GitHub runs the workflow file of the tag itself.
  - So whoever writes a tag's commit writes the jobs, their steps and their permissions. A beta's branch counts too, see [ADR 0108](../adr/0108-beta-versions.md).
  - A run by hand runs `main`'s file against the tag.
  - `tag` reads the tag's commit and CI's runs.
  - The check and build jobs, `ci`, `app`, `linux` and `relay`, run the tag's code: `make check` and `tools/release.sh`.
  - `draft` reads the latest release and newest beta.
  - `draft` then makes the release a draft while it builds, unless it is public with its files already.
  - `publish` attaches the files.
  - `undraft` publishes the release again once its casks are written.
  - `withdraw` makes sure a release whose run failed stays a draft, unless `draft` left it public.
  - `draft`, `undraft` and `withdraw` run on a published release's run only. `publish` does not have that limit.
- **Limits:**
  - `ci`, `app`, `linux` and `relay` each have a read-only token.
  - `draft`, `publish`, `undraft` and `withdraw` are the only jobs with `contents: write` here.
  - Those four check nothing out. They run only the file's own steps and pinned actions.
  - `undraft` uses the run's own token. That token's events start no workflow.
- **Not covered:** whoever writes a tag's commit writes the jobs, their steps and their permissions.
- **See:** [ADR 0055](../adr/0055-releases-and-the-homebrew-cask.md), [ADR 0108](../adr/0108-beta-versions.md), `.github/workflows/release.yml`.

### Casks and the tap token (`casks`, `tap`)

The `casks` job writes the casks from the tag's code. The `tap` job pushes them to the tap with the only token that can write there.

- **Runs:**
  - `casks` checks out the tag and runs its `tools/cask.sh`, with no token in its environment.
  - The tag's `tools/cask.sh` decides which casks.
  - Their text comes from the tag's `packaging/homebrew/nushi.rb`.
  - `casks` hands the casks on as an artifact.
  - `tap` takes only `nushi` and `nushi@beta`, each a plain file, and pushes them to the tap.
- **Limits:**
  - `casks` has a read-only token, given to its first step alone.
  - That step reads the latest release and newest beta.
  - This release counts as either only if `draft` found it so and nothing newer went public since.
  - `tap` is the only job given `HOMEBREW_TAP_TOKEN`, a fine-grained token for that one repository.
  - `tap` has no repository token, checks nothing out and runs none of the tag's code.
  - Tag code and the tap's token never share a job.
  - Reason: a step's code could outlast it on the runner, which has sudo, and read a later step's environment.
- **Not covered:** the tag still decides the casks' text, as it decides the app.
- **See:** [ADR 0055](../adr/0055-releases-and-the-homebrew-cask.md), `.github/workflows/release.yml`, `tools/cask.sh`, `packaging/homebrew/nushi.rb`.

### The release signing key

The Mac app, its frameworks and the daemon's helper app are signed with one self-signed code-signing certificate. Anyone with the key can sign a program macOS takes for Nushi.

- **Limits:**
  - The certificate is RSA 3072 and lasts ten years.
  - It is made by `tools/make-signing-cert.sh`.
  - The app's and the helper's designated requirement is the same in every release:

    ```
    identifier "com.nushihq.Nushi" and certificate leaf = H"<the certificate's SHA-1>"
    identifier "com.nushihq.Nushi.daemon" and certificate leaf = H"<the certificate's SHA-1>"
    ```

  - macOS's privacy settings hold that requirement: Downloads, Documents, Desktop, App Management.
  - The access lists of the keychain items the daemon makes hold it too.
  - So what the user allowed stays through updates.
  - Whoever made the certificate keeps the `.p12` and its password outside GitHub, in a password manager.
  - The repository has them as the secrets `NUSHI_SIGN_P12` (base64) and `NUSHI_SIGN_P12_PASSWORD`.
- **Not covered:** the key is as sensitive as the "Nushi Jira" and "Nushi GitHub" tokens. See [A lost or leaked signing key](#a-lost-or-leaked-signing-key).
- **See:** [ADR 0055](../adr/0055-releases-and-the-homebrew-cask.md)'s 2026-12-02 amendment, `tools/make-signing-cert.sh`.

### The `sign` job

The signing key is used only in the release's `sign` job. A leak there would let someone sign anything as Nushi.

- **Runs:**
  - The job is in `.github/workflows/sign.yml`, on a fresh macOS runner that builds nothing.
  - The `app` job runs the build: Flutter, the plugins' builds, Go and their dependencies.
  - The `app` job never has the secrets. It hands over only its ad hoc zip as an artifact.
  - The sign job checks out only the signing scripts and `packaging/signing-cert.sha256` at the tag, sparse.
  - It installs nothing.
  - `tools/sign-keychain.sh` puts the key in a keychain file of its own.
  - The `.p12` is opened with the system's `/usr/bin/openssl`, not one from PATH.
  - The next step signs with `tools/sign-release.sh`.
  - The keychain is locked and deleted right after, in an `always()` step.
- **Limits:**
  - The secrets go to the import step's environment alone.
  - The keychain's key is not exportable.
  - The keychain is on the runner's keychain list only from import to delete. Reason: codesign finds an identity only in a listed keychain.
  - The keychain's partition list is `apple-tool:`.
  - Its access list is codesign only.
  - The signing step takes the identity's two hashes from the import step's outputs.
  - Each hash is checked to be 40 or 64 hex digits.
  - The secrets reach no other job.
  - GitHub gives none to a fork's pull request.
  - `ci.yml` names none, and the release's call to it passes none.
  - `release.yml` passes them to `sign.yml`.
  - `release.yml` runs only for a release published in this repository or a run by hand. Both need write access.
- **Not covered:**
  - `security import` takes a `.p12`'s password only as an argument.
  - So openssl opens the `.p12`, reading the password from its environment.
  - It wraps the key again under a password made for the run. That password is the argument the process list shows.
  - The key passes between the two openssl processes through a pipe, never unencrypted on disk.
  - On the runner, a process of the same user could still read that environment or the keychain while the job runs.
  - None but the job's own processes run there.
  - Whoever can push a tag here runs the tag's scripts and workflow file in that job. So they can use the key, as they decide the app anyway.
  - A tampered build can only hand over a tampered zip, which is then signed.
  - There is no protected GitHub Environment with required reviewers. That would make each release wait for an approval.
  - It is a setting to add later: an environment `release-signing` holding the two secrets.
  - Plus `environment: release-signing` on `sign.yml`'s job, with CI's test run kept out of it.
- **See:** [ADR 0055](../adr/0055-releases-and-the-homebrew-cask.md)'s 2026-12-02 amendment, `.github/workflows/sign.yml`, `tools/sign-keychain.sh`, `tools/sign-release.sh`.

### What release signing proves and checks

Signing proves a release came from the holder of the same key. A release fails rather than ship with the wrong signature.

- **Limits:**
  - When the secret is set, a release fails unless every part of the app is signed with that certificate.
  - The same goes for every part of the new zip, unpacked.
  - The check is `tools/check-bundle.sh` with `NUSHI_SIGN_SHA256`.
  - When `packaging/signing-cert.sha256` is there, the release also fails unless the certificate is the one that file names.
  - With that file there and no secret, a release fails rather than ship ad hoc.
  - The `.sha256` the casks take is the signed zip's.
  - Without the secret and the file, as in a fork, the app is signed ad hoc.
  - CI runs the same sign job with a certificate made for the run.
- **Not covered:**
  - Signing proves only that a release was signed by the holder of the same key as the releases before.
  - It does not prove the code is sound.
  - It is not Apple's word. Gatekeeper still doesn't trust it.
  - There is no timestamp. That needs Apple's service.
- **See:** [ADR 0055](../adr/0055-releases-and-the-homebrew-cask.md)'s 2026-12-02 amendment, `tools/check-bundle.sh`, `packaging/signing-cert.sha256`.

### A lost or leaked signing key

A leaked key lets its holder sign a program macOS takes for Nushi. That program would have Nushi's privacy permissions and its "Nushi Jira" and "Nushi GitHub" keychain items.

- **Limits:**
  - A lost or leaked key is replaced with a new certificate and new secrets.
  - Its fingerprint is committed in `packaging/signing-cert.sha256`.
  - So a changed certificate shows as a change to that file in a commit.
  - The next release asks every user once more for each permission and keychain item.
  - After a leak, users drop the old grants: `tccutil reset All com.nushihq.Nushi.daemon`, and the same for `com.nushihq.Nushi`.
  - Users then remove and add their sites again in Settings. That writes the items anew for the new build only.
- **Not covered:**
  - A program signed with a leaked key would have Nushi's privacy permissions.
  - It would read the "Nushi Jira" and "Nushi GitHub" keychain items without a prompt.
  - So the key is as sensitive as those tokens.
- **See:** [ADR 0055](../adr/0055-releases-and-the-homebrew-cask.md)'s 2026-12-02 amendment.

### The relay's self-update (`nushi-relay -update`)

The relay can replace its own binary from a GitHub release. The next `sudo nushi-relay -update` runs that binary as root, so whoever can publish a release can get code run as root on the relay's machine.

- **Runs:**
  - Only when a person runs `nushi-relay -update`.
  - Nothing in the serving relay checks for releases. The docs give no timer for it.
  - It runs as root, since the binary is root's.
  - `-restart-unit` runs `systemctl restart <unit>`, with no shell, only after an install.
  - When that restart fails, it exits 1 with the new binary already installed, and says so.
  - The update never runs what it downloaded.
  - The installed relay runs as its service's limited user.
- **Sends:**
  - A request to `https://api.github.com/repos/afrase/nushi/releases/latest`.
  - Downloads of `nushi-relay-X.Y.Z-linux-<arch>.tar.gz` and its `.sha256`.
  - These come from the `browser_download_url`s GitHub gave for those exact names.
  - Every request carries a `nushi-relay/<version>` User-Agent and uses the environment's proxy.
  - Nothing else is sent: no token, no cookie.
- **Writes:** the new binary, beside the running binary under a fresh name. It is then renamed over the running one.
- **Limits:**
  - It refuses a draft, a pre-release, a tag that isn't `vX.Y.Z` and a version not newer than its own.
  - Every request is https, redirects too.
  - Five redirect hops at most.
  - Five minutes in all.
  - The JSON body: 1 MB at most.
  - The `.sha256`: 512 bytes at most.
  - The tarball: 256 MB at most.
  - The tarball's SHA-256 must match the `.sha256`.
  - The tarball must hold exactly one regular file named `nushi-relay`, 256 MB at most.
  - The new file is given the running binary's mode and, as root, the running binary's owner.
  - Its header is read, never run. It must be a 64-bit ELF executable (`ET_EXEC` or `ET_DYN`) for this machine.
  - Anything else leaves the binary untouched and the new file removed.
  - The unit name: letters, digits and `:_.@-` only, not starting with `-`.
- **Not covered:**
  - It trusts GitHub's answer over TLS.
  - The `.sha256` is from the same release. So it checks the transfer, not the publisher. Releases aren't signed.
  - The installed binary is itself run as root the next time someone runs `sudo nushi-relay -update`.
  - So whoever can publish a release on `afrase/nushi` gets code run as root on that machine.
  - Through the relay, they also reach the phone's app and its key. See [ADR 0054](../adr/0054-the-phone-is-a-web-app-with-web-push.md).
- **See:** [ADR 0149](../adr/0149-the-relay-updates-itself-when-asked.md), [ADR 0054](../adr/0054-the-phone-is-a-web-app-with-web-push.md).

### Update through Homebrew (`InstallUpdate`)

The daemon runs Homebrew to replace the app. What it installs is whatever the tap and the release say.

- **Runs:**
  - Only when the Mac's app calls `InstallUpdate`: the card's Update or Retry.
  - The request is empty.
  - The command is fixed. First `<prefix>/bin/brew update`.
  - Then `<prefix>/bin/brew upgrade --cask nushi@beta` or `nushi`.
  - The cask is whichever has a folder in `/opt/homebrew/Caskroom` or `/usr/local/Caskroom`. The prefix is that one.
  - No shell.
  - brew runs as the daemon's child, in a session of its own.
  - It gets the login shell's environment: your proxy and Homebrew settings.
  - It also gets `NONINTERACTIVE=1` and `HOMEBREW_NO_ASK=1`, and no terminal. So nothing can ask for a password there.
- **Writes:**
  - When brew fails, the end of its output goes to `nushid.log`: 4 KB of the 64 KB kept.
  - One line of it goes to the card.
- **Limits:**
  - `InstallUpdate` is in `macOnly`. It is refused on every server but the local socket's, so a paired device's channel can't call it.
  - It runs only when the daemon's own executable is under `/Applications/Nushi.app` or `~/Applications/Nushi.app`.
  - So a development daemon never upgrades the installed app.
  - Nothing from the network reaches the command line.
  - The version GitHub's answer named has only these three uses.
  - First, it refuses the install when it is a pre-release and the cask is `nushi`. That cask can't bring one.
  - `UpdateCheck.cask` is then empty (ADR 0109's 2026-11-24 amendment).
  - Second, it is used once, afterwards, to look for `Caskroom/<cask>/<version>`.
  - That version may hold letters, digits, `.`, `-` and `+` only, so it can't lead to another folder.
  - Third, it is shown in the card.
  - A brew run: 15 minutes at most.
  - brew runs one at a time.
- **Not covered:**
  - `macOnly` is a guard, as with the other Mac-only calls. A device runs anything through a terminal.
  - What gets installed is what `brew upgrade` would install from a terminal.
  - Whoever can push to `afrase/homebrew-tap` or publish a release decides it. See [Releases and the Homebrew tap](#releases-and-the-homebrew-tap).
  - The button adds no check of its own.
  - macOS may ask whether Nushi Daemon may manage apps (App Management) or control Nushi (Automation).
  - Neither got in the way the one time this was watched.
- **See:** [ADR 0109](../adr/0109-update-runs-homebrew.md).

### The update check

The daemon asks GitHub for the newest release. The link the app opens is built from the release's tag, not taken from GitHub's answer.

- **Sends:**
  - A request to `api.github.com` for the latest release of `afrase/nushi`.
  - It runs every 2 hours, and when the user asks (Check for updates).
  - A check the user asks for goes without the last answer's ETag, and with a query of the time, `_=<ns>`.
  - Reason: so no cache answers from before a release.
  - It goes through the system proxy.
  - GitHub sees the Mac's address, nothing else: no token, no header of the user's.
  - A Nushi that follows beta versions asks for its ten newest releases instead, pre-releases too. The request is otherwise the same.
- **Reads:**
  - Only whether `/opt/homebrew/Caskroom/nushi@beta` or `/usr/local/Caskroom/nushi@beta` exists. Nothing in them is read.
  - Nushi follows beta versions when one exists, or when its own version is a beta.
- **Limits:**
  - The tag must parse as a version.
  - The link the app opens is built from the tag, not taken from the answer.
  - The app opens it only through `webLink` (http/https).
- **See:** [ADR 0061](../adr/0061-the-daemon-checks-for-a-newer-release.md), [ADR 0108](../adr/0108-beta-versions.md).

### The update check's second host (`github.com`)

When the API refuses for its rate, the daemon reads GitHub's public release page or feed instead. A tag from there is checked as the API's is, plus limits of its own.

- **Sends:**
  - Only when `api.github.com` refuses for its rate: a 403 or 429 that says so.
  - Reason: without a token GitHub allows an address 60 requests an hour, and an office or a VPN shares one.
  - The daemon then asks `github.com` for the repository's public page `/afrase/nushi/releases/latest`.
  - A Nushi that follows beta versions asks for `/afrase/nushi/releases.atom` instead.
  - No token, no cookie, no header of the user's.
  - No cookie is sent, and the ones GitHub sets are dropped.
  - It goes through the system proxy.
- **Limits:**
  - No redirect is followed.
  - The latest release's tag is read from the redirect's `Location`.
  - That `Location`, or a feed entry's link, counts only as `https://github.com/afrase/nushi/releases/tag/<tag>`.
  - That means that scheme, host and repository, and no user name.
  - The tag is at most 128 characters, without a slash or control character.
  - The feed is read as XML with no external or declared entities.
  - The feed: 4 MB and ten entries at most.
  - A tag from there is checked as the API's is.
- **Not covered:**
  - The feed also lists a tag whose release isn't published yet.
  - So a Nushi that follows beta versions may say a version is available minutes before Homebrew has it.
- **See:** [ADR 0061](../adr/0061-the-daemon-checks-for-a-newer-release.md), [ADR 0108](../adr/0108-beta-versions.md).

### The Linux tarballs

The Linux tarballs aren't signed. Their install script writes only under the home, as the user.

- **Writes:**
  - The package's `install.sh` writes only under the home, as the user, without root.
  - It writes `~/.local/opt/nushi`.
  - It writes the `.desktop` file and icons under `$XDG_DATA_HOME`.
- **Limits:** their build jobs read only, like the others.
- **Not covered:** the tarballs aren't signed. The `.sha256` beside each comes from the same release, so it checks the download, not who made it.
- **See:** [ADR 0104](../adr/0104-the-app-runs-on-linux.md).

### A daemon whose executable is gone

A daemon stops itself when its executable is gone.

- **Limits:** it stops when its executable is gone at two checks 30 s apart.
- **See:** `cmd/nushid/deleted.go`.

### Known advisory: GO-2026-5932

govulncheck reports GO-2026-5932 with no fix. It is in `golang.org/x/crypto/openpgp`, which is unmaintained.

- **Limits:**
  - The report is module-level only. Nushi never imports `openpgp`.
  - Nushi needs x/crypto for autocert and Noise.
  - `make lint` passes.
- **Not covered:** the report stays until x/crypto drops the package.

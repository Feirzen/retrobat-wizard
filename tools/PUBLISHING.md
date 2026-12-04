# Publishing a new version

Everything under `tools/` is for whoever publishes. Drives never read it.

1. Make and test the change on the drive (the drive is the source of truth).
2. Bump `_ClaudeWorkspace\version.txt` on the drive (for example `2.2.1`).
3. If a file should start or stop shipping, edit `_ClaudeWorkspace\ship-list.txt`.
4. Copy the shipped folders off the drive (a tar of the folders `ship-list.txt` names).
5. `python3 tools/publish.py build <copy of _ClaudeWorkspace> . <version>`
   This rebuilds `drive/` and `manifest.txt`, and refuses anything that looks
   like a GitHub token, a non-ASCII path, or a file too big for git.
6. Commit and push. Note the commit id.
7. `python3 tools/publish.py latest . <version> <commit id> "note | note | note"`
   Commit and push. Drives see the new version from this moment.

**Always bump the version for a fix** (3.4.1, never a second 3.4.0): a drive that went back from a version skips it, and only a strictly newer one is offered again. Keep the manifest format readable by the oldest engine still out there: no new kinds, paths ASCII and 200 characters at most.

Videos (.mp4 .webm .mkv) never go in `package/wizard-package.zip` (they would push it past GitHub's 100 MB limit); the engine fetches them one at a time.

`latest.ini` names a COMMIT, not a branch, so a drive can never download half
of one version and half of another. Tags are not used.

## The dev channel (2026-10-12)

An admin can set a drive to **Dev** on the Admin tab. That drive reads
`latest-dev.ini` (on main) instead of `latest.ini`. To publish a dev build:

1. Build as above, but commit and push on the dev branch (for example `2.4-dev`).
2. `python3 tools/publish.py dev . <version> <commit id> "note | note"` on
   **main**, commit and push. Only Dev drives see it.

A new dev commit is offered to Dev drives even under the same version number.
Switching channel offers the other channel's version, even an older one, and
Go back one update undoes a switch, channel included. `tools/tests/test-channels.ps1`.

`tools/test-update.ps1` is the engine's test suite (PowerShell 7): a fake drive
and a fake GitHub, 105 assertions covering check, download, checksum refusal,
install, rollback, go back, skip, removed files and the profiles to machine rename.

## The website

`index.html` at the repo root, with `site\` for its icons and banner (drawn by
`tools/make_icons.py`). GitHub Pages serves the repo root at
https://feirzen.github.io/retrobat-wizard/. The front password is a polite
door, not a lock: two passwords work (Steven knows them), checked as SHA-256
of "rbw:" + the lower-cased password. To change one, replace its hash in KEYS.

## The installer

`installer/RetroBat-Wizard-Installer.zip` is what the website's button gives
out: `INSTALL THE WIZARD.bat`, `Install-Wizard.ps1`, and `token.txt` (the
social token scrambled as `rb1:` + base64 of it backwards, so GitHub's secret
scanner does not revoke it). Rebuild the zip whenever either script changes.
The installer always installs whatever `latest.ini` points at.

## The game library

`library/library.json` lists free games; the wizard's Games tab and the site
read it. Admins add games themselves from the wizard's **Admin tab > Publish a
game**: it uploads the file as an asset on the Release tagged `library` (up to
2 GB a file) and adds the entry to `library.json`, using a "library key" kept
only on that admin's drive (`_ClaudeWorkspace\social\library-key.txt`, a
fine-grained token with Contents: Read and write on this repo).
`tools/publish_library.py` is the older by-hand route and still works.
Only games that may be shared: homebrew, freeware, fan-made, the admin's own.

## Admins

`admin/admins.txt` in the private social repo lists the player ids that see
the Admin tab; `admin/notify.txt` names the ntfy.sh channel for phone alerts;
`names/<id>.txt` holds an admin's answer to a name request. The Admin tab
writes all three. `tools/tests/test-admin.ps1` runs Publish a game against
`tools/tests/fake_github.py`.

<p align="center">
  <img src="landing/icon.png" width="84" alt="">
</p>
<h1 align="center">Relay</h1>
<p align="center"><strong>A native Mac inbox for AI coding tasks. Just ~2 MB to download.</strong></p>
<p align="center">Relay collects follow-ups and links from Cursor, Codex, Claude Code, and Gemini CLI.</p>
<p align="center">
  <strong><a href="https://github.com/Mayandev/Relay/releases/download/v0.1.2/Relay-0.1.2-arm64.dmg">Download for Apple silicon (2.01 MB)</a></strong>
  &nbsp; · &nbsp;
  <a href="https://github.com/Mayandev/Relay/releases/download/v0.1.2/Relay-0.1.2-x86_64.dmg">Intel (2.06 MB)</a>
</p>
<p align="center"><sub>macOS 14+ &nbsp; · &nbsp; <a href="https://relaytodo.pages.dev/">Website</a> &nbsp; · &nbsp; <a href="https://relaytodo.pages.dev/#install">First launch guide</a> &nbsp; · &nbsp; <a href="https://github.com/Mayandev/Relay/releases/tag/v0.1.2">v0.1.2 release notes</a></sub></p>

<p align="center"><sub>Relay 0.1.2 is locally signed and hasn’t been notarized by Apple. <a href="https://support.apple.com/en-us/102445">If macOS can’t verify Relay</a></sub></p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/inbox-dark.png">
    <img src="docs/inbox-light.png" width="920" alt="Relay inbox with a Vercel preview, a staged rollout, and a pull request ready to merge">
  </picture>
</p>

### “Remind me to test this when the PR merges.”

Relay tracks a pull request once, even when several chats mention it. If CI fails, you can return to the original conversation to investigate. When the PR merges, Relay checks off the merge and moves your testing task from **Waiting** to **Inbox**.

<p align="center">
  <img src="docs/pinned.png" width="500" alt="Relay’s pinned window with three active tasks and one waiting for review">
  <br><sub>Press ⇧⌘P to pin the list. Open a preview or copy a review link right from your desktop.</sub>
</p>

### Build on macOS

Install the Xcode Command Line Tools with the macOS 26 SDK, Python 3.9+ with pip, and npm. Run the build script from the repository root.

```sh
python3 build.py
```

Open the DMG in `landing/` for your Mac (`arm64` or `x86_64`) and drag Relay to Applications. The build script signs the app locally.

For distribution, use `python3 build.py --notarize "Developer ID Application: Name (TEAMID)" "profile"` with your signing identity and a saved `notarytool` Keychain profile. This signs the helper, app, and disk images, submits both images to Apple, and verifies their stapled tickets.

**Status checks** use your signed-in `gh`, `glab`, or `vercel` CLI to read pull request, CI, and deployment status.

**Privacy** · Relay uses local rules by default and keeps your list on your Mac. If you enable a model, Relay sends chat titles, reply excerpts, link labels, and related tasks to the provider you choose.

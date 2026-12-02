<p align="center">
  <img src="assets/icon.png" width="128" height="128" alt="Jotlet icon">
</p>

<h1 align="center">Jotlet</h1>

<p align="center">A tiny, glassy, floating notes window for macOS. Open it, jot it down, get back to work.</p>

<p align="center">
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-yellow.svg"></a>
</p>

---

## Features

**Writing**
- Rich text with headings, bold, italic, underline, strikethrough, inline code, block quotes, links, and three list styles (bullet, numbered, checklist).
- Markdown input shortcuts: type `# `, `- `, `1. `, or `[] ` at the start of a line.
- Click a checklist marker to check or uncheck it.
- Find in the current note (`⌘F`), continuous spell checking, smart punctuation, and autocorrect — all configurable.
- Undo/redo for typing **and formatting**, plus Clear Formatting.
- Text size 12–28 pt, font family (System, Serif, Rounded, Monospaced), accent colors, and adjustable glass opacity.

**Organizing**
- Workspaces keep separate sets of notes; existing notes start in **Personal**.
- Pin notes, duplicate them, move them between workspaces, and cycle with `⌥⌘↑` / `⌥⌘↓`.
- Search the current workspace or every workspace from the notes browser.
- Deleted notes go to a persistent Trash. Restore them, delete permanently, or empty the trash.
- Notes sort pinned-first, then by most recently edited.

**macOS integration**
- Floating window with an optional always-on-top toggle.
- Global `⌃⌥B` shortcut to show/hide Jotlet from anywhere.
- Menu bar extra for Show Jotlet, New Note, Settings, and Quit.
- Launch at login.
- Window position and size persist across launches.

**Your data**
- Notes autosave to a single local JSON file.
- Daily backups (14 days) before overwriting.
- Corrupt files are moved aside, never overwritten; storage errors are visible in the app.
- Export a note or all notes as Markdown, RTF, or HTML; import Markdown, text, RTF, and HTML.
- Copy Note preserves rich formatting; Copy as Markdown (⇧⌘M) produces GitHub-flavored Markdown.
- No accounts, no telemetry, no network calls.

## Install

### Download

1. Download `Jotlet.zip` from the [latest release](https://github.com/HectorTorrez/jotlet/releases/latest).
2. Unzip it and drag **Jotlet.app** into your **Applications** folder.
3. If macOS blocks an unnotarized build, either:
   - Right-click **Jotlet.app** → **Open** → **Open**, or
   - Run `xattr -dr com.apple.quarantine /Applications/Jotlet.app` in Terminal.

Maintainers can produce a signed, notarized, and stapled build with
[`RELEASING.md`](RELEASING.md).

### Build from source

Requires Xcode 26 or later.

```bash
git clone https://github.com/HectorTorrez/jotlet.git
cd jotlet
./apps/macos/scripts/install.sh
```

The script builds a Release version and copies it to `/Applications/Jotlet.app`.
Set `INSTALL_DIR` to install somewhere else, for example
`INSTALL_DIR=~/Applications ./apps/macos/scripts/install.sh`.

## Where your notes live

Jotlet stores every workspace, note, and trash entry in:

```
~/Library/Application Support/Jotlet/notes.json
```

Daily backups are written to:

```
~/Library/Application Support/Jotlet/Backups/notes-YYYY-MM-DD.json
```

If the main file cannot be read, Jotlet moves it aside as
`notes.corrupt-<timestamp>.json` and tells you where it went. If it cannot even
move the file, saving is blocked so nothing is overwritten.

**Upgrading from Blink:** Jotlet was previously called Blink. On first launch it
quits any running Blink, moves `~/Library/Application Support/Blink/` (notes and
backups) to the Jotlet folder, and copies your settings over. The install script
also removes the old `Blink.app`.

## Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| Actions panel | `⌘K` |
| New note | `⌘N` |
| Browse notes | `⌘P` |
| Duplicate note | `⇧⌘D` |
| Copy note (rich + plain) | `⇧⌘C` |
| Copy as Markdown | `⇧⌘M` |
| Delete note → Trash | `⇧⌘⌫` |
| Trash panel | `⌥⌘T` |
| Pin/unpin note | `⌥⌘P` |
| Next/previous note | `⌥⌘↓` / `⌥⌘↑` |
| Workspaces | `⇧⌘O` |
| Show/hide Jotlet globally | `⌃⌥B` |
| Bold / italic / underline | `⌘B` / `⌘I` / `⌘U` |
| Strikethrough | `⇧⌘S` |
| Heading 1/2/3 | `⌥⌘1` / `⌥⌘2` / `⌥⌘3` |
| Bullet / numbered / task list | `⇧⌘8` / `⇧⌘7` / `⇧⌘9` |
| Toggle checklist | `⌃⌘K` |
| Clear formatting | `⌥⌘C` |
| Increase/decrease indent | `⌘]` / `⌘[` |
| Find / find next / find previous | `⌘F` / `⌘G` / `⇧⌘G` |
| Increase/decrease/actual text size | `⌘=` / `⌘-` / `⌘0` |

## Development

Open `apps/macos/Jotlet.xcodeproj` in Xcode and press **Run**.

Run the unit tests locally before merging (there is no hosted CI gate):

```bash
./apps/macos/scripts/test.sh
```

The suite covers storage/backups, trash, editor formatting and undo,
Markdown import/export, paste sanitization, and note/workspace state.

To regenerate the app icon after editing the drawing code:

```bash
swift apps/macos/scripts/generate-icon.swift
```

To package a local release zip:

```bash
./apps/macos/scripts/install.sh --zip   # writes apps/macos/dist/Jotlet.zip
```

For a signed, notarized, stapled release, see [`RELEASING.md`](RELEASING.md).

## Project structure

```
.
├── apps/
│   ├── macos/          # Jotlet macOS app (SwiftUI + AppKit editor)
│   │   ├── Jotlet/      # App sources, settings, editor, and assets
│   │   ├── JotletTests/ # Swift Testing coverage
│   │   ├── Jotlet.xcodeproj
│   │   └── scripts/    # install, test, release, icon generation
│   └── landing/        # Static landing page
├── assets/             # Shared brand assets
├── RELEASING.md
└── LICENSE
```

## License

[MIT](LICENSE).

<p align="center"><img src="docs/cover.jpg" alt="Clipshelf, a free clipboard manager for Mac, Windows and Linux: everything you copy, one click away"></p>

<h1 align="center">Clipshelf: free clipboard manager for Mac, Windows and Linux</h1>

<p align="center">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/AdamAlMajd/clipshelf?color=2f7cf6&label=release" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/platform-macOS%20%7C%20Windows%20%7C%20Linux-2f7cf6" alt="macOS, Windows, Linux">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2f7cf6" alt="MIT license"></a>
</p>

<p align="center">
  <a href="https://adamalmajd.github.io/clipshelf/"><b>Website</b></a> ·
  <a href="../../releases/latest"><b>Download</b></a> ·
  <a href="#faq"><b>FAQ</b></a> ·
  <a href="../../issues/new/choose"><b>Report a bug</b></a>
</p>

**Clipshelf is a free, open-source clipboard manager.** It keeps a searchable history of what you copy, so you can get any of it back in seconds. It runs on macOS, Windows and Linux, works in every language including Arabic, and keeps your history on your own computer.

Made with ❤️ by **[Adam AlMajd](https://www.linkedin.com/in/adamsliprofile/)** · Part of [Lil Insaan Initiative](https://adamalmajd.github.io/)

## Download

| System | Download | Status |
| --- | --- | --- |
| macOS 14+ (Apple silicon and Intel) | [Clipshelf-1.0.0.zip](https://github.com/AdamAlMajd/clipshelf/releases/latest/download/Clipshelf-1.0.0.zip) | Stable |
| Windows 10+ (64-bit) | [Clipshelf-Setup-1.0.0.exe](https://github.com/AdamAlMajd/clipshelf/releases/latest/download/Clipshelf-Setup-1.0.0.exe) | Beta: not yet tested on a real PC |
| Linux (64-bit) | [AppImage](https://github.com/AdamAlMajd/clipshelf/releases/latest/download/Clipshelf-1.0.0-linux-x86_64.AppImage) or [tar.gz](https://github.com/AdamAlMajd/clipshelf/releases/latest/download/Clipshelf-1.0.0-linux-x64.tar.gz) | Beta: tested only in a container |

The apps are not signed with a paid certificate, so your system warns the first time. See the install steps below.

## Screenshots

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/search-dark.png"><img src="docs/search.png" width="440" alt="Search window with clipboard history in several languages"></picture>
  <img src="docs/preferences.png" width="380" alt="Clipshelf preferences">
</p>

## Features

![Features: clipboard history, instant search, every language, plain-text paste, menu bar, open source](docs/features.jpg)

- Menu bar list of your clippings, with ⌘1 to ⌘0 for the first ten
- Search window from anywhere with ⇧⌘V (you can change the shortcut)
- Text, rich text, images and files, kept in their original format
- Every language, including right to left (Arabic, Hebrew) and emoji
- Paste as plain text with ⌥
- Remembers up to 9,999 clippings
- 🔒 **Password protection:** copies that a password manager marks as private are never saved (tested on Mac and Linux, not yet on Windows)
- Ignore chosen apps (Mac)
- Optional: paste straight into the app you are using
- Lives in the menu bar only, never in the Dock (Mac)
- Preferences from the menu or the gear in the search window
- Start at system startup

## Install on Mac

Needs macOS 14 or newer (Apple silicon or Intel).

1. Download `Clipshelf-1.0.0.zip` from the Releases page and unzip it.
2. Drag **Clipshelf** to your Applications folder.
3. Clipshelf is not signed with a paid Apple developer certificate, so macOS warns the first time. Run this once in Terminal:

```bash
xattr -cr /Applications/Clipshelf.app
```

4. Open Clipshelf. Its icon appears in the menu bar. Turn on **Start Clipshelf at system startup** in Preferences.

If macOS asks whether Clipshelf may read the clipboard, choose Allow.

**No icon in the menu bar?** Click the « arrow in the menu bar: a crowded bar hides icons there. Hold ⌘ and drag Clipshelf to the right to keep it visible. Also check System Settings → Menu Bar. ⇧⌘V always works, and so does opening Clipshelf again.

## Install on Windows

Needs 64-bit Windows 10 or newer. Download `Clipshelf-Setup-1.0.0.exe` from the Releases page and run it. The installer is not signed with a paid certificate, so SmartScreen warns: choose **More info**, then **Run anyway**. The icon appears in the system tray; it may be behind the small arrow.

## Install on Linux

64-bit. Download `Clipshelf-1.0.0-linux-x86_64.AppImage`, run `chmod +x` on it and open it (some systems need the `libfuse2` package), or unpack the `.tar.gz` and run `clipshelf`. GNOME needs the AppIndicator extension to show tray icons. On Wayland, recording and the global shortcut can be limited by the desktop.

### Windows and Linux differences

The shortcut is Ctrl+Shift+V, and Ctrl replaces ⌘ and Alt replaces ⌥ below. Not there yet: ignoring chosen apps, pasting straight into the active app, and copied files. The tray menu lists up to 230 clippings; search covers all of them.

## Shortcuts

| Keys | Action |
| --- | --- |
| ⇧⌘V | Open or close the search window |
| ↩ | Copy the selected clipping |
| ⌥↩ | Copy it as plain text |
| ⌘1 to ⌘0 | Copy one of the first ten |
| ⌘⌫ | Delete the selected clipping |
| ⌘, | Preferences |
| esc | Close |

## FAQ

### What is Clipshelf?
A free, open-source clipboard manager for macOS, Windows and Linux. It keeps a searchable history of what you copy so you can paste any earlier item again.

### How do I see my clipboard history on a Mac?
Install Clipshelf, then click its menu bar icon or press ⇧⌘V. Items copied while Clipshelf is running are listed, newest first.

### Is Clipshelf free?
Yes. It is MIT licensed, with no paid version and no ads.

### Does it save my passwords?
It skips copies that a password manager marks as private (tested on Mac and Linux, not yet on Windows). A password you highlight and copy from a note or web page is saved like any other text, so pause recording first.

### Is my clipboard history sent anywhere?
No. It stays on your computer.

### Does it work with Arabic and other right-to-left languages?
Yes. Arabic and Hebrew display right to left, and search works in any language.

## Privacy

![Private by design: password protection, stays on your computer, no account](docs/privacy.jpg)

Your history is stored only on your computer (`~/Library/Application Support/Clipshelf` on Mac, `%APPDATA%\Clipshelf` on Windows, `~/.config/Clipshelf` on Linux), readable by your user account. It is not encrypted. Password protection relies on the app marking the copy as private. Anything not marked is recorded, including a password you highlight and copy from a note or web page, so pause recording first (or ignore the app on Mac).

## Build from source

Needs Xcode or the Command Line Tools.

```bash
./build.sh
```

This runs the core tests and creates `build/Clipshelf.app`. `./uitest.sh` drives the real menu, search window and Preferences; leave the Mac alone while it runs. `Clipshelf --start-at-login` (the program inside the app) turns on the login item from Terminal.

Windows and Linux, in `desktop/` (needs Node.js):

```bash
npm ci
npm test
npm run dist
```

`test/linux.sh` drives the whole app in Docker.

## Contributing

Bug reports and pull requests are welcome, especially from Windows and Linux testers. See [CONTRIBUTING.md](CONTRIBUTING.md) and the [changelog](CHANGELOG.md).

## Also by me

[Prodi](https://github.com/AdamAlMajd/prodi): a free, open-source task workspace with tasks, notes, a focus timer and a light CRM.

## License

[MIT](LICENSE) © 2026 [Adam AlMajd](https://www.linkedin.com/in/adamsliprofile/)

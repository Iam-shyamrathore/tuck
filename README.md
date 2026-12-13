

https://github.com/user-attachments/assets/e3920879-2bc8-45e2-a9e3-fb267f4bb02c

# Tuck

A tiny, open-source shelf that lives in your MacBook's notch.

**Website & DMG Download:** [tuck.shyam.codes](https://tuck.shyam.codes)

## Features

- **Notch hover & global shortcut:** Hover the notch (or press `⌃⌥T`) to open Tuck. Press `Esc` or move away to tuck it back. Click the pin icon to keep it open. Works on notched MacBooks and non-notched Macs / external displays.
- **Shelf:** Drop files, images, videos, or text onto the notch, or press `⌘V` with it open. Click a tile to copy, double-click to open, drag it out to any app or Finder, or right-click → Show in Finder. Files live in `~/Library/Application Support/Tuck/Shelf`. Removing a tile moves its file to the Trash.
- **Clipboard history:** Keeps your last 40 copies (text and images). Automatically ignores concealed/transient entries from password managers (1Password, Bitwarden, macOS Passwords, etc.). Pause or clear anytime.
- **Notes:** One scratchpad, auto-saved to `~/Library/Application Support/Tuck/Notes.md`. Pin a thought to turn it into a sticky note on the shelf.
- **Focus timer:** 15 / 25 / 50-minute sessions. While running, the countdown stays beside the notch, chimes when finished, and tracks today's completed sessions.
- **100% local & private:** Zero accounts, zero cloud sync, zero analytics, zero network calls, and no Accessibility or Screen Recording permissions required.

## Install

### One-line Terminal install (recommended — no Gatekeeper prompt)

```bash
curl -fsSL https://tuck.shyam.codes/install.sh | sh
```

### Homebrew

```bash
brew tap iam-shyamrathore/tap && brew install --cask tuck
xattr -dr com.apple.quarantine /Applications/Tuck.app
```

*(On Homebrew 7+, run `brew trust iam-shyamrathore/tap` once if prompted.)*

### Direct DMG download

Download the Universal macOS 14+ installer (`Tuck.dmg`, Apple silicon & Intel) from [tuck.shyam.codes](https://tuck.shyam.codes) or [GitHub Releases](https://github.com/Iam-shyamrathore/tuck/releases), drag `Tuck.app` into `/Applications`, and see the [First-Launch Guide](https://tuck.shyam.codes/support#gatekeeper) if macOS prompts on first launch.

## Build from source

Pure SwiftUI — macOS 14+ and Swift Command Line Tools are enough (no Xcode project required):

```bash
git clone https://github.com/Iam-shyamrathore/tuck.git
cd tuck

./build.sh             # builds Universal (arm64 + x86_64) Tuck.app
./build.sh --arm64     # fast Apple silicon-only local build
./build.sh --install   # builds, copies to /Applications, and opens Tuck
./build.sh --dmg       # builds Tuck.app and packages Tuck.dmg + Tuck.zip + SHA256SUMS.txt
```

Optional Developer ID signing & Apple notarization:

```bash
TUCK_SIGN_IDENTITY="Developer ID Application: ..." \
TUCK_NOTARY_PROFILE="tuck-notary" \
./build.sh --dmg
```

## Privacy & Local Storage

All data stays strictly on your Mac:
- Shelf files: `~/Library/Application Support/Tuck/Shelf`
- Clipboard history: `~/Library/Application Support/Tuck/Clipboard`
- Scratchpad notes: `~/Library/Application Support/Tuck/Notes.md`
- Preferences & daily focus count: `UserDefaults` (`app.tuck.notch`)

## License

Tuck is open-source software licensed under the [MIT License](LICENSE).

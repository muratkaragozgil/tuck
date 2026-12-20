<div align="center">

<img src="docs/icon.png" width="128" height="128" alt="Tuck's icon: a teal stitched pocket with a note, a page of text and a picture tucked into it">

# Tuck

**A private clipboard history for the Mac.**

Everything you copy, one shortcut away: text, links, code, pictures and files. Search it, pin what
you reuse, and paste it into any app. None of it ever leaves your Mac.

[![Download](https://img.shields.io/github/v/release/muratkaragozgil/tuck?label=download&color=0D9488)](https://github.com/muratkaragozgil/tuck/releases/latest)
[![macOS](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](#install)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](#build-from-source)
[![Dependencies](https://img.shields.io/badge/dependencies-none-2EA44F)](#how-it-is-put-together)
[![Network](https://img.shields.io/badge/network-none-2EA44F)](#privacy)
[![License](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<img src="docs/screenshots/panel.png" width="100%" alt="The Tuck panel on a teal gradient: a search field, a list of copied items with app icons (an address and an email pinned at the top, then a message, a Terminal command, Swift code, a link, notes, a PDF and a picture), and the selected Swift function shown in full on the right">

</div>

Tuck is a native Mac app written from scratch with Apple's frameworks only (AppKit, SwiftUI,
CryptoKit, Security and ImageIO). No third-party code, no network access, no account. It runs in the
App Sandbox with no network entitlement, so macOS itself would refuse any connection it tried to
open.

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/pictures.png" alt="The panel in light mode with a copied landscape picture selected and previewed on the right, with its size, the app it came from and when"></td>
    <td width="50%"><img src="docs/screenshots/search.png" alt="The panel in dark mode, searching for 'main push' and finding 'git push origin main'"></td>
  </tr>
  <tr>
    <td><b>Pictures.</b> Screenshots and copied images, previewed in full and pasted back pixel for pixel.</td>
    <td><b>Search.</b> Type a few words in any order; case and accents don't matter.</td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/settings-history.png" alt="Settings, History pane: how many entries to keep and for how long, the largest entry, saving the history to disk encrypted, clearing it on quit"></td>
    <td><img src="docs/screenshots/settings-about.png" alt="Settings, About pane: Tuck's icon and version, and its promises: no network access, no third-party code, an encrypted history, password manager copies never read, no updater or analytics"></td>
  </tr>
  <tr>
    <td><b>History.</b> Keep 50 to 1,000 entries, for a day or for good, encrypted on disk or in memory only.</td>
    <td><b>Privacy.</b> What Tuck promises, and <a href="#privacy">how each promise is checked</a>.</td>
  </tr>
</table>

## Features

| Feature | What it does |
|---|---|
| **History** | Text, rich text, links, code, pictures and files, newest first, each with the icon of the app it came from. Copying the same thing again moves it to the top instead of adding it twice |
| **Search** | Type to filter: every word must match, in any order, ignoring case and accents (Turkish letters too: "isik" finds "Işık"). Letters typed in order also find a title |
| **Preview** | The selected entry in full beside the list: the whole text, the picture, the files, the app it came from and when |
| **Paste** | ↩ pastes into the app you were working in, ⌥↩ only copies, ⇧↩ pastes as plain text, ⌘1 to ⌘9 paste the first nine entries. The panel never takes the focus from that app |
| **Pin** | ⌥P keeps an entry at the top; pinned entries are never removed by the history limits |
| **Pictures** | The uncompressed TIFFs Preview, Safari and Photos put on the clipboard (20 MB and more for a Retina screenshot) are stored as lossless PNG, usually a small fraction of the size |
| **Privacy** | Copies that password managers mark as concealed or transient are never read. Ignore whole apps (1Password, Bitwarden, KeePassXC, Keychain Access and Passwords are ignored from the start). Pause, or skip just the next copy. The panel stays out of screenshots, recordings and screen sharing |
| **Storage** | The history is encrypted with AES-256-GCM, with the key in your keychain, or kept in memory only. Clear it on quit, clear it from the menu, or erase everything and replace the key |
| **Menu bar** | Click the icon for the history, right-click for the menu, ⌥-click to pause. Hide the icon in Settings (or ⌘-drag it away) and ⇧⌘C keeps working |

### Shortcuts

| Shortcut | Action |
|---|---|
| ⇧⌘C | Open the history (change it in Settings → General) |
| ↩ | Paste into the app in front (or only copy, if pasting is turned off) |
| ⌥↩ | The other one: copy instead of paste |
| ⇧↩ | Paste as plain text |
| ⌘1 … ⌘9 | Paste one of the first nine entries |
| ↑ ↓ · ⌘↑ ⌘↓ | Move through the list |
| ⌥P | Pin or unpin |
| ⌥⌫ | Delete the entry |
| ⎋ | Clear the search, then close the panel |
| ⌘, | Settings |

## Install

1. Download the `.dmg` from the [latest release](https://github.com/muratkaragozgil/tuck/releases/latest),
   open it and drag Tuck to Applications.
2. Open Tuck. It is signed but not notarized, so the first time macOS says it can't verify the
   app: click **Done**, then go to System Settings → Privacy & Security and click **Open Anyway**
   next to Tuck. (Or build it yourself, below.)
3. Tuck lives in the menu bar; press ⇧⌘C. To paste straight into the app you are in, Tuck needs
   **Accessibility** (System Settings → Privacy & Security → Accessibility), which it uses for one
   thing only: sending ⌘V. Without it, Tuck copies the entry and you press ⌘V yourself.

The app is universal (Apple silicon and Intel) and needs macOS 14 or later.

## Privacy

Tuck has no network code at all: no cloud sync, no updater, no analytics, no crash reports. Each
promise is enforced by macOS or checked by the build, not just stated:

| Promise | How it holds | How it is checked |
|---|---|---|
| No network | The App Sandbox is the app's only entitlement; without `network.client` and `network.server` the kernel refuses every connection | `scripts/audit.sh` compares the signed entitlements with `Resources/Tuck.entitlements` and looks for networking APIs in the source and the binary; `Tuck --self-test` asks the running app for its entitlements |
| No third-party code | `Package.swift` has no dependencies | `audit.sh` fails on a dependency, a `Package.resolved`, a library outside `/System` and `/usr/lib`, or any unexpected file in the bundle |
| Nothing readable on disk | Every file is sealed with AES-256-GCM, its name bound in as authenticated data so files can't be swapped. The key is a 256-bit keychain item that does not sync. Files are 0600, the folder 0700 and out of Time Machine | `swift test` (no plain text on disk, permissions, tampering and swapped files detected) |
| Passwords stay out | Copies marked `org.nspasteboard.ConcealedType`, `TransientType` or `AutoGeneratedType` are skipped before a byte is read; this can't be turned off. Only known types are ever read (text, RTF, HTML, PNG, TIFF, JPEG, HEIC, files, links), never an app's private formats. HTML is reduced to text by hand, never handed to WebKit | `swift test`, `--self-test` |
| Erased means erased | Erase Everything deletes the files and replaces the key; turning off saving deletes the saved history and its key | |

The history lives in `~/Library/Containers/io.target1m.tuck/Data/Library/Application Support/Tuck`,
encrypted; the key is the `io.target1m.tuck` item in your login keychain.

## Build from source

Requirements: Xcode 27 or later.

```sh
git clone https://github.com/muratkaragozgil/tuck.git
cd tuck
swift test
```

**With your own certificate** (recommended: macOS keeps the Accessibility permission and keychain
access across rebuilds), copy `Config/Signing.local.example` to `Config/Signing.local`, name your
Apple Development certificate in it, then:

```sh
scripts/install.sh
```

That builds a universal release, signs it with the sandbox and the hardened runtime, runs the audit,
replaces `/Applications/Tuck.app` and opens it.

**Without a certificate**, the same scripts sign ad hoc (macOS asks for Accessibility again after
each rebuild). `scripts/build.sh` only builds into `build/`.

`scripts/make-dmg.sh` (add `--adhoc` without a certificate) builds the disk image in `dist/`.
`swift scripts/make-icon.swift Resources/AppIcon.icns docs/icon.png` redraws the icon, which is made
in code, and `scripts/snapshot.sh` redraws these screenshots from sample data.
`build/Tuck.app/Contents/MacOS/Tuck --self-test` checks a signed build from inside its sandbox (on
private pasteboards: your clipboard is never touched).

## How it is put together

A Swift package with no dependencies: a library that holds everything testable, and the app.

| Folder | What lives there |
|---|---|
| `Sources/TuckCore` | Entries and the history, capture rules, picture compaction, search, encryption and the encrypted store. No UI; what `swift test` covers |
| `Sources/Tuck` | The app: watching the clipboard, the global shortcut (Carbon), pasting, the panel, the menu bar item, Settings, the self-test and the screenshot renderer |
| `Resources` | `Info.plist`, the entitlements (the sandbox, nothing else) and the icon |
| `scripts` | Build, audit, install, disk image, icon, screenshots |

## License

[MIT](LICENSE) © 2026 Murat Karagozgil

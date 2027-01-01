<img src="Support/AppIcon.png" width="128" alt="MarkLeaf icon">

# MarkLeaf

A native macOS reader and editor for Markdown, built for long documents. It shows the document as it will read, and the Markdown only where you are editing.

- **Reading:** tables, task lists, pictures, video, YouTube videos and Mermaid diagrams are shown in place. Code is coloured for 14 languages.
- **Editing:** press Edit and type in the same view. Markdown marks show only in the block the caret is in.
- **Folders:** open a folder to browse its files and subfolders beside the document. A click previews a file, and a double click keeps it open in a tab.
- **Other text files:** any text file that is not Markdown (`.txt`, code, JSON and so on) is shown and edited as plain text, in a font and size of its own.
- **Outline:** the document's headings, in a sidebar or the page margin.
- **Themes:** Native and Editorial, each in light and dark, with your own fonts, text size, line spacing and line width.
- **Long documents:** a 50,000-line file stays quick to open and scroll. Over 75,000 lines, editing is plain source beside a preview.

## Install

Needs macOS 26 on Apple silicon.

```sh
brew install --cask abhishekthakur7/tap/markleaf
```

The app is not notarised yet, so macOS blocks it on first launch and after each update. Allow it in **System Settings › Privacy & Security › Open Anyway**.

To build and install from source instead, with Xcode 26 or its Command Line Tools:

```sh
Scripts/install.sh
```

## Build

```sh
swift build
swift test
Scripts/check.sh             # build and test, failing on any warning
open "$(Scripts/build.sh)"   # build the app and open it
```

The scripts need only the Command Line Tools. Plain `swift build` without Xcode needs the macOS 26 SDK on tools newer than 26:

```sh
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
```

Other scripts:

| Script | What it does |
|---|---|
| `Scripts/release.sh 0.2.0` | Sets the version, tags it and publishes the release |
| `Scripts/disk-image.sh <app> <dmg>` | Makes the disk image people download |
| `Scripts/artwork.sh` | Makes the icon and the disk image's picture again (needs Xcode) |
| `python3 Scripts/make_fixtures.py Fixtures` | Writes long sample documents to try the app on |

Launch options open a file or a folder and set the look without changing saved settings:

```sh
open "$(Scripts/build.sh)" --args --file "$PWD/README.md" --design=editorial --appearance=dark
```

## Privacy

No account, no analytics, no update check. Settings stay in the app's preferences on this Mac. The app uses the network only for video a document links to:

- **Video by web address:** fetched from that address for its poster frame and when played.
- **YouTube:** the preview picture is fetched from YouTube when the link comes into view. Pressing play loads YouTube's player inside the app, which keeps no cookies or storage afterwards.

Pictures are shown only from files on this Mac, and diagrams are drawn by a copy of Mermaid inside the app.

## Architecture

One Swift package with three modules, each a folder in `Sources/`. An arrow is an import.

```mermaid
flowchart TD
    Reader["<b>MarkLeaf</b><br/>the app: window, folder and tabs, themes, outline lists, settings"]
    Editor["<b>MarkdownEditor</b><br/>the document view: rendering, embeds, editing, scrolling"]
    Core["<b>MarkdownCore</b><br/>parsing and incremental reparsing"]
    Cmark["<b>cmark-gfm</b><br/>GitHub's Markdown parser"]

    Reader --> Editor
    Editor --> Core
    Core --> Cmark
```

`Support/` holds the app's `Info.plist`, its icon and the third-party notices.

## License

[MIT](LICENSE)

<p align="center">
  <img src="docs/images/app-icon.png" width="128" alt="Tsubomi app icon">
</p>

<h1 align="center">Tsubomi</h1>

A small photo editor for the Mac, with RAW support: Adjust, Details, Color, Film, Vignette, Crop and Frame, in layers that stay editable, and nothing else. *Tsubomi* (蕾) is Japanese for bud.

<p align="center">
  <img width="800" alt="A photo in Tsubomi, with its layers on the left, the Adjust settings on the right and the tools along the bottom" src="docs/images/main-window.png" />
</p>

## Principles

- **Essential.** A few tools, each with only the settings it needs. No library, no accounts, no dependencies besides Apple's frameworks.
- **Your photos stay as they are.** The photo's own file is never written to. `⌘E` exports a new JPEG or PNG; `⌘S` saves a project, `IMG_1234.tsubomi`, with the photo and its layers in it, to go on with another day.
- **Nothing waits.** Every change shows at once, whatever the photo's size.
- **Everything has a key.** `⌘1` to `⌘8` are the tools in the order you arrange them, arrows move the settings, Space shows the photo without its edits. The menus show the rest.

What it is and isn't, in detail, is in [docs/plan.md](docs/plan.md).

## Install

Tsubomi needs a Mac with Apple silicon and macOS 26. Install it with [Homebrew](https://brew.sh):

```bash
brew install --cask haruno19/tap/tsubomi
```

Or download the `.dmg` from [Releases](https://github.com/Haruno19/tsubomi/releases), open it and drag Tsubomi to Applications.

Releases aren't notarized by Apple, so the first time you open Tsubomi macOS says it can't verify it. Open **System Settings › Privacy & Security**, scroll down to the message about Tsubomi and click **Open Anyway**. Or, in Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/Tsubomi.app
```

## Building

Open `Tsubomi.xcodeproj` in Xcode and run, or:

```bash
xcodebuild -project Tsubomi.xcodeproj -scheme Tsubomi -configuration Release -derivedDataPath build build
```

The app is then `build/Build/Products/Release/Tsubomi.app`. The tests don't need it:

```bash
swift test --package-path Packages/TsubomiKit
```

## Configuration

`~/.config/tsubomi/config.json`, written the first time with every setting explained in it. What you choose from the View menu goes there, and it's read again when you save it.

## Layout

| | |
|---|---|
| `App/` | The window |
| `Packages/TsubomiKit/Sources/TsubomiCore` | Tools, layers, crops, undo, and the files Tsubomi writes. No drawing |
| `Packages/TsubomiKit/Sources/TsubomiImaging` | Reading, developing, drawing and exporting photos |
| `Films/` | How the films were matched, and the chart to match them with |
| `Release/` | What makes the `.dmg` |
| `Sketches/` | The window's sketch, which the app was made from |

## License

Tsubomi is licensed under the [Apache License 2.0](LICENSE).

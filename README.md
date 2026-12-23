# Tsubomi

蕾, *a bud*. A small, native photo editor for macOS, with RAW support: Adjust, Details, Color, Film, Vignette, Crop and Frame, in layers that stay editable, and nothing else.

- **Your photos stay as they are.** The photo's own file is never written to. ⌘E exports a new JPEG or PNG; ⌘S saves a project, `IMG_1234.tsubomi`, with the photo and its layers in it, to go on with another day.
- **Nothing waits.** Every change shows at once, whatever the photo's size.
- **Everything has a key.** ⌘1 to ⌘8 are the tools in the order you arrange them, arrows move the settings, Space shows the photo without its edits. The menus show the rest.
- **No dependencies** besides Apple's frameworks.

It needs macOS 26. What it is and isn't is in [docs/plan.md](docs/plan.md).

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
| `Sketches/` | The window's sketch, which the app was made from |

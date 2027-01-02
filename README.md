<p align="center">
  <img src="docs/images/app-icon.png" width="128" alt="Tsubomi app icon">
</p>

<h1 align="center">Tsubomi</h1>

A small photo editor for the Mac, with RAW support. Adjust, Details, Color, Curves, Film, Vignette, Crop and Frame, in layers that stay editable.  
Inspired by Google Snapseed.  

<p align="center">
  <img width="800" alt="A photo in Tsubomi, with its layers on the left, the Adjust settings on the right and the tools along the bottom" src="docs/images/main-window.png" />
</p>

## Principles

- **Essential.** A few tools, each with only the settings it needs. No library, no accounts, no dependencies besides Apple's frameworks.
- **Dedicated project files.** Tsubomi projects save the editing layers indipendently, so you can come back to your project and have full control over it—[How it works](#project-file).
- **Hackable.** One JSON5 config file, with hot-reload as soon as you save it.
- **Ease of use.** Tsubomi is meant to be quick and intuitive. It features many keyboard shortcuts, as well as touchpad gestures like two-fingers swipes to regulare the sliders more naturally. 

What it is and isn't, in detail, is in [docs/plan.md](docs/plan.md).

## Install

Tsubomi needs a Mac with Apple silicon and macOS 26. Install it with [Homebrew](https://brew.sh):

```bash
brew tap haruno19/tap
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

## Project file

A `.tsubomi` project, is a folder that the Finder shows as one file (a *package*, like many Mac documents). Right-click one and choose **Show Package Contents** to look inside:

```
IMG_1234.tsubomi/
├── IMG_1234.RW2            the photo, byte for byte as it was, under its own name
├── edits.json              everything done to it
├── QuickLook/
│   └── Preview.jpg         the edited photo, at most 2048 pixels wide or high
└── Icon                    its icon in the Finder, in a hidden file macOS makes
```

Only the photo and `edits.json` contain the _actual information_. The other two are for the Finder: macOS shows `QuickLook/Preview.jpg` when you press Space, with no extension needed.

### edits.json

Contains the photo's editing layers, in the order they're drawn, and only the settings that were changed. Nothing in it is a picture: just information, and opening a project draws the photo again dynamically from the original.

An example with nearly every tool:
```json
{
  "version": 4,
  "photo": "IMG_1234.RW2",
  "decoder": "LX5",
  "layers": [
    { "tool": "raw", "values": { "exposure": 0.35, "recovery": 40 } },
    {
      "tool": "adjust",
      "values": { "shadows": 25, "temperature": -8 },
      "shapes": [{ "from": [0.5, 0], "to": [0.5, 0.4] }, { "from": [0.5, 1], "to": [0.5, 0.7] }],
      "mask": [
        {
          "points": "0.25,0.5 0.26,0.48 0.3333,0.41",
          "radius": 0.05, "softness": 0.5, "strength": 1, "isErasing": false
        }
      ]
    },
    { "tool": "curves", "curve": "0.0,0.05 0.5,0.56 1.0,0.97", "channels": { "red": "0.0,0.0 0.3,0.36 1.0,1.0" } },
    { "tool": "color", "tints": { "shadows": [-0.25, -0.1] }, "values": { "balance": 10 },
      "shapes": [{ "center": [0.4, 0.5], "radius": 0.2, "softness": 0.5, "isOutside": false }] },
    { "tool": "film", "choice": "KP1", "values": { "strength": 80, "grainOpacity": 25 } },
    { "tool": "vignette", "values": { "vignette": -28 }, "center": [0.42, 0.55] },
    {
      "tool": "crop",
      "choice": "4:5",
      "values": { "straighten": -1.2 },
      "crop": { "turns": 0, "isSideways": false, "rect": [0.2, 0, 0.6, 1] }
    },
    { "tool": "frame", "choice": "White", "values": { "width": 14 } }
  ]
}
```

| | |
|---|---|
| `version` | The format's, for compatibility: `4` with a `decoder`, and `3` without, which brought hidden layers, and masks with many shapes. `2` had at most one, in a `shape` on its own, and is still read. A Tsubomi that only knows older ones says so and doesn't open it |
| `photo` | The photo's name in the package. Never an external path |
| `decoder` | For a RAW photo, the camera whose decoder develops it. `LX5`, the Panasonic Lumix LX5, is the only one so far, and only for its own photos. Missing for macOS's |
| `layers` | From the first drawn to the last. `raw` comes first, `crop` after the others and `frame` last, at most one of each. The rest can be there many times, in any order |

Each layer has its `tool`, and whichever of these it needs:

| | |
|---|---|
| `isHidden` | `true` for a layer that's kept but left out of the photo. Missing otherwise |
| `values` | Its settings, by name. One that's missing is at rest |
| `choice` | The film, the crop's ratio or the frame's color. Missing for no film, a free crop or no frame |
| `tints` | For `color`: `[x, y]` for `shadows`, `midtones` and `highlights`, a point on the color wheel, `x` to the right and `y` up. `[0, 0]` is the middle and no tint, 1 away is the edge. Red is to the right, and the hues go round counterclockwise |
| `curve` | For `curves`, the RGB one, for the three colors together: its points from the left, as `x,y` pairs in one string, from how light a tone is to how light it becomes, 0 for black and 1 for white. There are at least two, and before the first and after the last it's level. Missing when it's straight |
| `channels` | For `curves`: the same for `red`, `green` and `blue` on their own, which come before the `curve`, and for `luminance`, which comes after it and keeps the colors as they are |
| `center` | For `vignette`: `[x, y]`. Missing for the photo's middle |
| `crop` | For `crop`: quarter `turns` clockwise, from 0 to 3; the `rect` that's kept of the turned photo, `[x, y, width, height]`; and `isSideways`, for a ratio the other way round, 5:4 for `4:5`. Missing when nothing is turned or cut |
| `shapes` | A mask's gradients and circles, as many as there are: the layer applies wherever any of them is. A gradient is all there up to `from` and gone past `to`. A circle has a `center`, a `radius`, and how much of it fades, its `softness`; with `isOutside` the layer is everywhere else |
| `mask` | The brush's strokes, in order, over the `shapes` if there are any. With neither, the layer applies everywhere |

Places are parts of the photo, from 0 to 1, from its top left: `[0.5, 0.5]` is the middle at any size. A stroke's `points` are `x,y` pairs in one string, its `radius`, as a circle's, is a part of the photo's longer side, and `softness` and `strength` go from 0 to 1. With `isErasing` it takes away from the shapes and the strokes before it. Masks and the vignette's center are placed on the photo before it's turned and cropped, so a new crop never shifts them.

The settings, and where they rest:

| Tool | `values` | `choice` |
|---|---|---|
| `raw` | `exposure` −3 to 3 stops · `recovery` 0 to 100 · `kelvin` 2000 to 12000, `noise` and `rawSharpness` 0 to 100, which rest at the photo's own · `tint` ±100 | |
| `adjust` | `brightness` `contrast` `saturation` `ambiance` `highlights` `shadows` `temperature`, all ±100 | |
| `details` | `structure` ±100 · `sharpness` 0 to 100 | |
| `color` | `balance` ±100 | |
| `film` | `strength` 0 to 100, rests at 100 · `grainOpacity` 0 to 100 · `grainSize` and `grainTexture` 0 to 100, rest at 50 | `KP1` `KP2` `KE1` `FS1` `FS2` `FP1` `TC1` |
| `vignette` | `vignette` ±100, darker below 0 · `vignetteSize` 0 to 100, rests at 50 | |
| `crop` | `straighten` ±45 degrees, clockwise above 0 · `vertical` and `horizontal` ±100, for perspective | `Original` `1:1` `4:5` `4:3` `3:2` `16:9` |
| `frame` | `width` 0 to 100, rests at 20; 100 is a quarter of the longer side | `Black` `White` |

Where it's not specified, they rest at 0.

You can change `edits.json` by hand while the project is closed. A number out of range is brought back into it, but a tool, setting or choice that Tsubomi doesn't know stops the project from opening.  
The preview and the icon catch up at the next `⌘S`.

The code is [`ProjectFile.swift`](Packages/TsubomiKit/Sources/TsubomiCore/ProjectFile.swift) for the file and [`Tool.swift`](Packages/TsubomiKit/Sources/TsubomiCore/Tool.swift) for the settings.

## Layout

| | |
|---|---|
| `App/` | The window |
| `Packages/TsubomiKit/Sources/TsubomiCore` | Tools, layers, crops, undo, and the files Tsubomi writes. No drawing |
| `Packages/TsubomiKit/Sources/TsubomiImaging` | Reading, developing, drawing and exporting photos |
| `Films/` | How the films were matched, and the chart to match them with |
| `Release/` | What makes the `.dmg` |
| `Sketches/` | The window's sketch, which the app was made from |

## What's next

Tsubomi was designed to have a small, defined set of features, and it now has all of them. Nothing else is planned.

## Contributing

Bug fixes, performance and quality improvements to what already exists are welcome. Major features are likely to be declined unless they were agreed on in an issue first, and forking Tsubomi to make it your own is encouraged. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

Tsubomi is licensed under the [Apache License 2.0](LICENSE).

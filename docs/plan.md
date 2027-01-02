# The plan

What Tsubomi is, as agreed with the author on 23 December 2026. It replaces Snapseed on the Mac for one person's way of editing: the tools they use, without the ones they don't.

## Tools

| Tool | | What's in it |
|---|---|---|
| **Raw** | once, first | The decoder where a camera has its own, exposure, highlight recovery, temperature, tint, noise reduction, sharpening. Only there for RAW files |
| **Adjust** | layer | Brightness, contrast, saturation, ambiance, highlights, shadows, temperature |
| **Details** | layer | Structure, sharpness |
| **Color** | layer | Color grading: a tint each for shadows, midtones and highlights, and the balance between them |
| **Curves** | layer | How light each tone comes out, from black to white, as a line pulled up or down at any point: one for the three colors together, one each for red, green and blue, and one for the luminance |
| **Film** | layer | A film and its strength; grain, with size, opacity and texture |
| **Vignette** | layer | Strength, size, and its center, dragged on the photo |
| **Crop** | once, after the layers | Free or at a ratio, quarter turns, straightening, perspective |
| **Frame** | once, last | A plain border with sharp corners, black or white, of any width |

### RAW decoders

macOS develops RAW files, and for some cameras it gets something wrong. Where that was measured, there's a decoder for the camera: still macOS's, with what's wrong put right. A file from that camera starts with it, and the first row in Raw is a menu to choose between it and macOS's: a menu, so there's room for however many there come to be. With any other camera there's nothing to choose, so nothing is shown.

It isn't one of the edits but what they're made over: the same with them and without, so comparing never changes how the file is read. A project has its name, from the first save. One without, as all those from before, is macOS's, so a decoder added for a camera changes no photo that was finished without it.

There's one, for the author's Panasonic Lumix LX5. macOS starts green a little higher than red and blue, then takes as much off all three in the shadows, and the darkest browns came out red. It was measured on one file, at ISO 80.

### Films

Seven, with Snapseed's names, since that's how the author knows them:

| | |
|---|---|
| KP1 | Kodak Portra 400 |
| KP2 | Kodak Portra 160 |
| KE1 | Kodak E200 |
| FS1 | Fuji Superia 200 |
| FS2 | Fuji Superia 800 |
| FP1 | Fuji Pro 400h |
| TC1 | Technicolor |

A film sets only the colors, and its strength is how far they go from the photo's to the film's. Choosing one turns grain on at its default settings, never at the film's own, and the grain is then adjusted by hand. Grain works without a film too.

Each is a table of what Snapseed's film makes of every color, worked out by `Films/match.swift` from `Films/chart.png`, which has every color, as the author exported it from Snapseed with each film at its strongest. On the colors of a photo they weren't matched to, they're within 2 levels of 255 of Snapseed's.

### Curves

The five Snapseed has: RGB, for the three colors together; red, green and blue, which come before it; and luminance, which comes after. RGB makes colors stronger as it adds contrast, and luminance leaves them as they are, only lighter or darker. Color can't do the job of red, green and blue: a tint there goes to the shadows, the midtones or the highlights, and never makes anything lighter or darker. Here one color is made lighter or darker, at any tone.

- The line starts straight. Pressed, it gets a point there, to be dragged; a double click takes a point away, or puts an end back in its corner. A point catches where the tone is as it was.
- Between two points it never goes past either, so lifting the midtones doesn't cut off the highlights.
- One line is chosen at a time, and the others show behind it in their colors once they aren't straight.
- The points are chosen and moved with the arrows and with two fingers, as settings are.
- Behind the line, faintly, is how much there is of each tone it's given: all three colors for RGB, and for the others only their own.
- With the pointer on the photo, the panel says what color is under it: red, green and blue from 0 to 100, and the luminance with its curve. It's marked on the chosen curve too. It's what the curve is given, with only the layers below it, and not what's on screen; the average of a small area, so that grain doesn't make it jump.

## Layers

- Clicking a tool adds a layer; clicking a layer opens it again. There's no Apply: a change is there as soon as it's made, and undone with ⌘Z. Enter only closes the layer, so that the same tool adds another. A layer left with nothing changed goes away.
- Raw comes first, Crop after the layers and Frame last, so a new crop never shifts anything else. The layers in between can be dragged into another order.
- A right click on a layer deletes it, duplicates it or hides it. A copy goes right over its layer, and opens. Raw, Crop and Frame can't be duplicated, since there's one of each.
- Two fingers sideways over a layer push it aside. Left and let go, it's deleted; right, it opens a menu to duplicate it or hide it, and goes back to its place. What's behind it lights up, with a tap from the trackpad, once it's far enough; let go before, it goes back.
- A hidden layer is kept, in the project too, and left out of the photo. Its name is darker in the list and its kanji or icon dotted, without a word or a symbol for it. Changing a hidden layer shows it again, since a change is there as soon as it's made; its mask and its crop show while they're being worked on.
- A mask says where a layer applies: painted with a brush, fading from one side to the other (linear), or a circle.
- A mask has as many gradients and circles as are drawn, of both kinds, and the layer applies wherever any of them is. Where two fades cross there's more than either, without a crease. The brush adds to them all and erases from them all, so what was erased stays so when a shape is moved or another is drawn.
- A linear mask or a circle is drawn by dragging over the photo, then moved by its middle, and pulled by its ends or its edge. Dragging from anywhere else draws another, inside one that's there too. The gradient catches upright and level. The circle has a size and a softness, and applies inside it or outside.
- Those of the kind being drawn show, the one that's being set brighter than the others: the last drawn or taken hold of.

## Window

- Layers on the left, the open tool's settings on the right, the tools along the bottom, in the order the author drags them into. Few buttons, as in Koyomi.
- The panels stand at the window's edges, parted from the photo by thin lines, never over it.
- A thin strip along the top holds the traffic lights, the photo's name and the few buttons. It and the toolbar are as wide as the window.
- A moon and a sun in the strip say when Night Shift and True Tone are on, since the colors on screen aren't the photo's then. Clicked, they open Displays in System Settings.
- Beside them, a tray with an arrow into it says when there are changes that aren't saved: the same ones quitting would ask about. Clicked, it saves them.
- Pictures stay on the graphics card from drawing to screen, and one that wouldn't change isn't drawn again, as while pulling a crop's corner.
- The accent is ochre, a gold: `#D9A441` on black, `#8F6414` on white, where the lighter one couldn't be read.
- The tools are marked with **kanji** (生 切 調 曲 細 色 銀 陰 枠) or with **icons**, always beside their names.
- The background is black or white, and the panels go with it.
- Hold a key to see the photo without its edits, still cropped and turned; with Shift, the whole original; with Option, only without the layer that's open. Not with ⌘, which is Spotlight's.

### Settings on their lines

- A setting drags by its whole row, and a double click puts it back. Two fingers over the panel move the one that's chosen: up or right for more.
- Three fingers over the panel choose another: up for the one after, down for the one before, one at a time. If macOS has three fingers open Mission Control, it takes them first: in System Settings that can be four.
- It catches, with a tap from the trackpad, at zero or wherever it rests, and more lightly at the marks on its line: quarters, whole stops of exposure, and 3200, 4000, 5500, 6500 and 7500 K. A little more push lets it go, and every value can still be reached.

### Zooming

- Pinching zooms around the pointer, and two fingers or a drag move the photo. A mouse's wheel zooms.
- It catches, with a tap from the trackpad, where the photo is all in view and at its real size. A little more push lets it go.
- All in view is the smallest it gets. No part of the photo can be lost off screen.

## Settings

In `~/.config/tsubomi/config.json`, JSON5 like Koyomi's, and each with its place in the menu bar or the window:

| | | Changed from |
|---|---|---|
| Tool marks | kanji or icons, kanji unless changed | View menu |
| Background | black or white | View menu, `B`, the button over the photo |
| Tools | their order | Dragging them |

## Keyboard

| Key | |
|---|---|
| `⌘1` … `⌘9` | The tools on screen, in the toolbar's order |
| `↑` `↓` | The setting before, the one after |
| `←` `→` | Less, more; with Shift, ten times as much |
| `⌥↑` `⌥↓` | The layer above, the one below |
| `M` `L` `C` | The layer's mask: with the brush, linear, a circle; again when it's done |
| `X` | In a mask, paint or erase; the gradient the other way; inside the circle or outside |
| `R` `⇧R` | In Crop, a quarter turn each way |
| `⌘D` | Duplicate the layer |
| `H` | Hide the layer, or show it |
| `⌫` | Delete the layer; while drawing a mask's gradients or circles, only the one being set |
| Space, `⇧`Space | While held: without edits, the original |
| `⌥`Space | While held: without the open layer, and with all the others |
| `B` | Black or white background |
| `⌘0` | All in view |
| `Z` | The photo's real size, and back |
| `⌘+` `⌘-` | Zoom in, out |
| `⌘Z` `⇧⌘Z` | Undo, redo |
| `⌘O` `⌘S` `⌘E` | Open, save as a project, export |
| Enter | Done with the layer: close its tool, and its mask with it |
| Esc | Close the mask, and then the tool |

The numbers count what's there: with a RAW photo `⌘1` is Raw, and with any other it's the tool after it.

## Files

- Photos stay in their folders, external drives included. There's no library.
- `⌘S` saves a project, `IMG_1234.tsubomi`: the photo as it was taken, its layers, and a picture of how it looks. It's one file to the Finder, holds all it needs, and opens with its layers as they were left. The first time it asks where.
- macOS opens projects in Tsubomi, since the app says they're its own: there's nothing to ask on the first launch.
- In the Finder a project looks like its edited photo: the space bar shows it large, and its icon is the photo with the app's icon on a corner. Both are in the project, so no extension is needed.
- Each save puts a whole new project in the place of the old one: it's never half saved, and the Finder shows the new icon. Tags given in the Finder stay.
- `⌘E` exports a finished JPEG or PNG, and nothing beside it.
- Nothing is written unless it's asked for. Quitting, closing the window or opening another photo asks first about edits that would be lost: those neither saved nor exported, and in a project those not saved.
- RAW is read by macOS. The author's camera is a Panasonic Lumix LX5, which macOS 27.2 lists as supported; [its decoder](#raw-decoders) puts its shadows right. That was measured at ISO 80, and is still to be checked at higher ones.

## Releases

`Tsubomi-<version>.dmg`, made by `Release/make-dmg.sh` with Apple's own tools and attached to a GitHub release tagged with the bare version, as for Kuri and Koyomi. The cask `tsubomi` in `Haruno19/homebrew-tap` points at it by version and checksum, which the script prints. Only for Apple silicon, and not notarized: the first launch takes an extra step, which the README explains.

## Left out

Looks, a photo library, a command-line client, healing, text, double exposure, portrait tools, and the drama, glow, noir and black-and-white filters.

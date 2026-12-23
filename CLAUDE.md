# Working on Tsubomi

Tsubomi is a small photo editor for macOS, with RAW support, following the same principles as Kuri and Koyomi. Read [docs/plan.md](docs/plan.md) before changing anything: it's what was agreed with the author.

## Current priorities

The sketch in `Sketches/` is finished, and the app is being built from it. Where the two differ, `docs/plan.md` is right: the toolbar's width and the accent changed after the sketch. The films come last: they need the author's exports from Snapseed.

## Principles that shape every change

- **Essential.** Only the tools in the plan. Prefer removing a concept to adding one.
- **No dependencies** besides Apple's frameworks.
- **The photo's file is never written to.**
- **Snappy.** Nothing waits for the photo: the interface never blocks on rendering.
- **Everything has a key**, and a menu item that shows it.

## Working agreements

- Commit directly on `main`, one commit per coherent step, saying what changed and why. Push only when asked.
- The author's photos never go in the repository. The sketches draw a made-up one, or open the path they're given.
- When something in the plan changes, change `docs/plan.md` with it.

## Code conventions

- Swift 6 with strict concurrency; main-actor default isolation outside packages.
- Doc comments explain *why*, not what the next line does.
- Timings and sizes are named constants, in `Tune`.

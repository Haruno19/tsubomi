<h1 align="center">Tsubomi</h1>

A photo editor for the Mac: the photo, its layers, and nothing else. *Tsubomi* (蕾) is Japanese for a flower bud.

It's being designed. There's no app yet: [docs/plan.md](docs/plan.md) says what it will be, and `Sketches/` has the window being tried out.

```bash
swift run --package-path Sketches Window [photo]
```

## Principles

- **Essential.** The handful of tools its author uses, done well.
- **Yours stays yours.** The photo's file is never changed. Edits are a small text file beside it.
- **Mac-only, Mac-native.** Swift, Apple frameworks, no other dependency.
- **Snappy.** Every change shows while the slider moves, and every tool is a key away.

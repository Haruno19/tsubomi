# Contributing to Tsubomi

Tsubomi's first principle is to be **essential**: a few tools, done well. That shapes what this repository accepts more than anything else, so please read this before opening a pull request.

## Tsubomi's scope

Tsubomi was designed around a small, defined set of features, and it has nearly all of them. What's still to come is in the README, under [What's next](README.md#whats-next), and that list is short on purpose. Growing beyond it isn't what this project is for.

**Welcome:**

- **Bug fixes.** Something that doesn't work as described, crashes, loses edits, or draws a photo wrong.
- **Performance.** Faster drawing, opening and exporting, less memory, lower energy use. Nothing in Tsubomi should wait for the photo.
- **Quality of what already exists.** Better results from the tools there are, accessibility, keyboard use, clearer wording, closer adherence to macOS conventions, rough edges in an existing flow.
- **Documentation.** Corrections and clarifications.
- **What's next.** Help with a feature on that list. Open an issue first, so we can agree on how it should work.

**Likely to be declined:**

- Major features that weren't agreed on in an issue first, however well made: new tools, filters, film looks, a photo library, support for other platforms.
- New settings, configuration keys, panels, buttons or redesigns. A change to the interface should fix or improve something, not just add or restyle it.
- New dependencies. Tsubomi uses only Apple's frameworks.
- Refactors, renames or style changes that don't fix a problem.

A quick test: *does the change make something Tsubomi already does work better, faster or more clearly?* If yes, it's welcome.

## Forks are encouraged

Everyone edits photos differently. If you want Tsubomi with more in it, or with something else in it, fork it and make it yours. That's not a consolation prize, it's the recommended way: the license (Apache 2.0) is there for exactly this.

The code tries to make it easy. Tools and their settings are plain values in `TsubomiCore`, how they draw is in `TsubomiImaging`, and neither knows about the window. The [project file](README.md#project-file) is documented too.

Please give your fork its own name and icon, so people can tell the two apart.

## Ideas

If you believe a feature would substantially improve Tsubomi and still fit it, open an issue and let's talk about it before you write any code. A few may make it in. Most ideas, however good, will fit better in a fork.

## Before you open a pull request

- **For anything bigger than a small fix, open an issue first.** It saves you time if the change falls outside the scope above.
- **Read [docs/plan.md](docs/plan.md)**, which says what Tsubomi is and isn't, and follow the principles and code conventions in [CLAUDE.md](CLAUDE.md). They're written for coding agents but apply to everyone.
- **Keep old projects opening.** If you change what's written in a `.tsubomi`, change the README's [Project file](README.md#project-file) section with it.
- **Test it.** `swift test --package-path Packages/TsubomiKit` passes, and the app builds.
- **Keep it to one coherent change**, and say what problem it solves and how you checked it. For performance or drawing fixes, include before-and-after measurements or pictures.
- **Leave photos out of the repository.** The tests draw their own.

Contributions are licensed under Apache 2.0, the same as the rest of Tsubomi (section 5 of the [license](LICENSE)).

## Reporting bugs

Open an issue with your macOS version and Mac, the kind of photo (and the camera, if it's RAW), the steps that lead to the problem, and what you expected instead. macOS does the reading of RAW files, so if Preview can't open one either, Tsubomi can't help it.

A photo or a project makes a problem much easier to find, but attach only what you're happy to make public: a `.tsubomi` has the whole original photo in it, with its date and place if the camera wrote them.

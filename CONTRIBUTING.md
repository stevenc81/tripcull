# Contributing to tripcull

This guide shows how to build and test tripcull, and how to make a change. Its rules apply to people and to coding agents.

## Requirements

You need what the [README lists](README.md#requirements), with the Command Line Tools. You need `agy` only for a live run with Gemini.

## Build and test

| Task | Command |
|---|---|
| Build | `swift build` |
| Run the tests | `swift test` |
| Build the app | `scripts/make-app.sh` |
| Show the options | `.build/debug/tripcull --help` |

`scripts/make-app.sh` makes `.build/tripcull.app`. The tests work in temp folders with generated images, never in a folder of real photos. They give tripcull a fake `agy`, so they make no Gemini call.

## Project layout

| File | What it holds |
|---|---|
| `Sources/tripcull/App.swift` | The start of the app, the option parser, the usage text, the window, the menus and `--test-render` |
| `Sources/tripcull/Model.swift` | The options and the app state: open, stop, the scan, the marks, the keys, Quick Look and the Trash step with its checks |
| `Sources/tripcull/Analyze.swift` | The folder scan and the measures of each photo |
| `Sources/tripcull/Plan.swift` | The default thresholds, the flags, the duplicate groups, the local pick and the review groups |
| `Sources/tripcull/Gemini.swift` | The search for `agy`, the contact sheets, the `agy` call and the reply parser |
| `Sources/tripcull/Views.swift` | The SwiftUI screens |
| `Sources/tripcull/Report.swift` | The writers of `report.csv` and `pairs.csv` |
| `Tests/tripcullTests/OptionsTests.swift` | The option parser |
| `Tests/tripcullTests/AnalyzeTests.swift` | The scan, the measures and the contact sheets |
| `Tests/tripcullTests/PlanTests.swift` | The flags, the duplicate groups, the local pick and the review groups |
| `Tests/tripcullTests/GeminiTests.swift` | The reply parser, and the judge with a fake `agy` |
| `Tests/tripcullTests/ModelTests.swift` | The marks, the keys, open and stop, the scan, and the Trash step with a fake mover |
| `Tests/tripcullTests/ReportTests.swift` | The report files |
| `Tests/tripcullTests/Support.swift` | Helpers for the tests: test photos, temp folders and generated images |
| `scripts/make-app.sh` | Builds the app bundle and signs it ad hoc |
| `scripts/icon.swift` | Draws the app icon |
| `docs/spec.md` | The spec, the source of truth for behavior |
| `docs/usage.md` | The user guide |
| `docs/sample-photos/` | 13 sample photos that Gemini generated, for checks and screenshots. Their metadata holds a capture time, and no location or camera data. |
| `docs/images/` | The screenshots in the README and the user guide |

## Change the spec first

[docs/spec.md](docs/spec.md) is the source of truth for behavior. To change what tripcull does:

1. Change the requirement in the spec, and its row in the [Verification](docs/spec.md#verification) table.
2. Change the code. Code comments say why, and point to a spec ID. They do not repeat a rule of the spec.
3. Change or add the tests. Start each test name with the spec IDs that it covers, for example `@Test("TRS-4 TRS-5 ...")`.
4. Run `swift test`.

The README, the user guide and this guide link to spec headings. AGENTS.md links to headings in this guide. If you rename a heading, fix those links.

## Check the screens without a window

With `--test-render`, tripcull draws each screen to PNG files, in Light and Dark Mode, and shows no window. This example uses the sample folder:

```sh
swift build
.build/debug/tripcull docs/sample-photos --test-render /tmp/tripcull-screens --judge local
```

Keep `--judge local`. Without it, the run sends contact sheets to Gemini and uses your Gemini quota. The screens and the file names are in CLI-8 to CLI-10, under [Command-line options](docs/spec.md#command-line-options-cli-1-to-cli-10).

## Never run Move to Trash on real photos

Move to Trash moves files to the real Trash.

- In a test, pass a fake mover to `AppModel.trash(move:)`, and work in a temp folder. No test calls `trash()` without a fake mover.
- To check the Trash step by hand, use a throwaway copy of a folder, such as a copy of `docs/sample-photos`.

## Report a bug

[Open an issue](https://github.com/stevenc81/tripcull/issues) on GitHub, and include:

- Your macOS version, and whether your Mac has Apple silicon or an Intel chip.
- The steps that show the bug, what you expected, and what happened.
- The lines that tripcull printed, if you started it from Terminal.

Do not attach your own photos. If you can, show the bug with `docs/sample-photos`.

## Report a security problem

Report it privately, as [SECURITY.md](SECURITY.md) explains.

# tripcull

A Mac app that finds look-alike, blurry and dark photos in a trip folder, and moves the ones you mark Delete to the Trash.

tripcull is for anyone with a trip folder full of look-alike photos. It groups these photos, and flags the ones that are blurry, too dark or blown out. Gemini suggests which photos to keep, and you make every decision in a review window.

![The review window: a duplicate group with Gemini's reason under each photo](docs/images/review.png)

The screenshot shows the AI-generated sample photos in [docs/sample-photos](docs/sample-photos).

## Features

- Finds look-alike photos that were taken close together, in the folder and all its subfolders.
- Shows a suggestion and a short reason under each photo, from Gemini or from tripcull's own scores.
- Starts every photo as Keep. Only the photos that you mark Delete move, and only after you confirm.
- Moves photos to the Trash, so you can get them back. It never writes, renames or deletes a file in your trip folder, unless you put a `--report` or `--test-render` folder inside it.
- Checks each photo again right before it moves it, and skips a photo that changed.
- Works with the keyboard and Quick Look.
- Writes a report of every photo's measures, if you ask for it.

## Requirements

- macOS 15 or later. tripcull is tested on Apple silicon only.
- Photos as HEIC or JPEG files in a folder, not in the Photos library.
- Swift 6.0 or later, to build the app. The Command Line Tools are enough. Install them with `xcode-select --install`. You do not need Xcode.
- Optional: `agy`, the command-line tool of Google Antigravity, for Gemini's suggestions. Install it with the steps in [Google's Quickstart](https://antigravity.google/docs/getting-started?tab=cli#setup), then run `agy` once in Terminal to sign in. Without `agy`, tripcull makes its own suggestions.

## Install

1. Clone this repository in Terminal, then go to its folder:

   ```sh
   git clone https://github.com/stevenc81/tripcull.git
   cd tripcull
   ```

2. Run `scripts/make-app.sh` in Terminal, in the repository folder. The script builds `.build/tripcull.app`.
3. Copy the app to the Applications folder: `cp -R .build/tripcull.app /Applications/`.
4. Open tripcull from the Applications folder.

To use tripcull on another Mac, copy `tripcull.app` to the Applications folder of that Mac. That Mac needs no Swift. An app that you build on a Mac with Apple silicon runs only on Macs with Apple silicon.

The app is not notarized. If macOS blocks its first start on a Mac, allow it:

1. Open tripcull, then close the message from macOS.
2. Choose Apple menu > System Settings, then click Privacy & Security.
3. Click Open Anyway next to the message about tripcull. The button stays for about an hour after you try to open the app.
4. Enter your login password, then click OK.

Apple explains these steps in [Open a Mac app from an unknown developer](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac).

## Quick start

1. Open tripcull.
2. Click Choose Folder…, then choose your trip folder. You can also drop the folder on the window.
3. Wait while tripcull checks the photos and asks Gemini.
4. Go through the groups. Click a photo to switch it between Keep and Delete.
5. Click Move N to Trash in the toolbar, then click Move to Trash.

To try tripcull without your own photos, open the [sample photos](docs/usage.md#try-it-on-the-sample-photos). You can get the photos back from the Trash, as the [user guide](docs/usage.md#get-a-photo-back) shows. The guide also explains the keys and the options.

## Privacy

- With `agy`, tripcull sends Gemini one contact sheet per duplicate group. A contact sheet is one image with small copies of the group's photos, each with a number.
- tripcull sends no file names, no path of your trip folder and no photo metadata, such as location, capture time or camera.
- Photos that are in no duplicate group never go to Gemini.
- tripcull's own code makes no network connection.
- To send nothing to Gemini, [start tripcull from Terminal](docs/usage.md#command-line-options) with `--judge local`. Without `agy`, tripcull sends nothing either.

The exact rules are in the spec, under [Privacy and temp files](docs/spec.md#privacy-and-temp-files-prv-1-to-prv-6).

## Documentation

| Document | What it covers |
|---|---|
| [User guide](docs/usage.md) | Each step, the keys, Gemini and local suggestions, the options, reports and troubleshooting |
| [Contributing](CONTRIBUTING.md) | How to build and test, the project layout, and the rules for a change |
| [Spec](docs/spec.md) | The exact behavior, limits and texts, and how each rule is checked |

## License

tripcull uses the [MIT License](LICENSE).

# tripcull user guide

This guide shows how to use tripcull, step by step. The exact rules, limits and texts are in the [spec](spec.md).

## Try it on the sample photos

The folder `docs/sample-photos` in this repository holds 13 sample photos. Gemini generated these images, so they are not real photos. The screenshots of the review window in this guide show them.

1. Open tripcull.
2. Click Choose Folder…, then choose `docs/sample-photos` in your copy of the repository.

To get the suggestions without Gemini, run this command in Terminal, in the repository folder:

```sh
/Applications/tripcull.app/Contents/MacOS/tripcull docs/sample-photos --judge local
```

In a test on macOS 27 with the default limits, tripcull made these 5 groups:

| Group | Photos | About the group |
|---|---|---|
| 1 | IMG_0002, IMG_0003, IMG_0004 | Look-alike photos of a boat. IMG_0003 and IMG_0004 are crops, and IMG_0004 is also darker and tilted. |
| 2 | IMG_0005, IMG_0006 | Look-alike photos of a seafood plate. |
| 3 | IMG_0008, IMG_0009 | Look-alike photos of a temple roof. |
| 4 | IMG_0010 | "Looks blurry." |
| 5 | IMG_0013 | "Mostly black: too dark." |

IMG_0001, IMG_0007, IMG_0011 and IMG_0012 are in no group. IMG_0007 shows a different seafood plate. With the [option](#command-line-options) `--distance 0.25`, it joins Group 2. In this test, Gemini and the local pick both suggested keeping IMG_0002, IMG_0006 and IMG_0008.

To try Move to Trash, make a copy of the folder in Finder, and open the copy.

## Open a folder

![The welcome screen, with the Choose Folder button](images/welcome.png)

1. Open tripcull.
2. Click Choose Folder…, then choose your trip folder.

You can also drop a folder on the window, or choose File > Open Folder… (⌘O).

tripcull checks the HEIC and JPEG photos in the folder and in all its subfolders. It skips hidden files and folders, packages such as a Photos library, symbolic links, and folders named `rejects` or `tripcull`. The full rules are under [File selection](spec.md#file-selection-sel-1-to-sel-7).

## What the scan does

While tripcull works, the window shows a progress bar and a status line. To stop the scan, click Stop or press Esc. tripcull then goes back to the welcome screen and keeps nothing of the scan.

| Status line | What tripcull does |
|---|---|
| Looking for photos… | It lists the HEIC and JPEG files. |
| Checking N photos… | It measures each photo: its capture time, its blur, its dark and bright pixels, a look-alike print and an aesthetics score. The print and the score come from Apple's Vision framework. |
| Asking Gemini about N groups… | It sends the duplicate groups to Gemini. With `--judge local`, tripcull skips this step. |

Then tripcull makes two kinds of group:

- A duplicate group holds 2 or more photos. Every pair of its photos looks alike and was taken within `--window` seconds of each other.
- A single-photo group holds one photo that is blurry, too dark or blown out, and is in no duplicate group.

A photo without a capture time in its metadata never joins a duplicate group. It can still get a single-photo group. tripcull leaves alone each photo that it cannot read, and a notice under the photos counts these photos. The rules are under [Groups and flags](spec.md#groups-and-flags-grp-1-to-grp-9).

If the folder has no HEIC or JPEG photos, tripcull shows No Photos Found. If it finds photos but makes no group, it shows No Duplicates Found.

## Review the groups

![A duplicate group, with Gemini's reason under each photo](images/review.png)

The sidebar lists the groups in the order that the photos were taken. Each row shows the group's first photo and a short summary. Above the photos, a help line explains the group. For a duplicate group, it says who made the suggestions: Gemini or tripcull.

Under each photo, tripcull shows:

- The mark, Keep or Delete. Only your marks decide what moves to the Trash.
- "Suggested: Delete" in orange, if the suggestion for the photo is Delete.
- The reason for the suggestion.

Every photo starts as Keep, whatever the suggestion. Click a photo to switch it between Keep and Delete. Return does the same for the highlighted photo. A photo marked Delete looks faded and has a trash badge.

You can mark every photo of a duplicate group Delete. The alert in [Move photos to the Trash](#move-photos-to-the-trash) then tells you so.

![A single-photo group with a blurry photo](images/flagged.png)

In a single-photo group, the suggestion is always Delete. The reason names the problem: blurry, too dark or blown out.

### Keys

| Key | What it does |
|---|---|
| ↑ and ↓ | Opens the previous or the next group. |
| ← and → | Moves the highlight to the previous or the next photo. |
| Return | Switches the highlighted photo between Keep and Delete. |
| Space | Opens the highlighted photo in Quick Look. |

The File menu commands and their keys are in REV-20, under [Review window and keys](spec.md#review-window-and-keys-rev-1-to-rev-25).

### Quick Look and the photo menu

To see a photo bigger in Quick Look, double-click it. Space does the same for the highlighted photo. In Quick Look, the arrow keys step through the photos of the group.

Right-click a photo for these commands: Mark as Delete (or Mark as Keep), Quick Look and Show in Finder.

### When tripcull drops your marks

tripcull keeps your marks only while the folder is open. If you open another folder or close the window, tripcull drops your marks without asking. Closing the window also quits tripcull.

## Move photos to the Trash

1. Click Move N to Trash in the toolbar. N is the number of photos marked Delete.
2. Click Move to Trash in the alert. Cancel moves nothing.

If you marked every photo of a duplicate group Delete, the alert counts these groups: "This moves every photo of 2 groups."

tripcull moves the photos one at a time. Right before each move, it checks again that the folder and the photo did not change. For a duplicate group with a photo marked Keep, it also checks that a Keep photo of the group is still there and unchanged. tripcull skips each photo that fails a check. If the folder changed, tripcull stops and moves nothing more. The last screen shows how many photos moved, and lists each skipped photo with the reason. The checks are under [Trash and safety checks](spec.md#trash-and-safety-checks-trs-1-to-trs-6).

### Get a photo back

1. Click the Trash icon in the Dock.
2. Select the photo, then choose File > Put Back.

Put Back is not tested with tripcull. If Put Back is not in the menu, drag the photo from the Trash to its folder.

## Gemini or local suggestions

| | Gemini (the default) | Local (`--judge local`) |
|---|---|---|
| Who suggests | Gemini, through `agy` | tripcull, from its own scores |
| What leaves the Mac | One contact sheet per duplicate group | Nothing |
| Photos to keep | One photo, or all photos of the group | One photo |
| Reason under each photo | A short text from Gemini | "Scored best of these photos." or "Looks the same as photo K, which scored better." |

The [Privacy](../README.md#privacy) section of the README says what a contact sheet holds, and what tripcull never sends to Gemini. tripcull asks Gemini to keep all photos of a group when a person's expression, eyes, gaze or pose differs between them.

The local pick first leaves out the blurry, dark and blown-out photos, unless every photo of the group has such a flag. Of the photos with the best aesthetics score, or almost the best, it keeps the sharpest one. The suggestions for single-photo groups always come from tripcull's own measures.

If Gemini does not answer for a group, tripcull makes its own pick for that group, and a notice under the photos says so. The help line of that group says that tripcull made the suggestions.

Gemini's suggestions and reasons can change from one run to the next, and a reason can be wrong. Check every group before you move anything to the Trash.

With Gemini, tripcull keeps small copies of the photos in your temp folder during the scan, and removes them when the scan ends. The rules are under [Gemini judge and local pick](spec.md#gemini-judge-and-local-pick-jdg-1-to-jdg-19) and [Privacy and temp files](spec.md#privacy-and-temp-files-prv-1-to-prv-6).

## Command-line options

To use an option, start tripcull from Terminal. For example, this command opens a folder and uses the local pick:

```sh
/Applications/tripcull.app/Contents/MacOS/tripcull ~/Pictures/trip --judge local
```

| Option | What it does |
|---|---|
| `<folder>` | Opens this folder at launch. |
| `--judge gemini` or `--judge local` | Chooses who makes the suggestions. |
| `--model ID` | Chooses the Gemini model. `agy models` lists the models. |
| `--report DIR` | Writes the report files to the folder `DIR`. See [Reports](#reports). |
| `--window SEC` | Sets the longest time between two photos of a duplicate group, in seconds. |
| `--distance D` | Sets how alike two photos must look to be in a duplicate group. A lower number asks for photos that look more alike. |
| `--blur B` | Flags a photo as blurry when its blur score is under `B`. A higher number flags more photos. |
| `-h` or `--help` | Prints the usage text and quits. |

The defaults of `--window`, `--distance` and `--blur` are in CLI-5, under [Command-line options](spec.md#command-line-options-cli-1-to-cli-10). The `--help` option shows the default model.

## Reports

To see the numbers behind the groups and the flags, add `--report` and a folder:

```sh
/Applications/tripcull.app/Contents/MacOS/tripcull ~/Pictures/trip --report ~/Desktop/trip-report
```

tripcull makes the folder if it does not exist. After the scan, it writes two files there, and replaces older files with the same names:

| File | One row for each | Use it to |
|---|---|---|
| `report.csv` | photo: its measures, its group, the suggestion, and the reason or the error | See why tripcull flagged a photo, or why it could not read it. |
| `pairs.csv` | pair of photos taken within `--window` seconds: the time between them, and how alike they look | Choose a `--distance` for your photos. |

The `suggested` column holds the suggestion, not your mark. Put the report folder outside the trip folder, so that tripcull writes nothing in the trip folder. The columns are under [Report files and console output](spec.md#report-files-and-console-output-rpt-1-to-rpt-5).

When you start tripcull from Terminal, it also prints a summary line after each scan, and one line for each `agy` call.

## Troubleshooting

| Message | What to do |
|---|---|
| Gemini isn’t available, so tripcull made its own picks. | tripcull did not find `agy`. Install it and sign in, as the [README requirements](../README.md#requirements) say. Then open the folder again. The folders where tripcull looks for `agy` are in JDG-3, under [Gemini judge and local pick](spec.md#gemini-judge-and-local-pick-jdg-1-to-jdg-19). |
| Gemini model … is not available. | Run `agy models` in Terminal. Then start tripcull from Terminal with `--model` and one of the listed models. |
| Gemini didn’t answer, so tripcull made its own picks. | Run `agy login --status` to check that `agy` is signed in, and `agy usage` to check your quota. To see why the calls failed, start tripcull from Terminal and read the `agy failed:` lines. |
| Gemini answered N of M groups. | tripcull made its own picks for the other groups. Check them before you move anything to the Trash. |
| tripcull can’t read the folder … | Check that you can open the folder in Finder. To see who may read it, select the folder and choose File > Get Info. |
| … is not a folder. | You opened something that is not a folder, such as a file. Choose a folder. |
| N photos could not be read and were left alone. | tripcull does not show or move these photos. Run tripcull with `--report`: `report.csv` gives the error for each photo. |
| N items could not be read. | tripcull could not read a file or a subfolder, for example one without read permission. It checked the rest. |

# tripcull spec

This spec says what tripcull does. It is the source of truth for tripcull's behavior. To change the behavior, change this spec first, then the code, then the tests. `README.md` introduces tripcull, `docs/usage.md` is the user guide, and `CONTRIBUTING.md` is the guide for a change. They link to this spec for the exact rules. The words "not checked" mark a statement that no test and no run confirmed.

## Purpose and scope

tripcull finds duplicate photos, and photos that are blurry, too dark or blown out, in one trip folder. The user marks each photo Keep or Delete in a review window. Then tripcull moves the photos marked Delete to the macOS Trash.

- Platform: macOS 15 or later (BLD-1, BLD-2). Tested on Apple silicon only. Intel Macs: not checked.
- Tools: tripcull measures photos with ImageIO and Vision, and draws its window with SwiftUI and AppKit. It asks Gemini through the `agy` command-line tool, which is optional.
- Input: one folder, and the HEIC and JPEG photos under it.
- Output: the review window and the moves to the Trash. On request, tripcull also writes report files (`--report`), screen images (`--test-render`) and console lines.

What tripcull never does:

- It never writes, renames or deletes a file in the folder. Its only change there is to move photos to the Trash, after the user marks them Delete and confirms (TRS-1). The one exception is a `--report` or `--test-render` folder that the user puts inside the folder.
- It never deletes a photo outright. It uses the Trash (TRS-2), and it deletes only its own temp files (PRV-5).
- It never moves a photo that the user did not mark Delete. Every photo starts as Keep (GRP-8).
- It never puts a full photo, a photo's file name or the folder path in the prompt or the contact sheets for Gemini (PRV-2 to PRV-4).

## Terms

| Term | Meaning |
|---|---|
| folder | The folder that the user opens. tripcull names each photo by its path relative to this folder. |
| photo | A file that the scan selects (SEL-1 to SEL-4). |
| unreadable photo | A photo with an error (MEA-2). |
| close pair | Two photos taken at most `--window` seconds apart, with a feature-print distance under `--distance` (GRP-2). |
| duplicate group | Two or more photos in which every pair is a close pair (GRP-3). |
| flag | A quality problem: blurry, too dark or blown out (GRP-5). |
| single-photo group | One flagged photo that is in no duplicate group (GRP-6). |
| group | A duplicate group or a single-photo group. Each group is one row in the sidebar. |
| judge | What makes the suggestions: Gemini through agy, or the local pick (JDG-14). |
| suggestion | The judge's Keep or Delete for a photo. |
| mark | The user's Keep or Delete for a photo. Only marks decide what moves to the Trash. |
| batch | Up to 6 duplicate groups that go to Gemini in one agy call (JDG-5). |
| contact sheet | One JPEG image per duplicate group that shows its photos with numbers (JDG-6). |
| verdict | Gemini's answer for one group, after it passes JDG-12. |
| call folder | The temp folder of one agy call (PRV-5). |
| thumbnails folder | The temp folder with one thumbnail per photo (PRV-5). |
| highlight | The marker on one photo of the current group. Return and Space act on the highlighted photo. |
| notice | The message about Gemini, unreadable photos or unreadable items (ERR-3). |

## Requirements

Each requirement is one testable statement, followed by the file and function that implement it. The Verification table at the end says how to check each requirement.

### Command-line options (CLI-1 to CLI-10)

- **CLI-1** tripcull accepts `tripcull [<folder>] [--judge gemini|local] [--model ID] [--report DIR] [--window SEC] [--distance D] [--blur B]`. If a folder is given, tripcull opens it at launch.\
  Code: `App.swift` `parseOptions()`, `AppDelegate.applicationDidFinishLaunching(_:)`.
- **CLI-2** For `-h` or `--help`, tripcull prints the usage text to stdout and exits with status 0.\
  Code: `App.swift` `parseOptions()`, `Main.options`, `usage`.
- **CLI-3** tripcull uses the judge `gemini` by default. `--judge` accepts only `gemini` or `local`. For any other value, tripcull prints `unknown judge: <value>` to stderr and exits with status 1.\
  Code: `App.swift` `parseOptions()`, `Main.options`; `Model.swift` `Options`.
- **CLI-4** tripcull uses the model `gemini-4-hydrogen-low` by default. The usage text shows this default. tripcull passes any `--model` value to agy without a check (JDG-18).\
  Code: `Model.swift` `Options`; `App.swift` `usage`; `Gemini.swift` `GeminiJudge.ask()`.
- **CLI-5** tripcull uses `--window 120` (seconds), `--distance 0.12` and `--blur 10` by default. The dark limit 0.60 and the bright limit 0.30 have no option.\
  Code: `Plan.swift` `Settings`; `App.swift` `parseOptions()`.
- **CLI-6** If an option has no value, tripcull prints `<option> needs a value` to stderr and exits with status 1. `--window`, `--distance` and `--blur` need a finite number that is 0 or more. For any other value, such as `x`, `nan`, `inf` or `-5`, tripcull prints `<option> needs a number that is 0 or more` to stderr and exits with status 1.\
  Code: `App.swift` `parseOptions()`, `Main.options`.
- **CLI-7** For an unknown argument that starts with `-`, and for a second folder, tripcull prints the usage text to stderr and exits with status 1. tripcull ignores arguments that start with `-psn_`.\
  Code: `App.swift` `parseOptions()`, `Main.options`.
- **CLI-8** With `--test-render DIR`, tripcull shows no window and no Dock icon, and never moves a photo to the Trash. It draws each screen in Light and Dark Mode in a 1300×820-point window. It saves the images as `DIR/<screen>-light.png` and `DIR/<screen>-dark.png`, then exits with status 0. The usage text does not list this option.\
  Code: `App.swift` `Main.main()`, `renderScreens()`.
- **CLI-9** Without a folder, `--test-render` draws the screens `welcome` and `progress`. With a folder, tripcull also scans the folder with the given options, Gemini included unless `--judge local` is given. Then it draws `group-1` to `group-<N>` and `group-1-notice`, but only if the folder has a group. It always draws `empty`, `no-photos` and `result`.\
  Code: `App.swift` `renderScreens()`.
- **CLI-10** In `--test-render`, the screens `progress`, `group-1-notice` and `result` show sample texts and counts, not the data of the folder.\
  Code: `App.swift` `renderScreens()`.

### File selection (SEL-1 to SEL-7)

- **SEL-1** tripcull selects the files in the folder and in all its subfolders whose extension is `heic`, `jpg` or `jpeg`, in any letter case.\
  Code: `Analyze.swift` `scan()`.
- **SEL-2** tripcull skips each folder named exactly `rejects` or `tripcull`, at any depth, with everything in it. The name match is case-sensitive.\
  Code: `Analyze.swift` `scan()`.
- **SEL-3** tripcull skips hidden files and hidden folders. It does not look inside packages, such as an app or a `.photoslibrary` package.\
  Code: `Analyze.swift` `scan()`.
- **SEL-4** tripcull selects only regular files. It skips a symbolic link to a file, and it does not look inside a folder behind a symbolic link.\
  Code: `Analyze.swift` `scan()`.
- **SEL-5** tripcull names each photo by its path relative to the folder, and sorts the photos by that path.\
  Code: `Analyze.swift` `scan()`, `relativePath()`.
- **SEL-6** When the user opens a folder, tripcull first resolves the symbolic links in its path. It uses the result as the folder.\
  Code: `Model.swift` `AppModel.open()`.
- **SEL-7** If tripcull cannot list the folder, it scans nothing and shows the error of ERR-4. If tripcull cannot read an item under the folder, such as a subfolder without read permission, it scans the rest. It counts each such item for the notice (ERR-3).\
  Code: `Analyze.swift` `scan()`; `Model.swift` `AppModel.work()`.

### Measures (MEA-1 to MEA-9)

- **MEA-1** tripcull measures at most 8 photos at the same time. It updates the progress bar after each photo.\
  Code: `Analyze.swift` `analyzeAll()`.
- **MEA-2** tripcull records at most one error per photo, from the first step that fails:
  1. `cannot open`: ImageIO cannot open the file.
  2. `not a HEIC or JPEG photo`: the ImageIO type is not `public.heic` or `public.jpeg`, whatever the extension.
  3. `cannot decode`: ImageIO cannot make the thumbnail.
  4. `vision: <system message>`: a Vision request failed.

  Code: `Analyze.swift` `analyze()`, `isPhoto()`.
- **MEA-3** When tripcull opens a photo, it records the file's device, inode, size and modification time. TRS-5 uses them to detect a change.\
  Code: `Analyze.swift` `analyze()`, `identity()`.
- **MEA-4** tripcull reads the capture time from EXIF `DateTimeOriginal` (`yyyy:MM:dd HH:mm:ss`) as wall-clock time. It ignores EXIF time-zone offsets and the Mac's time zone. It adds EXIF `SubsecTimeOriginal` as a fraction of a second. tripcull gives a photo without `DateTimeOriginal` no capture time. It never uses file dates.\
  Code: `Analyze.swift` `captureDate()`.
- **MEA-5** tripcull makes one thumbnail per photo from the full image, at most 1024 px on its long side, with the EXIF orientation applied. All pixel measures and Vision requests use this thumbnail.\
  Code: `Analyze.swift` `analyze()`, `thumbSide`.
- **MEA-6** tripcull makes an 8-bit gray copy of the thumbnail. It sets `dark` to the share of pixels below 15, and `bright` to the share of pixels above 245.\
  Code: `Analyze.swift` `pixelStats()`.
- **MEA-7** tripcull gives no blur score to a thumbnail under 64 px wide or high. For other thumbnails, it computes the blur score on the gray copy in 4 steps:
  1. Split the image into a 4×4 grid of tiles.
  2. In each tile, take the variance of the second difference across x (left + right - 2 × center), and across y. Skip the 1-pixel image border.
  3. For each direction, average the 3 highest tile variances.
  4. Use the lower of the two averages if it is at least 1. Else, use the higher one.

  Code: `Analyze.swift` `pixelStats()`.
- **MEA-8** For each photo, tripcull gets the Vision feature print (`GenerateImageFeaturePrintRequest`), the aesthetics score (`CalculateImageAestheticsScoresRequest`, `overallScore`) and the utility flag (`isUtility`). Only the report uses the utility flag (RPT-2).\
  Code: `Analyze.swift` `analyze()`.
- **MEA-9** With the judge `gemini`, tripcull saves each thumbnail as a JPEG at quality 0.75 in the thumbnails folder, before the Vision requests. With `--judge local`, tripcull saves no thumbnail file.\
  Code: `Analyze.swift` `analyze()`, `writeJPEG()`, `thumbURL()`; `Model.swift` `AppModel.work()`.

### Groups and flags (GRP-1 to GRP-9)

- **GRP-1** tripcull groups only photos that have a capture time, a feature print and no error.\
  Code: `Plan.swift` `clusters()`, `printDistance()`.
- **GRP-2** tripcull treats two photos as a close pair when their capture times are at most `--window` seconds apart, and their feature-print distance is under `--distance`. If Vision cannot compute the distance, the pair is not close.\
  Code: `Plan.swift` `clusters()`, `printDistance()`.
- **GRP-3** tripcull builds each duplicate group so that every pair of its photos is a close pair. A duplicate group has no upper size limit.\
  Code: `Plan.swift` `clusters()`.
- **GRP-4** tripcull builds the duplicate groups in 3 steps:
  1. Split the photos into sets that close pairs link, directly or through other photos.
  2. In each set, start with one group per photo.
  3. Merge the two groups whose farthest pair has the smallest distance. Repeat until no merge keeps every pair close.

  Code: `Plan.swift` `clusters()`.
- **GRP-5** tripcull never flags a photo with an error, and never flags a photo for its aesthetics score or utility flag. It flags the other photos as follows:
  - "Looks blurry." when the blur score is under `--blur`.
  - "Mostly black: too dark." when `dark` is over 0.60.
  - "Mostly white: blown out." when `bright` is over 0.30.

  Code: `Plan.swift` `flags()`.
- **GRP-6** For each flagged photo that is in no duplicate group, tripcull makes a single-photo group, also when the photo has no capture time. Its suggestion is Delete. Its reason is the photo's flag texts, joined by a space.\
  Code: `Plan.swift` `makeGroups()`.
- **GRP-7** tripcull shows no flag texts for photos in a duplicate group. The reasons there come from the judge.\
  Code: `Plan.swift` `makeGroups()`.
- **GRP-8** tripcull starts every photo in every group with the mark Keep.\
  Code: `Plan.swift` `ReviewGroup.init`.
- **GRP-9** tripcull orders the groups by the capture time of each group's first photo. Groups without a capture time come last. In a duplicate group, the photos are in capture-time order. Photos and groups with the same capture time, or without one, are in path order. So the groups and their order do not depend on the order in which tripcull read the photos.\
  Code: `Plan.swift` `earlier()`, `makeGroups()`, `clusters()`.

### Gemini judge and local pick (JDG-1 to JDG-19)

- **JDG-1** With `--judge local`, tripcull makes no agy call. It uses the local pick (JDG-14) for every duplicate group.\
  Code: `Model.swift` `AppModel.open()`; `Plan.swift` `makeGroups()`.
- **JDG-2** With `--judge gemini`, tripcull looks for agy and calls it only when there is at least one duplicate group.\
  Code: `Gemini.swift` `GeminiJudge.judge()`.
- **JDG-3** tripcull looks for `agy` once per scan. It takes a regular file that it may execute, or a symbolic link to one. A folder named `agy` does not count. It skips `PATH` entries that do not start with `/`. It searches in this order:
  1. The `PATH` that `$SHELL -lc 'echo $PATH'` prints on its last line. The shell is `/bin/zsh` if `SHELL` is not set. If the shell still runs after 5 s, tripcull sends it `SIGTERM`.
  2. tripcull's own `PATH`.
  3. `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin`.

  Code: `Gemini.swift` `GeminiJudge.findAgy()`, `firstAgy()`.
- **JDG-4** If tripcull finds no agy, it makes no call and uses the local pick for every duplicate group. It shows the notice "Gemini isn’t available, so tripcull made its own picks. Check them before you move anything to the Trash."\
  Code: `Gemini.swift` `GeminiJudge.judge()`.
- **JDG-5** tripcull sends the duplicate groups in time order, in batches of up to 6 groups. It makes one agy call per batch, with no retry. At most 4 calls run at the same time.\
  Code: `Gemini.swift` `GeminiJudge.judge()`.
- **JDG-6** For each group in a batch, tripcull draws a contact sheet `G<n>.jpg` in the call folder. `n` is the group's place in the batch, 1 to 6. The sheet shows the photos of the group upright, in group order, up to 3 per row, in one 512×512 px cell per photo. Each cell shows the photo's number in the group, from 1.\
  Code: `Gemini.swift` `writeSheetImage()`.
- **JDG-7** If tripcull cannot draw or save a sheet of a batch, for example because a thumbnail is missing, it makes no agy call for that batch. Those groups get the local pick.\
  Code: `Gemini.swift` `GeminiJudge.ask()`, `writeSheetImage()`; `Analyze.swift` `writeJPEG()`.
- **JDG-8** tripcull's prompt says that each image is one group of look-alike photos. It does not name a time span. It asks Gemini to keep only the one best photo when the photos show the same moment. It asks Gemini to keep every photo when any person's expression, eyes, gaze or pose differs. It asks for `group`, `keep` (best first), `reject` and `reasons` (for every photo, one item with `photo` and `reason`). It ends with one line per sheet: `G<n>: <sheet path>, photos 1 to <count>`. The full text is in `ask()`.\
  Code: `Gemini.swift` `GeminiJudge.ask()`.
- **JDG-9** tripcull runs agy with the arguments `--print <prompt> --model <model> --output-format json --json-schema <schema> --print-timeout 120s --sandbox --disable-slash-commands`. The working folder is the call folder. The environment holds only `HOME`, `USER`, `LOGNAME`, `SHELL`, `TMPDIR` and `LANG` from tripcull's own environment, where they are set, and `PATH` set to the folders of JDG-3. tripcull writes agy's stdout to `reply.json` and agy's stderr to `stderr.txt`, both in the call folder.\
  Code: `Gemini.swift` `GeminiJudge.ask()`.
- **JDG-10** tripcull sends `SIGTERM` to an agy call that still runs after 180 s, and `SIGKILL` after 190 s.\
  Code: `Gemini.swift` `GeminiJudge.ask()`.
- **JDG-11** After an agy call ends, tripcull reads `reply.json` if it is under 1,000,000 bytes. It reads the reply whatever agy's exit status is. From the reply, it reads `status`, `error`, `finished_reason` and the items of `structured_output.groups`. It checks each item on its own (JDG-12). So a bad item does not remove the verdicts of the other groups. This also holds for the reply after a timeout, if that reply is complete JSON. tripcull reads nothing from a reply that is not complete JSON. The JSON schema in `ask()` asks agy for the item shape of JDG-12 and JDG-13.\
  Code: `Gemini.swift` `GeminiJudge.ask()`, `parseReply()`.
- **JDG-12** tripcull accepts an item as the verdict of one group only when all these hold. Else, that group gets the local pick.
  - Its `group` is a whole number, is a group number of the batch, and appears in one item only.
  - `keep` and `reject` are lists of whole numbers.
  - `keep` and `reject` together hold every photo number of the group exactly once.
  - `keep` holds exactly one photo, or all photos of the group.

  A JSON `true` or `false` is not a whole number.\
  Code: `Gemini.swift` `parseReply()`, `whole()`.
- **JDG-13** For a verdict, tripcull suggests Keep for each photo in `keep`, and Delete for the others. It does not use the order of `keep`. `reasons` is a list of items, each with `photo` (a photo number) and `reason` (a text). Under each photo, tripcull shows the first text that `reasons` holds for that photo number. If `reasons` holds no text for a photo, tripcull shows "Gemini: keep" or "Gemini: delete". If a judge returns fewer verdicts than groups, the other groups get the local pick.\
  Code: `Gemini.swift` `parseReply()`; `Plan.swift` `makeGroups()`.
- **JDG-14** In the local pick, tripcull keeps exactly one photo of a duplicate group:
  1. Take the photos without flags. If every photo has a flag, take all photos.
  2. Find the highest aesthetics score among them.
  3. Of the photos within 0.05 of that score, keep the one with the highest blur score. A photo without a blur score counts as 0.

  Code: `Plan.swift` `localPick()`.
- **JDG-15** For a local pick, tripcull shows "Scored best of these photos." under the kept photo. Under each other photo, it shows "Looks the same as photo <K>, which scored better.", where K is the kept photo's number in the group.\
  Code: `Plan.swift` `makeGroups()`.
- **JDG-16** If Gemini gave no verdict at all, tripcull shows the notice "Gemini didn’t answer, so tripcull made its own picks. Check them before you move anything to the Trash." If Gemini gave verdicts for only some groups, the notice is "Gemini answered <got> of <total> groups. tripcull made its own picks for the rest." A timeout, a quota error and a sign-in error give these notices too. JDG-18 has its own notice.\
  Code: `Gemini.swift` `GeminiJudge.judge()`.
- **JDG-17** While agy calls run, tripcull shows the status "Asking Gemini about <N> groups…" ("1 group" for one). The progress bar moves forward with time and with each call that ends. It never moves back.\
  Code: `Gemini.swift` `GeminiJudge.judge()`; `Model.swift` `AppModel.work()`.
- **JDG-18** agy 1.6.0 answers an unknown `--model` with exit status 1. Its reply has the `status` `ERROR` and an `error` that starts with `invalid model selection`. When tripcull reads this reply from a call with exit status 1, it starts no new agy call in this scan. The calls that already run end normally. The groups without a verdict get the local pick. The notice is "Gemini model <ID> is not available. Run `agy models` to see the models, then use --model ID." No other failure stops the other batches. A timeout (exit status 3) never stops them. Not checked: a model that agy knows but the account cannot use.\
  Code: `Gemini.swift` `GeminiJudge.ask()`, `judge()`, `Reply.unknownModel`.
- **JDG-19** When an agy call exits with a non-zero status, or its reply `status` is not `SUCCESS`, tripcull prints `agy failed: exit <exit status>, status <status>, finished_reason <reason>` to stderr. Then it prints the last 4 KB of agy's stderr. It prints nothing for a call that Stop ended.\
  Code: `Gemini.swift` `GeminiJudge.ask()`, `tail()`.

### Review window and keys (REV-1 to REV-25)

- **REV-1** tripcull has one window. Its title is the folder name, or "tripcull" before a folder is open. Its content is at least 900×600 points. Its default size is min(1800, screen width) × min(1200, screen height) points of the visible screen.\
  Code: `App.swift` `TripcullApp`; `Views.swift` `RootView`.
- **REV-2** At launch, tripcull shows a Dock icon, comes to the front and shows the window. It does this also when it starts from Terminal or with a folder. Closing the window quits tripcull.\
  Code: `App.swift` `TripcullApp`, `AppDelegate`.
- **REV-3** On the welcome screen, tripcull shows "Choose a Trip Folder", the text "tripcull finds duplicate and blurry photos, and you pick which ones to keep. You can also drop a folder here." and a "Choose Folder…" button. Return presses the button.\
  Code: `Views.swift` `RootView.content`.
- **REV-4** tripcull opens a folder from each of these:
  - The "Choose Folder…" and "Choose Another Folder…" buttons, and File > "Open Folder…" (⌘O). They open a panel that accepts only folders, with the button "Choose" and the message "Choose the folder with the trip photos."
  - A folder dropped on the window or on the Dock icon, or opened with "Open With" in Finder. tripcull uses only the first item. Not checked: the Dock icon and "Open With".
  - The folder argument (CLI-1).

  Code: `Model.swift` `AppModel.chooseFolder()`, `open()`; `Views.swift` `RootView`; `App.swift` `AppDelegate.application(_:open:)`.
- **REV-5** While a scan runs, tripcull disables "Open Folder…" and refuses drops on the window. It ignores every item from the Dock icon or "Open With", also an item that is not a folder: it shows no error for it.\
  Code: `Model.swift` `AppModel.open()`; `App.swift` `TripcullApp`; `Views.swift` `RootView`.
- **REV-6** During review, tripcull opens a new folder without asking. It drops the groups, the marks, the notice, the Quick Look panel and the Trash alert of the last folder.\
  Code: `Model.swift` `AppModel.open()`, `reset()`.
- **REV-7** On the working screen, tripcull shows a progress bar, a status line and a "Stop" button. Esc presses the button. The status line reads "Looking for photos…", then "Checking <N> photos…" ("1 photo" for one; N is the count of selected files), then the JDG-17 status.\
  Code: `Views.swift` `RootView.content`; `Model.swift` `AppModel.open()`, `work()`.
- **REV-8** When the user presses Stop, tripcull returns to the welcome screen at once. It clears the folder and all that REV-6 lists. It then starts no new measure, no search for agy, no new contact sheet and no new agy call. It sends `SIGTERM` to running agy calls. For the stopped scan, tripcull never shows results and prints no summary line. It prints no `agy call:` line for a call that did not start, or that Stop ended. A call that ran to its end before Stop keeps its line (RPT-5). After Stop, tripcull starts no report file (RPT-1).\
  Code: `Model.swift` `AppModel.stop()`, `work()`; `Analyze.swift` `analyzeAll()`; `Gemini.swift` `GeminiJudge.cancel()`, `judge()`, `ask()`.
- **REV-9** If the scan selects no file, tripcull shows "No Photos Found" and a "Choose Another Folder…" button. The text is "This folder has no HEIC or JPEG photos.", then the notice if there is one.\
  Code: `Views.swift` `RootView.content`.
- **REV-10** If the scan selects files but makes no group, tripcull shows "No Duplicates Found" and a "Choose Another Folder…" button. Without a notice, the text is "Every photo in this folder looks fine. Nothing needs to be deleted." With a notice, the text is "Nothing needs to be deleted.", then the notice.\
  Code: `Views.swift` `RootView.content`.
- **REV-11** On the review screen, tripcull lists the groups in a sidebar, at least 200 and ideally 240 points wide. Each row shows the group's first photo at 40×40 points and "Group <n>". Under that, a duplicate group's row shows "<N> photos · " and a count. The count is "<X> to delete" if X > 0 photos are marked Delete. Else it is "<Y> suggested to delete" if Y > 0 photos have the suggestion Delete. Else it is "none to delete". A single-photo group's row shows its reason.\
  Code: `Views.swift` `ReviewSplitView`, `GroupRow`.
- **REV-12** Above the photos, tripcull shows "Group <n> of <total>" and a help line. The help line starts with "Similar photos. Gemini suggested which to delete. " for a Gemini verdict, or "Similar photos. tripcull suggested which to delete. " for a local pick. For a single-photo group, it starts with "This photo may be blurry, too dark or too bright. ". The help line ends with "Click a photo or press Return to switch between Keep and Delete. Double-click or press Space to see it bigger."\
  Code: `Views.swift` `ReviewSplitView.detail()`, `kind()`.
- **REV-13** tripcull shows the photos of the group side by side, each up to 1600 px on its long side, with the EXIF orientation applied. Under each photo, it shows "Keep" or "Delete", then "Suggested: Delete" in orange if the suggestion is Delete, then the reason in up to 3 lines. A photo marked Delete shows at 40% opacity with a trash badge. A photo marked Keep shows a check badge. The highlighted photo has a 4-point border. The tooltip of a photo is its relative path. tripcull loads each photo in the background and shows a spinner until the photo is ready. If a photo cannot be loaded, tripcull shows "Can’t show this photo" in its place, with the border if it is highlighted. A photo that loads late never shows in the place of another photo.\
  Code: `Views.swift` `PhotoCell`, `ImageLoader`; `Model.swift` `AppModel.load()`, `key()`.
- **REV-14** On the review screen with groups, tripcull shows the subtitle "<N> groups · <M> photos to delete" ("1 group", "1 photo" for one). M counts the photos marked Delete.\
  Code: `Views.swift` `RootView.subtitle`.
- **REV-15** When the scan ends, tripcull opens the first group. When a group opens, the highlight goes to the first photo with the suggestion Delete, or to the first photo if there is none.\
  Code: `Model.swift` `AppModel.open()`, `selection`; `Plan.swift` `ReviewGroup.firstSuggestion`.
- **REV-16** When the user clicks a photo once, tripcull switches its mark between Keep and Delete, and moves the highlight to it. A double-click opens Quick Look and leaves the mark as it was. For this, tripcull switches the mark back only if the first click of the double-click switched it. tripcull forgets a click when another group opens, and at Open and Stop. A double-click never switches a mark by itself. Not checked: the event order of a real double-click.\
  Code: `Model.swift` `AppModel.click()`, `doubleClick()`; `Views.swift` `PhotoCell`.
- **REV-17** tripcull switches the last Keep photo of a duplicate group to Delete like any other photo. So the user can mark every photo of a group Delete. For such a duplicate group, TRS-1 adds a line to the alert, and the TRS-4 check does not apply.\
  Code: `Model.swift` `AppModel.toggle()`.
- **REV-18** On the review screen with groups, tripcull handles these keys in the whole window:
  - ↑ and ↓ open the previous and the next group. They stop at the first and the last group.
  - ← and → move the highlight to the previous and the next photo. They stop at the first and the last photo.
  - Return and keypad Enter switch the mark of the highlighted photo.
  - Space opens Quick Look on the highlighted photo.

  Code: `Model.swift` `AppModel.handle()`, `go()`, `pick()`.
- **REV-19** tripcull does not handle a key when ⌘, ⌥ or ⌃ is down. It also does not handle a key for a panel, such as Quick Look or the Open panel, or for a window with a sheet. Not checked: that the Trash alert is such a sheet.\
  Code: `Model.swift` `AppModel.handle()`.
- **REV-20** tripcull's File menu has "Open Folder…" (⌘O) in place of New, disabled while a scan runs. It also has "Quick Look" (⌘Y), enabled only on the review screen with a current group. It also has "Move to Trash" (⌘⌫), enabled only on the review screen with at least one photo marked Delete.\
  Code: `App.swift` `TripcullApp.commands`.
- **REV-21** On the review screen, tripcull shows a toolbar with "Previous Group" (disabled on the first group) and "Next Group" (disabled on the last group). It also has "Move <M> to Trash", disabled when no photo is marked Delete, with the tooltip "Move the photos marked Delete to the Trash (⌘⌫)". M is the count of REV-14.\
  Code: `Views.swift` `ReviewSplitView`; `Plan.swift` `ReviewGroup.marked`.
- **REV-22** tripcull's Quick Look shows the photo file from the folder, and can step through the photos of the current group. A step in Quick Look also moves the highlight. Not checked: that Quick Look reports the step.\
  Code: `Views.swift` `RootView`; `Model.swift` `AppModel.quickLook()`, `groupURLs`.
- **REV-23** tripcull gives each photo a context menu with "Mark as Delete" (or "Mark as Keep"), "Quick Look" and "Show in Finder". "Show in Finder" selects the file in a Finder window.\
  Code: `Views.swift` `PhotoCell`; `Model.swift` `AppModel.showInFinder()`.
- **REV-24** For VoiceOver, tripcull labels each photo "Photo <i> of <n>, <Keep or Delete>", then ", suggested to delete" if the suggestion is Delete, then ". ", then "Gemini: " for a Gemini verdict, then the reason. The photo acts as a button that switches the mark, and has a "Quick Look" action.\
  Code: `Views.swift` `PhotoCell`.
- **REV-25** After the Trash step, tripcull shows "Moved <N> Photos to the Trash" ("Photo" for one). If nothing was skipped, the text is "You can put them back from the Trash in Finder." Else the text is the TRS-3 line if there is one, then "Skipped <K> photos:" ("1 photo" for one), then one skip line per skipped photo. The buttons are "Choose Another Folder…" and "Quit". Return presses "Quit".\
  Code: `Views.swift` `ResultView`; `Model.swift` `AppModel.trash()`.

### Trash and safety checks (TRS-1 to TRS-6)

- **TRS-1** When the user clicks "Move <M> to Trash" or presses ⌘⌫, tripcull shows the alert "Move <M> photos to the Trash?" ("1 photo" for one). Its text is "You can put them back from the Trash in Finder." When G > 0 duplicate groups have every photo marked Delete, one line comes before it: "This moves every photo of <G> groups." ("1 group" for one). Single-photo groups do not count in G. The buttons are "Move to Trash", which Return presses, and "Cancel", which Esc presses. Only "Move to Trash" moves files.\
  Code: `Views.swift` `ReviewSplitView`; `Model.swift` `AppModel.trashText`; `App.swift` `TripcullApp.commands`.
- **TRS-2** tripcull moves only photos marked Delete, one at a time, with `FileManager.trashItem`. It never deletes a photo outright. Before each move, it runs the checks of TRS-3, TRS-4 and TRS-5 again, because the folder and the files can change while the moves run. Not checked: that Finder's Put Back restores the photos.\
  Code: `Model.swift` `AppModel.trash()`; `Plan.swift` `ReviewGroup.marked`.
- **TRS-3** Before each move, tripcull checks the folder path. It must still be a folder, not a symbolic link, with the same device and inode as at open. If the check fails, tripcull moves nothing more. It adds the line "tripcull stopped: the folder <name> changed after tripcull checked it." It skips each marked photo that it did not move yet with "<path>: the folder changed".\
  Code: `Model.swift` `AppModel.trash()`, `sameFolder()`.
- **TRS-4** Before each move in a duplicate group that has a photo marked Keep, tripcull checks that at least one Keep photo of the group passes the TRS-5 check. If none passes, tripcull skips the photo with "<path>: the photo to keep from its group is gone or changed". The moves in the other groups go on. So this check never skips a photo of a duplicate group in which the user marked every photo Delete (REV-17).\
  Code: `Model.swift` `AppModel.trash()`.
- **TRS-5** tripcull moves a photo only if all these hold. Else, it skips the photo with "<path>: changed or moved after tripcull checked it".
  - Its relative path does not start with `/`, and has no empty, `.` or `..` part.
  - tripcull can read every part of the path under the folder. Each part but the last is a folder, and the last part is a regular file. So no part is a symbolic link.
  - Its device, inode, size and modification time match MEA-3.
  - ImageIO still reads it as HEIC or JPEG.

  Code: `Model.swift` `AppModel.unchanged()`, `trash()`, `insideFolder()`.
- **TRS-6** If the move itself fails, tripcull skips the photo with "<path>: <system error text>". It goes on with the next photo.\
  Code: `Model.swift` `AppModel.trash()`.

### Report files and console output (RPT-1 to RPT-5)

- **RPT-1** With `--report DIR`, tripcull creates `DIR` and any missing parent folders. After grouping, it writes `report.csv` and `pairs.csv` there, and replaces files with the same names. If a write fails, tripcull prints `tripcull: could not write the report: <system error text>` to stderr and goes on. tripcull checks for Stop right before it writes each file. So after Stop, it starts no report file (REV-8).\
  Code: `Model.swift` `AppModel.work()`; `Report.swift` `writeReport()`, `writePairs()`.
- **RPT-2** tripcull writes `report.csv` with the header `file,date,aesthetics,utility,blur,dark,bright,group,suggested,reason`. It writes one row per selected file, in relative-path order:
  - `date`: the capture time as `yyyy-MM-dd HH:mm:ss.SS` wall-clock time, or empty. The format does not depend on the Mac's language or calendar.
  - `aesthetics`, `dark` and `bright`: 3 decimals. `utility`: `true` or `false`. `blur`: 1 decimal, or empty.
  - `group`: the group number in the window, or empty.
  - `suggested`: `keep` or `delete` from the judge, not the user's mark, or empty for a photo in no group.
  - `reason`: the reason in the window, else the error, else empty.

  Code: `Report.swift` `writeReport()`.
- **RPT-3** tripcull writes `pairs.csv` with the header `a,b,seconds,distance`. It writes one row per pair of photos that both have a capture time and a feature print, and are at most `--window` seconds apart. The rows are in capture-time order, then path order. `seconds` has 1 decimal. `distance` has 3 decimals, or is `inf` when Vision cannot compute it. Unlike GRP-1, the pairs include photos with an error that have a feature print.\
  Code: `Report.swift` `writePairs()`.
- **RPT-4** tripcull puts every data cell of both files in double quotes, and doubles any double quote in a cell. The header rows have no quotes. If a cell starts with `=`, `+`, `-`, `@`, a tab or a carriage return and is not a number, tripcull puts `'` before it, so that a spreadsheet app does not run it as a formula.\
  Code: `Report.swift` `csvRow()`.
- **RPT-5** tripcull prints these lines to stdout:
  - For each agy call that ran to its end: `agy call: <groups> groups, <seconds> s, <verdicts> answered`.
  - After grouping: `<photos> photos, <groups> groups, <calls> agy calls, <unreadable> unreadable`. Here `<groups>` counts all groups, and `<calls>` counts the same agy calls.
  - After the Trash step, also when a check stopped it: `moved <N> photos to the Trash`, then the TRS-3 line if there is one, then one `skipped <skip line>` per skip.

  Code: `Gemini.swift` `GeminiJudge.judge()`; `Model.swift` `AppModel.work()`, `trash()`.

### Errors and notices (ERR-1 to ERR-4)

- **ERR-1** If the item to open is not a file URL, such as a web link, or its path is not an existing folder, tripcull shows the alert "Can’t Open This" with an OK button. Its text is "“<name>” is not a folder. Choose the folder that holds the trip photos." tripcull changes nothing else. REV-5 has the one exception.\
  Code: `Model.swift` `AppModel.open()`; `Views.swift` `RootView`.
- **ERR-2** tripcull counts the photos with an error (MEA-2) as unreadable. It never groups or flags them. So it never shows them for review, and never moves them.\
  Code: `Plan.swift` `clusters()`, `flags()`; `Model.swift` `AppModel.work()`.
- **ERR-3** tripcull builds the notice from up to 3 sentences, joined by a space:
  1. The judge's message (JDG-4, JDG-16, JDG-18).
  2. "<N> photos could not be read and were left alone." ("1 photo … was" for one).
  3. "<N> items could not be read." ("1 item" for one), for the items of SEL-7.

  tripcull shows the notice with a warning symbol under the photos of every group. On the screens of REV-9 and REV-10, the notice is part of the text.\
  Code: `Model.swift` `AppModel.work()`; `Views.swift` `ReviewSplitView.detail()`, `RootView.content`.
- **ERR-4** If tripcull cannot list the folder (SEL-7), it returns to the welcome screen. It shows the alert "Can’t Open This" with the text "tripcull can’t read the folder “<name>”. Check that you have permission to open it."\
  Code: `Model.swift` `AppModel.open()`, `work()`; `Views.swift` `RootView`.

### Privacy and temp files (PRV-1 to PRV-6)

- **PRV-1** tripcull's own code makes no network connection, so data leaves the Mac only through agy. Not checked: that Vision, ImageIO and Quick Look stay on the Mac.\
  Code: no network API in `Sources/tripcull`.
- **PRV-2** tripcull gives agy only the prompt, the call folder with the contact sheets of one batch, and the short environment of JDG-9, so that agy gets no API keys or tokens from the shell. The arguments and the prompt name no other folder. Not checked: that `--sandbox` keeps agy from reading files outside the call folder.\
  Code: `Gemini.swift` `GeminiJudge.ask()`.
- **PRV-3** tripcull puts no photo file name and no path in the folder into the prompt. The prompt names each contact sheet by its full temp path.\
  Code: `Gemini.swift` `GeminiJudge.ask()`.
- **PRV-4** tripcull draws each contact sheet as a new image, so the sheet holds none of the photos' metadata, such as location, capture time or camera.\
  Code: `Gemini.swift` `writeSheetImage()`; `Analyze.swift` `writeJPEG()`.
- **PRV-5** tripcull writes temp files only in the user's temp folder (`FileManager.temporaryDirectory`), and removes them:
  - The thumbnails folder `tripcull-thumbs-<UUID>/`, with one `<relative path>.jpg` per photo, only with the judge `gemini` (MEA-9): removed when the scan work ends, also after Stop.
  - The call folder `tripcull-<UUID>/`, with `G<n>.jpg`, `reply.json` and `stderr.txt`: removed after each agy call.
  - The file `tripcull-path-<UUID>`, with the shell output of JDG-3: removed after the agy search.

  Code: `Model.swift` `AppModel.work()`; `Gemini.swift` `GeminiJudge.ask()`, `findAgy()`.
- **PRV-6** When tripcull quits during a scan, it stops the scan as in REV-8, so it sends `SIGTERM` to running agy calls. The temp files of that scan can stay. If tripcull crashes, it sends no signal, and the temp files stay. Not checked: a quit and a crash during a scan.\
  Code: `App.swift` `AppDelegate.applicationWillTerminate(_:)`; `Model.swift` `AppModel.stop()`.

### Build and app bundle (BLD-1 to BLD-3)

- **BLD-1** `swift build` builds one executable target, `tripcull`, for macOS 15 or later. `swift test` builds and runs the test target `tripcullTests`, which imports the executable target. The package uses Swift tools 6.0 in the Swift 5 language mode, and has no dependencies. If the Command Line Tools folder with the Swift Testing plugins exists, the test target passes one compiler flag. `Package.swift` explains the flag. Not checked: a build with Xcode.\
  Code: `Package.swift`.
- **BLD-2** `scripts/make-app.sh` builds a release binary and makes `.build/tripcull.app`. Its `Info.plist` sets `LSMinimumSystemVersion` to 15.0, and declares folders (`public.folder`, role Viewer, rank None) as a document type. The script signs the app ad hoc. The binary holds code only for the chip type of the Mac that builds it. On Apple silicon, the binary is arm64 only, so the app does not run on an Intel Mac. Not checked: a build on an Intel Mac.\
  Code: `scripts/make-app.sh`.
- **BLD-3** `scripts/make-app.sh` makes the app icon `AppIcon.icns` from the drawing of `scripts/icon.swift`: a white photo-stack symbol on a blue rounded square.\
  Code: `scripts/make-app.sh`, `scripts/icon.swift`.

## Known gaps

Round 1 (2026-12-18) closed the gaps G1 to G8 and G11. These gaps stay open. This spec does not fix them.

| ID | Where | Gap |
|---|---|---|
| G9 | TRS-3, TRS-5; `Model.swift` `AppModel.trash()` | tripcull checks the folder and the photo, then moves the photo by its path. If another program puts a different file at that path between the check and the move, tripcull moves that file. Closing this gap needs a move that names the file by more than its path. |
| G10 | MEA-3, TRS-5; `Analyze.swift` `identity()` | tripcull tells a changed file by its device, inode, size and modification time. A change that keeps all four passes the TRS-5 check. |

## Verification

How to check:

- Unit test: a test in `Tests/tripcullTests`. Its name starts with the list of the requirement IDs that it covers. `swift test` runs all tests. The tests work in temp folders with generated images, never in a real photo folder.
- Fake agy: a unit test in `GeminiTests.swift` that gives `GeminiJudge` a script in place of agy. The script records its arguments and prints a reply that the test sets.
- Fake mover: a unit test in `ModelTests.swift` that passes its own move function to `AppModel.trash(move:)`. No test calls `trash()` without it, so no test touches the real Trash.
- Binary run: run the command, then check the exit status, stdout and stderr. For tripcull, use only arguments that make it exit before it opens a window.
- Render: run `tripcull <test folder> --test-render DIR --judge local`, then check the PNG files (CLI-8 to CLI-10).
- Live agy run: run the render without `--judge local`. This sends contact sheets to Gemini and uses the Gemini quota.
- Manual: a person uses the window. Use a throwaway copy of a folder for every check that reaches TRS-2, because it moves files to the real Trash.
- Read the code: no test and no run covers this part.

| ID | How to check | Note |
|---|---|---|
| CLI-1 | Unit test, render | `parseOptions()`; the `group-<n>` images show the groups of the folder. |
| CLI-2 | Unit test, binary run | `--help` |
| CLI-3 | Unit test, binary run | `--judge x` |
| CLI-4 | Unit test, fake agy | `Options().model` and the usage text; the fake agy records `--model`. |
| CLI-5 | Unit test | `Settings()` |
| CLI-6 | Unit test, binary run | `--model` with no value; `--blur nan` |
| CLI-7 | Unit test | `--x`; `a b`; `-psn_0_1 a` |
| CLI-8 | Render | |
| CLI-9 | Render | Run it with and without a folder. Not checked: a folder without a group. |
| CLI-10 | Render | |
| SEL-1 | Unit test | `scan()` on a temp folder |
| SEL-2 | Unit test | `scan()` |
| SEL-3 | Unit test | `scan()`, with a hidden file, a hidden folder and an app package |
| SEL-4 | Unit test | `scan()`, with a link to a file and a link to a folder |
| SEL-5 | Unit test | `scan()` |
| SEL-6 | Unit test | `AppModel.open()` on a link to a folder, then read `folder`. |
| SEL-7 | Unit test | `scan()` and `AppModel.work()` on folders without read permission |
| MEA-1 | Unit test, read the code | The progress callback runs once per photo. The limit of 8: read the code. |
| MEA-2 | Unit test, read the code | `analyze()` on a text file named `.jpg`, a PNG file named `.heic` and a missing file. The errors `cannot decode` and `vision`: read the code. |
| MEA-3 | Unit test | `identity()` |
| MEA-4 | Unit test | `captureDate()` with property dictionaries |
| MEA-5 | Unit test, read the code | `analyze()`, then read the size of the thumbnail file. The EXIF orientation: read the code. |
| MEA-6 | Unit test | `pixelStats()` on generated images |
| MEA-7 | Unit test | `pixelStats()` on sharp, flat, striped and 63 px images |
| MEA-8 | Unit test, read the code | `analyze()` on a generated image gives a feature print and no error. The utility flag: read the code. |
| MEA-9 | Unit test, read the code | `analyze()` with and without a thumbnails folder. The quality 0.75: read the code. |
| GRP-1 | Unit test | `clusters()` with a distance function of the test |
| GRP-2 | Unit test | `clusters()` at the limits of `--window` and `--distance` |
| GRP-3 | Unit test | `clusters()` |
| GRP-4 | Unit test | `clusters()` on a chain A-B-C where A and C are not close |
| GRP-5 | Unit test | `flags()` |
| GRP-6 | Unit test | `makeGroups()` with `judge: nil` |
| GRP-7 | Unit test | `makeGroups()` |
| GRP-8 | Unit test | `makeGroups()` |
| GRP-9 | Unit test | `clusters()` and `makeGroups()` on shuffled photos with equal capture times |
| JDG-1 | Unit test | `makeGroups()` with `judge: nil` |
| JDG-2 | Fake agy | `judge([])` records no call. |
| JDG-3 | Unit test, live agy run, read the code | `firstAgy()` with a folder named `agy`, a file that may not run, and links. The live run finds agy. The shell and the order of the `PATH` sources: read the code. |
| JDG-4 | Manual | Needs a Mac without agy in the JDG-3 folders. |
| JDG-5 | Fake agy | 7 groups give 2 calls. The limit of 4 calls: the JDG-18 test sees at most 4 calls. |
| JDG-6 | Unit test, read the code | `writeSheetImage()` with 4 photos gives 3 × 512 by 2 × 512 px. The numbers on the sheet: read the code. |
| JDG-7 | Unit test, fake agy | A sheet path that cannot be written; a missing thumbnail records no call. |
| JDG-8 | Fake agy, read the code | The fake agy records the prompt. The test checks the sheet lines. |
| JDG-9 | Fake agy, live agy run | The fake agy records the arguments and the working folder. The test reads the schema argument as JSON. The live run shows that agy 1.6.0 accepts them. |
| JDG-10 | Manual | Not tested: a test needs 190 s. |
| JDG-11 | Unit test, fake agy | `parseReply()`; the fake agy exits with status 3, and its reply has one group that passes and one that does not. The size limit: read the code. |
| JDG-12 | Unit test | `parseReply()`, one reply per rule. Also `true` as a number, the smallest and the largest whole number as a group, and 80,000 items for one group. |
| JDG-13 | Unit test, live agy run | `parseReply()`; `makeGroups()` with a judge of the test. Live run: count the reasons in `report.csv` that are not "Gemini: keep" or "Gemini: delete". |
| JDG-14 | Unit test | `localPick()` |
| JDG-15 | Unit test | `makeGroups()` with `judge: nil` |
| JDG-16 | Fake agy | Read `problem` after `judge()`. |
| JDG-17 | Manual | |
| JDG-18 | Unit test, fake agy, live agy run | `parseReply()` on the reply of agy 1.6.0, and on replies with the same words in another place; the fake agy with exit status 1 and 3; a live run with `--model gemini-0-bad`. Not tested: how fast the stop comes after the reply. |
| JDG-19 | Unit test, live agy run | `tail()`; read stderr of a live run with `--model gemini-0-bad`. |
| REV-1 | Manual | |
| REV-2 | Manual | Start from Terminal and from Finder. |
| REV-3 | Render | `welcome` |
| REV-4 | Manual | |
| REV-5 | Unit test, manual | `open()` during a scan shows no error. The menu and the drop: manual. |
| REV-6 | Unit test | `open()` after a review |
| REV-7 | Unit test, render | `work()` reports "Checking 1 photo…". `progress` shows sample data only. |
| REV-8 | Unit test, fake agy, manual | `stop()`; `work()` stopped from its progress callback; the report writers in a cancelled task; a judge stopped before a call, and during a call. The Stop button: manual. |
| REV-9 | Render | `no-photos` |
| REV-10 | Render | `empty` |
| REV-11 | Render | `group-<n>` |
| REV-12 | Render | `group-<n>` |
| REV-13 | Unit test, render, manual | `AppModel.load()`; `group-<n>`. The spinner, "Can’t show this photo" and a photo that loads late: manual. |
| REV-14 | Render | `group-<n>` |
| REV-15 | Unit test, render | `ReviewGroup.firstSuggestion`; `group-<n>` |
| REV-16 | Unit test, manual | `click()` and `doubleClick()`, also in another group, and after Open and Stop. A real double-click: manual. |
| REV-17 | Unit test | `toggle()` and `click()` mark every photo of a duplicate group Delete, and the photo of a single-photo group. |
| REV-18 | Unit test, manual | `go()` and `pick()`. The key presses: manual. |
| REV-19 | Manual | |
| REV-20 | Manual | |
| REV-21 | Manual | |
| REV-22 | Manual | |
| REV-23 | Manual | |
| REV-24 | Manual | Use VoiceOver. |
| REV-25 | Render, manual | `result` shows sample data only. |
| TRS-1 | Unit test, manual | `AppModel.trashText` with every photo marked Delete in 0, 1 and 2 duplicate groups, also with a single-photo group marked Delete. The alert itself, with its two lines: manual. |
| TRS-2 | Fake mover, manual | Only the marked photos reach the mover. The real `trashItem` and Put Back: manual, on a throwaway copy. |
| TRS-3 | Fake mover | Replace the folder before the first move, and after it. Put a link to the same folder at its path. |
| TRS-4 | Fake mover | Remove the Keep photo before the first move, and change it after it. Make the Keep photo a text file. Mark every photo of a group Delete: all its photos move, while a group whose Keep photo is gone moves none. In the group with every photo marked Delete, a changed photo is skipped with the TRS-5 text, and the others still move. |
| TRS-5 | Unit test, fake mover | `insideFolder()`; a changed photo, a text file with the identity that tripcull holds, and a folder part that became a symbolic link. |
| TRS-6 | Fake mover | The mover throws an error for one photo. |
| RPT-1 | Unit test, read the code | `work()` with `--report` options; `work()` stopped from its progress callback; the report writers in a cancelled task. The stderr line: read the code. |
| RPT-2 | Unit test | `writeReport()` |
| RPT-3 | Unit test, live agy run | `writePairs()` without feature prints. The rows: read `pairs.csv` of a run. |
| RPT-4 | Unit test | `csvRow()`, with formula cells and number cells |
| RPT-5 | Live agy run, read the code | Read stdout of a run. The Trash lines: read the code. |
| ERR-1 | Unit test | `open()` on a file and on a web URL |
| ERR-2 | Unit test | `flags()`, `clusters()` and `makeGroups()` with a photo that has an error |
| ERR-3 | Unit test | `work()` on a folder with an unreadable photo and an unreadable subfolder |
| ERR-4 | Unit test, manual | `work()` throws `UnreadableFolder`. The alert: manual. |
| PRV-1 | Read the code | Search `Sources/tripcull` for network APIs. |
| PRV-2 | Fake agy | The fake agy records the arguments, the working folder and the environment. |
| PRV-3 | Fake agy | The recorded prompt holds no photo name. |
| PRV-4 | Unit test | A sheet from a thumbnail with GPS data holds no GPS data. |
| PRV-5 | Fake agy, read the code | The call folder is gone after the call. The other temp files: read the code. |
| PRV-6 | Manual | Quit during a scan, then list the processes and the temp folder. |
| BLD-1 | Binary run | `swift build` and `swift test` |
| BLD-2 | Binary run | Run `scripts/make-app.sh`, then read `Info.plist`, and run `codesign -dv` and `lipo -archs` on the binary. |
| BLD-3 | Manual | |

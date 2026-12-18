# Glubby Photos

A native macOS app for sorting photos and videos in a folder. Find exact duplicates, compare similar shots side by side and choose which moments to keep. Analysis runs on your Mac using Apple frameworks. No account or cloud upload is required.

[User guide](Guide.md) · [Releases](https://github.com/pranavinfo/glubby-photos/releases) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)

![Glubby Photos showing the folder chooser and four library views](Docs/welcome.png)

## Install from source

Tested on Apple silicon with macOS 27.2.1 and Swift 6.4.2. Other configurations may work. The build uses Apple frameworks and has no third-party package dependencies.

1. Install Apple Command Line Tools with `xcode-select --install` if needed.
2. Quit any running copy of Glubby Photos.
3. Run these commands in Terminal.

```bash
git clone https://github.com/pranavinfo/glubby-photos.git
cd glubby-photos
./Source/build.sh install
open "$HOME/Applications/Glubby Photos.app"
```

The installer runs regression tests with disposable files, builds a locally signed app and copies it into your personal Applications folder. You can also run `./Source/build.sh` to build without installing.

**Version 1.2.1 is distributed as source.** A prebuilt download is pending Developer ID signing and notarization. To use the [source archive](https://github.com/pranavinfo/glubby-photos/releases/tag/v1.2.1), unzip it, open Terminal in the extracted folder and run `./Source/build.sh install`.

## First scan

Choose a folder containing a few **copies** of photos or videos to start. Glubby works directly on files, including those in subfolders. Keep a backup of important originals. For Apple Photos, export your files to a regular folder first.

| View | What you can do |
| --- | --- |
| Duplicates | Check byte-identical files. The oldest copy is protected in this view. |
| Irrelevant | Review media without detected people or event cues. The suggestions can miss people and important moments. |
| Review | Compare similar photos and see suggested picks for different combinations of people. |
| All | Browse the library and open Trash to restore or permanently delete files. |

**Keep** dismisses an item only from its current category. **Delete** moves it to the hidden `.GlubbyPhotos-Trash` folder in your library. Permanent deletion from Trash cannot be undone.

**Rename Files** numbers photos and videos separately, oldest first. Check the preview before applying. Changing extensions to .jpeg or .mp4 does not convert the contents and may affect other apps. Disable that option to keep original extensions.

## Keyboard shortcuts

Press **?** in the app to see all shortcuts. Use **Shift + arrows** for range selection, **Return** to preview, **Esc** to return or clear selection, and **⌘S** to rescan.

<img src="Docs/shortcuts.png" width="390" alt="Glubby Photos keyboard shortcuts">

[Full shortcut list](Guide.md#keyboard-shortcuts) · [Offline guide](Guide.html)

## Update a clone

Quit the app, then run these commands in the cloned repository.

```bash
git pull --ff-only
./Source/build.sh install
```

The catalog, local folder bookmarks and checkpoints are stored in `~/Library/Application Support/Glubby Photos`. Back up this folder along with your library. Keep the library root at its original path for catalog continuity.

## Development

Use feature branches and pull requests. Run `./Source/build.sh` before submitting changes. See the [acceptance checklist](Source/Requirements.md) for manual tests. GitHub Actions also builds and runs tests on macOS.

Local builds remember the checkout for **Help → Show Project in Finder**. Run `./Source/build.sh portable` in a clean clone to omit this local reference. The portable build still requires Developer ID signing and notarization before binary distribution.

For releases, update both version fields in `Source/Info.plist`, update the changelog, verify a clean clone and tag the tested commit. Keep private photos, local databases and credentials out of commits and issue reports.

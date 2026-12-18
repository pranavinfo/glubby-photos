# Glubby Photos

Open **Glubby Photos** in your personal Applications folder. Choose **Choose Folder** and select a folder containing photos or videos. Subfolders are included. Glubby works directly on those files, so keep a backup of important originals.

## Scan and resume

The progress bar shows discovery, analysis and grouping. Analysis counts cover items requiring work. Cached items and failures appear separately. If you quit during analysis, reopen the app with the folder or external drive available. The app checks the files again and reuses completed analysis. The current file may need another pass.

- **Scan Again** checks for additions, edits and removals. It reuses unchanged successful results and retries failures.
- **Choose Folder** starts a fresh analysis, even for the same folder. Saved choices, Trash and rename history belong to that folder.
- **Cancel** discards the unfinished scan and keeps the last completed view. If the window is empty, choose the folder again.
- The app skips hidden items, symbolic links and packages such as Apple Photos libraries. Export originals from Photos to a regular folder first. Keep the chosen root at the same path for catalog continuity.

## Review your library

Click anywhere on a thumbnail to toggle its selection. Double-click for a single preview. In Review or Duplicates, **Preview Group** opens two items side by side. The best pick or protected original stays on the left. Use the arrows to browse other items on the right, or **Swap sides** to change the reference. A single remaining photo opens on its own.

Each category remembers your place while you browse. When an item disappears, the gallery anchors to the next available item or a preceding item at the end.

- **Duplicates** checks file hashes and compares contents. The oldest copy is locked in this view. **Select All Duplicates** skips the originals.
- **Irrelevant** suggests files without detected people or event cues. Photos within 15 minutes of detected activity are also excluded. The app samples videos, so some moments can be missed.
- **Review** groups similar pictures and can recommend several picks when different people appear. It compares face crops within each group on your Mac and discards the comparisons. Uncertain matches favor the strongest overall shot. You can keep any photo regardless of the badge. Expression, eye, sharpness and lighting estimates can be wrong. Check small faces and fast movement before deleting.
- **Keep** clears selected items from just that category. **All** keeps them available. Galleries show newest first.
- The warning triangle indicates incomplete analysis. These files stay out of Irrelevant. Similarity may still work using thumbnails. Detection and playback depend on macOS codec and Vision support.

## Keyboard shortcuts

Press **?** or choose **Help → Keyboard Shortcuts** for the in-app list.

- **Arrow keys** move through the grid. **Shift + arrows** and **Shift + click** select a range. **⌘ click** toggles an item.
- **⌘A** selects eligible items. **Esc** clears selection or closes preview while keeping the selection.
- **Return** opens preview. **Space** opens or closes a photo preview and plays or pauses video.
- **Left and right** browse previews. **F** toggles full screen. **⌘I** shows file details.
- **⌘K** keeps selected items in review categories. **⌘Delete** requests confirmation to move them to Trash.
- **⌘S** scans again. **⌘O** chooses a folder. **⌘1–4** switch between Duplicates, Irrelevant, Review and All.

For video, move the pointer over the player to see playback controls. When a clip can’t load, try **Open in QuickTime Player**. A renamed extension alone cannot make a codec playable.

## Delete and restore

**Delete** moves originals into a hidden folder named `.GlubbyPhotos-Trash` under the selected folder. Open **All → Trash** to restore them or permanently delete them. Only permanent deletion frees space. If a restore path is occupied, move the conflicting file aside first. Keep the catalog and hidden folder together when backing up. Avoid managing overlapping parent and child folders as separate libraries.

## Rename

**Rename Files** affects all active media in the library. Set photo and video prefixes and starting numbers separately. Each sequence runs oldest first, retains zero padding and keeps each file in its original folder. Check the preview before applying changes.

**Changing extensions does not convert media.** A HEIC renamed to .jpeg still contains HEIC data and may fail in other apps. Turn off the extension option to retain the original extensions. Use **… → Undo Last Rename** to reverse a batch. Restore any trashed files in that batch first.

## Updates

Use **Help → Show Project in Finder** to find the editable project. **Relink Project** reconnects a moved source folder. To update, quit the app, open the repository in Terminal and run git pull --ff-only followed by ./Source/build.sh install. Your library is stored separately from the app.

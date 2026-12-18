# Photos & Videos Organizer

## 1. App overview

Build a native macOS desktop app that lets you select a folder, scans its contents including subfolders, and helps you organize your photos and videos.

Everything runs locally on your Mac. Your media stays private, with no cloud uploads or external AI services.

### Visual design

Use ChatGPT’s understated sidebar, generous whitespace and restrained typography as the visual reference. Keep the photos and videos the most prominent elements on screen.

- **Layout** — Use a softly tinted, collapsible sidebar about 220 pt wide and a white main canvas in light mode. Align the view title, scan progress and thumbnail grid to a shared left edge. Use 32 pt content margins at standard widths, reducing to 16 pt in compact windows.
- **Navigation** — Pair simple SF Symbols with left-aligned labels and quiet, right-aligned counts. Use a subtle rounded highlight for the active row. Avoid boxed sections, heavy shadows and decorative gradients.
- **Typography and color** — Use the macOS system font, a 24 pt semibold view title, 14 pt controls and 12 pt secondary labels. Use adaptive system colors for dark mode, one accent for selection and progress, and red only for destructive actions.
- **Gallery** — Space thumbnails 12 pt apart with 8 pt corners. Keep filenames and technical details in the info panel. Use compact Original and Recommended labels, clear selection checkmarks and an uncluttered full-screen preview.
- **Actions** — Keep Choose Folder, Scan Again and Rename Files in a single quiet toolbar. Show selection count and contextual actions in a compact bar when items are selected. Reserve space so the bar never covers thumbnails. Keep action order consistent across categories.
- **Progress** — Place a thin progress bar below the toolbar with the stage, live counts and Cancel. Keep it visible while scrolling without blocking the gallery. Collapse it when processing ends.
- **Empty states** — On first launch, show a short invitation and one prominent Choose Folder button. For empty categories, explain the result in one sentence.

## 2. Sidebar and features

The sidebar will contain these four options, in this exact order.

| Option | Purpose | Available actions |
|---|---|---|
| Duplicates | Find identical files | Select, Preview, Keep, Delete |
| Irrelevant | Find media without people or events | Select, Preview, Keep, Delete |
| Review | Compare visually similar photos | Select, Preview, Keep, Delete |
| All | Browse the entire library | Select, Preview, Delete, Trash |

In Duplicates, Irrelevant and Review, **Keep** immediately removes all selected photos and videos from the current category only and updates its count. They remain in **All** and any other categories where they appear. The app remembers this choice separately for each category. **Delete** moves selected files to **All → Trash** and removes them from every active view.

Each sidebar option will display its media count. All views will default to **creation date, newest first**.

### Duplicates

- Detect exact duplicates using file-content hashing and byte comparison, regardless of filenames.
- Group identical photos and videos together.
- Automatically protect the oldest file in each group with an **Original** badge.
- Allow individual selection or **Select All Duplicates**, excluding protected originals.
- Move selected duplicates to Trash when you click **Delete**.

### Irrelevant

Use Apple's on-device Vision framework to identify media that likely contains neither people nor meaningful events.

- Detect faces, human figures and recognizable occasions.
- Protect nearby photos belonging to the same occasion using creation timestamps and visual context.
- Analyze multiple frames from videos.
- Show likely irrelevant media for your review.
- **Keep** removes an item from this category and remembers your decision.
- **Delete** moves selected items to Trash.

Classification will be approximate. The app will never automatically delete media based on AI predictions.

### Review

Group visually similar photos, including burst shots, near-identical compositions and slightly different poses.

Highlight the highest-quality photo and additional **Recommended** photos for distinct combinations of people. Compare face crops only within each group, discard face descriptors after use and avoid extra picks when differences are uncertain. Use the following quality criteria.

- Sharpness and focus
- Exposure and lighting
- Facial expressions and eye openness. Favor smiles or neutral expressions and open eyes. Treat uncertain readings as unknown.
- Face sharpness and visibility across the group, including smaller faces. Give each clearly visible face equal weight.
- Image resolution
- Overall visual quality

For bursts with young children, compare expressions and movement frame by frame. Favor clear faces over frames caught mid-blink or blurred by sudden movement. Preserve candid moments by allowing playful poses and movement when faces are sharp. In group shots, favor frames where more people meet the expression and open-eye criteria.

You can enlarge photos, compare them side by side, override the recommendation and delete unwanted versions. Exact duplicates will be handled separately.

### Navigation and preview (v1.2)

- Support full-tile selection and range selection. Keep double-click preview independent from selection. Use the [keyboard shortcuts in the guide](../Guide.md#keyboard-shortcuts), including ⌘S to scan again.
- Remember the top visible media ID and offset independently for each gallery. After deletion, Keep or restore, anchor to the nearest surviving item, preferring the next item.
- Open Preview Group with the best pick or original fixed on the left. Browse remaining items on the right and offer Swap sides. Single-item previews have no comparison or selection controls.
- Use native AVPlayerView playback with loading states, error handling and a QuickTime fallback.

### All

- **All** contains the entire library. Its main grid shows every active photo and video, including kept items, by creation date, newest first. Its **Trash** view shows all deleted media until restored or permanently deleted.
- Provide adjustable thumbnail sizes, full-screen previews and video playback.
- Support multiple selection and deletion.
- Show filename, creation date, dimensions, file size and original folder in an information panel.
- Include a **Trash** button.

#### Trash

Deleting from Duplicates, Irrelevant, Review or All moves files to the same **All → Trash** view. The app stores these files in a hidden Trash folder within the selected library. Only Trash allows permanent deletion.

- Restore individual files or all files to their original locations.
- Permanently delete selected files.
- Empty Trash with an explicit confirmation.
- Display the amount of storage occupied by trashed media.
- Never automatically empty Trash.

### Scan controls

Add two buttons to the main toolbar.

- **Scan Again** rescans the current folder and its subfolders for added, changed, renamed, moved or removed files. Reuse analysis for unchanged files, then rerun duplicate grouping, relevance rules, similarity grouping and recommendations across the updated library. Refresh all views and counts.
- **Choose Folder** opens the folder picker. Selecting a folder, even the current one, automatically starts a fresh scan and recomputes all media analysis from scratch. Canceling the picker leaves the current library unchanged.

Both scans skip the app-managed Trash directory and its entire contents before indexing, hashing or analyzing files. Reject Trash and its descendants as source folders. Trashed media remains accessible through **All → Trash**. Preserve saved Keep decisions, Trash records and rename history separately for each library.

### Live scan progress

Show a progress bar and **Cancel** button across all views whenever the app scans or analyzes media, including initial, automatic, incremental and fresh scans.

- During discovery, show an indeterminate bar and live counts of photos and videos found so far, excluding Trash.
- Once totals are known, show a determinate bar with separate live counters such as **327 of 500 photos analyzed** and **12 of 20 videos analyzed**. Update as each file finishes, counting each video once after all sampled frames are processed.
- On incremental scans, count only files requiring analysis in the analysis totals. Report reused results and failures separately. Advance the bar for each completed attempt, but never count a failed file as analyzed.
- Show the current stage during grouping and recommendation updates, retaining the counters until results are ready. If no files need analysis, skip the analysis stage and show the reason.

Stop any previous scan before starting another. Publish results only when the new scan completes so cancellation or failure leaves the last completed library intact.

## 3. Global Rename Files button

A **Rename Files** button will remain accessible from the main toolbar.

The dialog has separate **Prefix** and **Starting index** fields for photos and videos, extension options and a preview grouped by media type. The prefixes default to `img` and `vid`. Enter each starting index independently. The filename joins the prefix directly to the number, so include any desired separator in the prefix.

For example, starting photos at `1001` and videos at `007` gives these results.

| Current filename | New filename |
|---|---|
| IMG_4592.HEIC | img1001.jpeg |
| DSC_0021.JPG | img1002.jpeg |
| IMG_4593.PNG | img1003.jpeg |
| VID_9832.MOV | vid007.mp4 |
| VID_9833.MP4 | vid008.mp4 |

Renaming will:

- Number active photos and videos in two independent sequences across all subfolders. Within each sequence, assign the starting index to the oldest file by creation date and increment by one toward the newest.
- Preserve leading zeros independently for each sequence.
- Preserve existing folder locations.
- Exclude files in Trash.
- Detect filename conflicts before applying changes.
- Use temporary filenames during renaming to prevent overwrites.
- Provide an undo operation backed by a saved rename history.

**Extension behavior:** As requested, the app will change filename extensions to `.jpeg` and `.mp4` without converting the underlying media. This preserves the original file contents but can cause compatibility problems with other applications. The rename preview will flag mismatched formats, and the organizer will identify media by its actual contents.

## 4. Technical implementation

- **Swift and SwiftUI** for the native macOS application.
- **Vision and Core Image** for on-device classification, similarity detection and quality scoring.
- **AVFoundation and ImageIO** for media inspection, thumbnails and playback.
- **SQLite** for the local catalog, classification results, Keep decisions, Trash records and rename history.
- Background scanning with progress indicators, cancellation and incremental rescanning.
- Cached thumbnails and lazy loading for large libraries.

The app will operate directly on the selected folder, including its subfolders. It will remember the last opened library and reuse analysis for unchanged files except during a fresh scan.

### Mac installation and future updates

- Keep source, tests and the build script in Source. Maintain a root README and changelog.
- Provide a repeatable build, test and install command. Install a standalone app in `~/Applications` with a stable bundle identifier. Future feature requests in this project use the same source and command to update the existing app after it quits.
- Add **Help → Show Project in Finder** and display the build version in About. Store the project folder as a local bookmark and offer to relink it if moved. The app must launch and work independently of the source folder. Source edits take effect after rebuilding and reinstalling.
- Store the catalog, library bookmarks, preferences, Keep decisions, Trash records and rename history outside the app bundle in the user's Application Support directory. Back up the catalog before schema migrations. Leave media and library Trash in place during updates.

## 5. Testing and acceptance

Before using the app on your personal library, test it against a separate sample folder and verify that:

- Review the first launch, populated grid, selection, comparison, scanning and empty states in light and dark mode at compact and wide window sizes. Check alignment, whitespace, readable contrast, keyboard focus and that long counts and controls never overlap or obscure media.
- Verify the progress bar stays visible across views on every scan type. Check live counts against a known mix of photos, videos, cached items, unreadable files and trashed media. Verify totals exclude Trash, counters reset for each scan, and cancellation, empty folders and completion leave no stale progress indicator.
- Add, edit, rename, move and remove sample files in Finder. Click **Scan Again** and verify all category results, recommendations and counts reflect the changes without reanalyzing unchanged media.
- Choose a different folder and then reselect it. Verify each selection automatically starts a full analysis, with no stale results or decisions carried over from another library. Cancel the picker and a running scan separately and verify the last completed library remains available.
- Put an exact duplicate and a similar photo in app Trash. Verify neither scan reads them for analysis or includes them in active counts, groups or recommendations. Confirm both remain restorable and that Trash cannot be selected as a source.
- Exact duplicates are correctly grouped and the oldest original is protected.
- Compare similar shots of young children in motion and group photos. With other quality factors equal, verify that clear smiles or neutral expressions with open eyes outrank blinks and facial motion blur, even on smaller faces. Check that a sharp, playful action shot receives no penalty for movement alone.
- In each category, select multiple items and click Keep. Verify they disappear immediately from that category only, its count updates, and they remain in All and any other applicable categories. Verify the choice persists after rescanning and restarting.
- Delete a file from each of Duplicates, Irrelevant, Review and All. Verify each appears once in All → Trash, disappears from active views and returns to its original location and the All grid when restored.
- Permanent deletion only occurs through Trash after confirmation.
- Test interleaved photos and videos across subfolders. Verify each sequence runs from oldest to newest by creation date, preserves its own padding and increments without gaps. Changing either prefix or starting index updates only that media type in the preview. Confirm the renamed files match the preview.
- Renaming preserves file contents and can be undone.
- Interrupted operations, inaccessible files and filename conflicts do not cause data loss.
- Install and launch from Finder without a development environment running. Verify the project shortcut, then install a second build over the first and confirm the new version opens with the same library, settings, Keep decisions, restorable Trash and working rename undo.

**Delivery:** An installed macOS app, a standalone `.app` bundle, editable project source, tests, an install/update script and a short usage and maintenance guide.

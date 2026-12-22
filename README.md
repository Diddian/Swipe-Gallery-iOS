# Swipe Gallery iOS

Swipe Gallery is a native iOS 17+ app for reviewing the photos and videos in Apple Photos.

- Swipe left or tap **Delete** to queue the item. Swipe right or tap **Keep** to mark it reviewed while leaving the original in Photos.
- Tap **Return** to bring back the last reviewable decision. At the end of review, confirm deletion of only queued items or choose Not now. Open the trash icon at any time to inspect the queue, return individual items, or move the queue to **Recently Deleted** using Apple’s confirmation. Recover committed deletions from the Photos app.
- Tap the media for full screen. Swipe gestures and the four review buttons still work there. The star opens a 0–5 rating slider, and the circled exclamation mark swaps it for available metadata. Ratings are stored in Swipe Gallery.
- The four-column grid shows accessible library items, including kept items and items queued for deletion. Items already in Recently Deleted are recovered in Photos. Tap a thumbnail to open its card, or hold it to select multiple items. Review badges and selection circles appear only in selection mode.
- In grid selection, Remove opens the Photos deletion queue, Keep marks the selection reviewed, and Rate applies the same local star rating to each item. Crop opens the selected editable still photos one at a time. Save applies each crop and Skip advances without editing that photo.
- Navigation and action controls use native Liquid Glass on iOS 26, with system material on earlier versions.
- Tap the crop icon on a still photo to frame it. Tap the ratio to cycle through orientation-aware sizes, pinch or drag to reposition, and use Return to undo the last change. Save applies the crop to the same asset in Photos, where the original is available through Revert.
- Videos autoplay muted in Apple’s native player, with pause, unmute, and a seekable playback timeline. Capture badges reflect the media types reported by Photos.
- The similar-photo strip uses on-device Vision to compare nearby shots whose previews are available locally. Tap a thumbnail to examine it before deciding.
- Review history keeps the latest 32 actions and stores up to 10 KB per thumbnail. The review ledger is local and excluded from backup.

## Build and import

Open `SwipeGallery.xcodeproj` in Xcode. For an unsigned arm64 device IPA, run `scripts/build-ipa.sh` with Xcode 26 or newer selected. GitHub Actions also packages the IPA on the build branch.

Import `Swipe-Gallery-iOS.ipa` with the **+** button in [LiveContainer](https://livecontainer.github.io/docs/installation/standalone). LiveContainer handles guest signing. Grant Photos access when prompted.

### Best Shot
A **Best Shot** button appears when the current photo has visual matches among nearby unreviewed photos. Swipe the comparison or tap a thumbnail. Pick a keeper, review the rest together, then explicitly confirm the queue change. This keeps one and queues the others; it never deletes them. The usual deletion queue and Photos confirmation are separate. **Return** reopens the whole group if it is still the latest intact review decision; individual queue returns remain available.

No similar photos? Open **Review history → Try sample burst**. The same flow uses three drawn sample frames without Photos access or real decisions. If Photos access is unavailable or review is complete, the sample is also available on the empty screen.

### Inspect and copy media
Pinch a photo or video in review, then drag to inspect it. Reset zoom to use swipes and edge taps again; the previous-photo button and playback controls remain available while zoomed. VoiceOver also exposes zoom in, zoom out, and reset on the media.

**Save copy** returns to the gallery while an edited copy is prepared and added to Photos. Compatible rotate-only clips change orientation metadata without re-encoding; crops and incompatible sources still render. The original is never replaced. iOS permits limited background time, so stay in the app for long edits when possible. A copy isn't marked saved until Photos confirms it.

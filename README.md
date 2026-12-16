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

Open `SwipeGallery.xcodeproj` in Xcode. For an unsigned arm64 device IPA, run `scripts/build-ipa.sh` with Xcode 26 or newer selected. Look for the absolute `IPA:` path at the end of the build. By default the file goes to `build/Swipe-Gallery-iOS.ipa`; pass a directory, such as `scripts/build-ipa.sh "$HOME/Desktop"`, to choose another location. GitHub Actions also packages the IPA on the build branch.

Import `Swipe-Gallery-iOS.ipa` with the **+** button in [LiveContainer](https://livecontainer.github.io/docs/installation/standalone). LiveContainer handles guest signing. Grant Photos access when prompted.

# Swipe Gallery iOS

Swipe Gallery is a native iOS 17+ app for reviewing the photos and videos in Apple Photos.

- Swipe left or tap **Delete** to queue the item. Swipe right or tap **Keep** to mark it reviewed while leaving the original in Photos.
- Tap **Return** to bring back the last reviewable decision. Open the trash icon to review the queue, return individual items, or move the queue to **Recently Deleted** using Apple’s confirmation. Recover committed deletions from the Photos app.
- Tap the media for full screen. Swipe gestures and the four review buttons still work there. The star opens a 0–5 rating slider, and the circled exclamation mark swaps it for available metadata. Ratings are stored in Swipe Gallery.
- Tap the crop icon on a still photo to frame it. Tap the ratio to cycle through orientation-aware sizes, pinch or drag to reposition, and use Return to undo the last change. Save applies the crop to the same asset in Photos, where the original is available through Revert.
- Videos autoplay muted in Apple’s native player, with pause and unmute controls. Capture badges reflect the media types reported by Photos.
- The similar-photo strip uses on-device Vision to compare nearby shots whose previews are available locally. Tap a thumbnail to examine it before deciding.
- Review history keeps the latest 32 actions and stores up to 10 KB per thumbnail. The review ledger is local and excluded from backup.

## Build and import

Open `SwipeGallery.xcodeproj` in Xcode. For an unsigned arm64 device IPA, run `scripts/build-ipa.sh` with Xcode 16.4 or newer selected. GitHub Actions also packages the IPA on the build branch.

Import `Swipe-Gallery-iOS.ipa` with the **+** button in [LiveContainer](https://livecontainer.github.io/docs/installation/standalone). LiveContainer handles guest signing. Grant Photos access when prompted.

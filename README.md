# Swipe Gallery iOS

Swipe Gallery is a native iOS 17+ app for reviewing photos and videos in Apple Photos. A swipe makes a review decision; it does not immediately delete media.

## Review a photo or video

- Swipe left or tap **Delete** to queue the item. Swipe right or tap **Keep** to mark it reviewed while leaving the original in Photos.
- Tap **Return** to undo the most recent reviewable decision. The **Favourite** control opens the local rating panel, where you can choose a 0–5 star rating. Information opens as a compact bottom card with basic identity and dimensions; swipe up or choose More for meaningful local metadata, including stored descriptions and prompts when present. Copy a field or the complete available report explicitly after it loads; no cloud download is triggered. In Settings → Information fields, set the order and visibility of the expanded metadata; Description appears ahead of User comment by default. Reset restores the default layout.
- Tap near either edge of the media to browse previous or next without making a decision. Hold the media for about 300 ms to open compact information without lifting your finger. Pinch outward to zoom photos and videos; drag while zoomed. Pinch inward to return to the normal fitted view. Pinching never opens Gallery or changes a review decision. The four-square Gallery button sits at the right of the media tools. VoiceOver also provides named browse, information, gallery and zoom actions.
- Videos autoplay muted with a native player, a compact play/pause button, a seekable timeline and a mute control on the far right.
- The four review actions (Delete, Return, Favourite, Keep) stay in the same bottom dock. Editing changes the dock controls without opening a separate crop screen. Navigation and grouped action controls use native Liquid Glass on iOS 26, with system material on earlier versions. Hold and slide within a grouped bar to preview another action, then release deliberately on an enabled control to activate it; releasing outside cancels. Existing queue and deletion confirmations are unchanged.

## Gallery and selection

The grid shows accessible library items, including kept items and items queued for deletion. Items already in Recently Deleted are recovered in Photos. Tap a thumbnail to open its card. Tap **Select**, then tap or drag across the grid for rectangular multi-selection. Selection badges appear in selection mode.

- **Remove** queues selected items for review before deletion.
- **Keep** marks selected items reviewed.
- **Rate** applies the same local star rating to selected items.
- **Crop** opens selected editable still photos one at a time; save each crop or skip it.

At the end of the review, choose **Review kept** to revisit kept items, or **Delete queued items…** to review the deletion queue. **Continue kept review** returns to the last accessible kept item if you leave midway, open Gallery from the pass, or background the app and later reopen it. A completed pass starts fresh. This bookmark is local to your review history. Items moved to the queue are removed from the kept pass immediately. Use the trash icon whenever you want to inspect or return individual queued items. Only the separate Photos confirmation moves eligible queued items to **Recently Deleted**. Choose Not now to leave them untouched. **Return last item** reverses the most recent still-reversible Keep or Queue decision, or an intact Best Shot group. It does not recover media already moved to Recently Deleted; use Photos for that. Hidden entries stay in the queue when Photos access is limited. With full access, clearing confirmed unavailable entries only updates Swipe Gallery’s queue; it never deletes Photos media.

## Edit and save

Tap **Crop** to frame a photo or an eligible video using the same media screen. The small tool beside Rotate cycles aspect-ratio templates; the bottom frame control switches between Freeform, Original and Lock ratio. Pinch or drag to position the frame. For still photos, **Return** undoes a crop change and **Save** applies a non-destructive Photos adjustment to the same asset, whose original remains available through Revert. **Cancel**, **Skip**, or the top-left Back arrow leaves an unsaved crop unchanged. An in-progress copy must be stopped before leaving its editing session.

Quick **Rotate** turns the media immediately without replacing the review dock. It queues an edited copy in Photos after a short pause rather than overwriting the original. You can move to the next item while the copy is prepared. If preparing a rotation copy fails before Photos import begins, **Retry rotation** offers the same supported operation on the same asset and orientation. It does not silently repeat a Photos import after an uncertain result.

For compatible rotate-only video copies, the app can change orientation metadata without re-encoding. Video crops and incompatible sources still render. iOS permits limited background time, so stay in the app for long edits when possible. A copy isn't marked saved until Photos confirms it.

## Compare two photos

In Gallery, tap the blend icon, select photo A and then photo B, and tap **Compare A and B**. In Settings → Comparison, optionally open comparison immediately after the second photo. Hold the full photo stage to reveal B, drag horizontally in either direction to reduce its overlay opacity, and release to return to A. The explicit A/B control provides an accessible alternative. Comparison actions use the same capsule and control height as the review and gallery navigation. The diagonal arrows hide or restore the stage controls without changing the media. Choose the inline timing sliders to tune the silent loop preview and export; the values are remembered until Reset. Export creates a new MP4 in Photos; the original photos and review history are unchanged.

## Best Shot and practice

**Best Shot** appears when on-device Vision finds visual matches among nearby unreviewed photos whose previews are available locally. Browse the comparison, pick a keeper, review the rest and explicitly confirm the queue change. This keeps one and queues the others; it never deletes them. Return can restore an intact latest Best Shot decision.

Try the first-use practice prompt on the review screen, or open **Settings → Advanced → Practice photo swipes** or **Try sample burst**. The Settings practice samples do not need Photos access, change the library, or write review history.

Review history keeps the latest 32 actions and stores up to 10 KB per thumbnail. The review ledger is local and excluded from backup.

## Build and import

Open `SwipeGallery.xcodeproj` in Xcode. For an unsigned arm64 device IPA, run `scripts/build-ipa.sh` with Xcode 26 or newer selected. GitHub Actions also packages the IPA on the build branch.

Import `Swipe-Gallery-iOS.ipa` with the **+** button in [LiveContainer](https://livecontainer.github.io/docs/installation/standalone). LiveContainer handles guest signing. Grant Photos access when prompted. On-device permissions, real 4K exports and gesture behavior still need physical iPhone acceptance for a new build.

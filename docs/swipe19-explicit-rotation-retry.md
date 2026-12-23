# Swipe Gallery 19: Retry rotation without leaving Review

Build 18 restores the prior angle after a failed copy, but its error banner only offers Dismiss. After a preparation or export failure, the same photo or video now offers an inline **Retry rotation** action. It queues that exact angle immediately on the same worker, not a second rotate step. No new popup, gesture, Photos permission, codec, or source write.

The action is shown only while the identical asset version is still displayed outside editing and no newer gesture or claim supersedes it. The original source-identity check still runs before the retry renders. A successful export cannot be retried as another copy, and a failure after PhotoKit submission deliberately offers only Dismiss because the import may have had side effects. An error never schedules a retry on its own.

On iPhone, force an export-only failure with a disposable landscape video after choosing 180°, then retry in place. Check exactly one new copy, source unchanged, audio/duration preserved, and no retry on a subsequent Photos-stage error. Browsing away, entering Crop, or rotating again should hide the old action. Repeat foreground and after a background-time expiry on a disposable 4K 2:35 video; the specific reported real asset has not been tested.

The same gate is checked by portable source regressions and the native quick-rotation ledger fixture. Existing crop viewport, copy error privacy, drag, seek, and inline dock gates remain in the artifact workflow. No device claim without an actual iPhone test.

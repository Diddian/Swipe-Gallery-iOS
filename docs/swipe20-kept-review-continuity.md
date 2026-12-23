# Swipe Gallery 20: a kept review you can leave and return to

Build 19 takes a fixed array at the start of **Review kept**. Closing loses the spot. Queueing an item advances but doesn't remove it from that array, so back navigation can show a now-queued file in the kept pass. Photos-library changes can leave stale cards too.

Closing midway now preserves a local, in-memory cursor. The same completion button becomes **Continue kept review** and restores that exact still-accessible kept item. Full review or lost Photos access clears the anchor. An inaccessible resume target falls back to the first currently kept item rather than restoring a stale card. Queueing removes only the successfully changed item from the pass, while browsing skips stale items in the requested direction and retains the current card at a boundary. Progress is over surviving members. Neither opening, browsing, closing, nor resuming writes a decision or asks for additional Photos access.

No new header control, modal, import, setting, or data migration. Existing selection, crop, rotate, return, keep, deletion confirmation and retry controls remain. The cursor is session-only and does not go into a diagnostic export or persist to another device.

Portable source regressions and the existing pure Swift review-experience fixture cover the isolation and cursor behavior. Physical iPhone acceptance remains: keep three media items, finish the main review, browse to the middle, close and continue, queue the middle, then browse back and forward without seeing it again; confirm the queue without deleting. Repeat after changing limited-library access, at largest Dynamic Type and with Reduce Motion. App identity is unchanged; source-only preview branch with no duplicate native run.

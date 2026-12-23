# Swipe Gallery 37 — Hold to return to Gallery from a zoomed photo or video

Previously the native hold recognizer used the same condition as an edge tap or a review swipe, so viewing zoom blocked it. The same action remained available through the Gallery button and accessibility action. That made exiting a zoomed photo or clip depend on the input method.

Now a **new, stationary one-finger hold** opens the same Gallery transition even while zoomed. A pinch or an extra contact still cancels that touch sequence. Existing zoomed panning, edge-tap/swipe protections, and no-hold-while-editing protections are unchanged. The Gallery transition keeps the current tile as its scroll anchor, uses the same matched media effect when Reduce Motion is off, and pauses the old video player before leaving. No history, ratings, or Photos operations were added.

## Acceptance

- Exact parent vs candidate: `python3 scripts/check-zoomed-gallery-hold.py <prior-checkout>` then run the same gate on current source. Existing source and mock runner gates remain enabled.
- Five added host touch-policy checks cover a clean hold, added touch, pinch cancellation, simultaneous contacts, and a fresh independent hold without unlocking review swipes.
- Required simulator photo and video tests now pinch, verify a pinch itself does not open Gallery, hold to enter Gallery, reopen the same synthetic photo/video and check unchanged queue count. The photo returns to its normal scale. Existing real in-place crop, poster handoff, video transport, and uncertain receipt tests remain required.
- The cloud did not run native Swift, actual simulator transitions, Xcode, a physical iPhone, or a new IPA build. Do not infer measured smoothness or elapsed-time gains from this source gate.

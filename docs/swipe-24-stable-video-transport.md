# Build 24 source checkpoint — stable video transport
Base: build 23 / e81bfda77d4f28d2c6456a030e1abb6ef146ab21.

Previously an incoming video could show its local thumbnail and start the page-arrival motion before AVPlayer loaded. Inserting the native transport later consumed another row (44pt plus the 4pt VStack spacing) and moved the canvas mid-transition. The shared ReviewCard now reserves the one video-only transport row from the first render, through import failure/retry and player readiness. A quiet noninteractive line indicates where the timeline sits, without showing controls until they work. Photos reserve nothing. Native slider remains the widest part, with Play/Pause on the left and mute at the far right. No autoplay, seek, audio, gesture, crop, rotate, decision, or permission policy changed.

Exact source regression 4/9 before → 9/9 after, plus all 141 prior portable checks. This proves structural removal of the late 48pt geometry change, not measured frame pacing or a promise to fix all slow loads. No native test or IPA ran here.

Native verification: seed an iPhone or simulator with adjacent local videos and one video made deliberately slow by a test fixture. Browse photo → video → video → photo; compare the incoming video stage's bounds while only its thumbnail is present and after slider mounts. They should be the same for that video. Verify Tap Left/Right, swipe decisions, pinch, hold-to-grid, pause/unmute, scrub, load failure + Retry, and Reduced Motion. Compare the same run in Kept Review and gallery inspection, both of which use the same ReviewCard.

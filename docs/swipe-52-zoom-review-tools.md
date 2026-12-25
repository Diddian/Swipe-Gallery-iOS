# Swipe Gallery 52: pinch only zooms

Physical-device feedback after build 51 supersedes the previous fit-origin gallery gesture. Pinch inward or outward changes the current image's viewing zoom only (fitted through 4×); the same contact run never browses, changes the deletion queue, or opens Gallery. Hold still opens the existing compact information overlay after 300 ms.

The old fit-preview scale and gallery release-intent state are removed. A small, context-scoped zoom session accepts only its actual two-contact run and cancels on context change, blocking, third contacts, invalid scale, or system cancellation. No route callback remains on the recognizer surface.

The four-square Gallery command is moved from Review's top action group into the rightmost position of the existing media-tool glass rail, after Crop/Rotate. The re-used control group supplies the 44-point target, and the same guarded callback handles VoiceOver. Gallery cannot bypass an edit draft or active media-copy job. The ordinary Back/Cancel path and Gallery's selected navigation dock are unchanged.

Existing native photo/video and metadata tests now require repeated inward pinches to remain on the same Review card and preserve the queue, then explicitly tap the unique rightmost Gallery tool and verify the original item anchor. Existing Back/copy safety tests assert that the gallery tool is absent during the editor's ownership. The strict public CI suite remains fourteen selected methods, zero skips or failures, and mandatory actual pinch-zoom, hold, scrub, navigation/action drag and clipboard receipts.

Demo parity is independent future work; it is not included in build 52.

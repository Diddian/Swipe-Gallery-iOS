# Swipe Gallery comparison and review follow-up

## Scope and baseline

Base: `ebcf71a1fbae2d9d989ce1bd1288fd09797208de` (build 46, bundle unchanged). Integrate stage; no new dependencies or remote media ingestion. Baseline native run 51718722946 attempt 2 had seven passing tests, not coverage of these new requests. Physical-device feedback exposed the comparison CTA's visual height mismatch, glyph shape and release-only hold. Source confirms the review recognizer dispatches on `.ended` with a 0.42 s minimum; the comparison timing is nonpersistent and the nav selection is a static fill. Preserve queue, selection, crop/rotation receipts, original media, previous export uncertainty handling, and release gates.

## Acceptance matrix (all mandatory)

| Case | Oracle | Weight |
|---|---|---:|
| Compare selection CTA | Actual rendered parent capsule matches Gallery nav geometry; accessible and tappable only for two distinct still images | 8 |
| Skip confirmation | Default off retains explicit CTA; enabled opens stage immediately on valid B, cancellation returns to neutral, invalid/video cannot start | 10 |
| Persist timing and reset | All seven values survive reopening/relaunch; reset returns defaults; export and preview shared timeline unchanged | 10 |
| Momentary opacity | Hold B, horizontal drag varies opacity in the same canvas, release/cancel/pinch returns A, no persisted or export state alteration | 12 |
| HUD and stage controls | Plain A/B label, no overlapping touch targets; press hides top/bottom with correct transitions, restore reachable; busy/cancel/status available | 10 |
| Review long press | 300ms stationary fresh single contact opens Gallery on recognition before release; pinch, pan/swipe and cancelled gesture do not publish accidental decisions | 12 |
| Metadata | Lazy local-only asset-specific reads; present available embedded descriptions/prompts, copy explicitly, no data when absent, cancellation/asset identity guard | 10 |
| Review overlay | Crop/rotate/rating/details do not move media frame or action dock; controls and cancellation stay functional | 10 |
| Glass navigation | Existing compact Review/Gallery routes, moving native lens on touch/drag, single route commit on valid release, cancellation preserves route, simple taps/AX/Reduce Motion | 10 |
| Existing native regressions | Exact seven #46 tests retained, exporter cancellation and original/queue integrity unchanged | 8 |

Before delivery run the relevant source checks and all native gates on the exact candidate. Keep actual screenshots for rendered height, HUD and navigation. Source-level checks or mocked gestures cannot establish physical iPhone appearance or native interaction timing. No claim of whole-app speed. Baseline 39/40 portable Python scripts passed; the pre-existing disposable simulator seam test expects two literal gates but current source contains four, requiring scope-based examination rather than deletion of the test.

## Portable result before native run

- Exact source comparison: 3/20 baseline → 20/20 candidate. Exact review/metadata contracts: 1/15 → 15/15. Review gesture/crop shell checks passed on combined source.
- 42/42 runnable Python source/mock regression scripts pass, including the corrected four-site fail-closed simulator guard (7/7). `check-local-media-metadata.py` cannot run in the Linux workspace because it needs native Swift/ImageIO/Compression; it is mandatory in the macOS workflow.
- Independent numerical oracle checks passed for navigation geometry and hold-to-scrub range; they are not substitute for actual Swift or UIKit gesture testing.
- Native glass approach: one system `.glassEffect(.regular)` outer surface with a moving translucent selection lens, avoiding glass-on-glass as recommended in Apple WWDC25 session 219. This is not a claim of identical native-tab-bar refraction. Actual simulator and owner-visible visual tests remain necessary.

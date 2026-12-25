# Swipe Gallery build 46 — photo comparison prototype

Baseline: owner-side PR #11, b22126074be2d80bc94f400e797dea9e12b5ace1, branch prototype/hold-to-fade. Existing gallery selection and full-screen comparison are retained; the original prototype offered no silent export, timing controls or A/B labels. Comparison was also eligible for the bulk gallery drag-pan even though its drag callback ignored updates.

## Bounded integration contract

- Gallery toolbar blend icon; ordered two distinct still images, visible/accessibility A and B; toggle to deselect, no third/implicit replacement, cancel back to existing grid. Normal bulk selection is unchanged.
- Single full-screen comparison stage. Press/hold reveals B with quick opacity transition on the same framing; release/cancellation/backgrounding returns to A. Explicit accessibility A/B control. Neither view changes original Photos or review ledger.
- Six individually configurable phase durations, blend opacity 40–60% default 50%; defaults A .9 sec, blend dwell 6 sec, B dwell 1 sec. Frame-quantized smooth timeline once defined and shared by preview and export. First and last frame exactly A, 30 fps, default 259 frames.
- Native MP4, fitted opaque A-defined canvas, B orientation/matte handled, no audio track. Off-main bounded encoding, cancellation removes only its own scratch movie. Import creates one new Photos asset, permission explicit, no original edits; truthful receipt only after Photos success.
- Keep existing app identity, version 1.2, build 46 unsigned arm64 IPA. No dependency, storage migration or review policy change; distinct feature branch, no merge.

## Predeclared acceptance / evidence

Mandatory cases (equal weight): T1 ordered picker/toggle/no third/video; T2 hold/release/accessibility/scene reset; T3 all seven controls and exact defaults; T4 pure Swift frame oracle (extremes/nonfinite/monotonic/loop); T5 native exported actual 259 frames/PTS/opacity/endpoint/silent track; T6 rotated/mismatched image native orientation/matte and original bytes; T7 cancellation before/inflight, own cleanup and retry; T8 actual UI save receipt + queue unchanged + exit; T9 inherited ordinary gallery flow/crop/selection/review contract; T10 exact unsigned device IPA identity/version/SHA. CI on exact integrated ref only, no skipped required tests. Physical phone gesture/color/Photos cloud permission and reduced-motion visual acceptance remain user test, so even green CI is a prototype, not a fully hardened release.

Baseline source checks on PR11: drag 11/11, preview transaction 11/12 (stale literal after PR11 added conditional picker), inline dock 14/14, crop-mode 14/14, visible review decisions 10/10. The older unrelated mock simulator harness fixture-count expectation is already stale on baseline #45 (4 matching guards vs expected 2) and is not reported as passing native evidence. No Swift compiler/macOS in the Linux integration environment, so native runs are mandatory via existing public Actions branch.

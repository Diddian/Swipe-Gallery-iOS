# Swipe Gallery build 50 — isolated acceptance checkpoint

Base: `3035253fe7caf7ccb7e608dadb674e60f18f5f62` (build 49). Bundle ID remains `com.diddian.swipegallery`; build number 50. No app release or device installation is implied by this checkpoint.

## Behavior

- A stationary single touch opens the existing compact Information panel at 300 ms. A deliberate inward pinch begun at fit previews a bounded shrink and navigates to Gallery only on release at cumulative scale ≤0.80. A gesture that begins magnified, or zooms outward, remains a viewing zoom for the entire contact run. Asset/context changes, disabled mode, cancellation and three contacts prevent navigation. The same Gallery route and photo anchor are used; no review or Photos mutation is added.
- The comparison action row reuses the shared navigation capsule, 50-point items and 3-point padding. The title is passive and unboxed, using difference with a restrained two-tone glyph edge for contrast. Actual native compositor and physical phone visuals remain test gates.
- Semantic prompt extraction stays local. Existing expanded metadata order/visibility and explicit copy are preserved. No raw private metadata is added to diagnostics.

## Evidence

Exact integrated source: 47/47 source scripts (including mocked simulator harness; not a native simulator). Native Mac host Swift suite: 12/12 portable executable suites, including 51 viewport/touch arbitration cases, 845 timeline cases, 1764 drag steps and 453 navigation motion cases. Previous exact source failed 7 of the 10 updated gesture route contracts; candidate 10/10 passed. Native parser 54 cases across eight synthetic input files; original bytes remain unchanged. The adaptive title source + 1126 synthetic contrast cases pass; this is a mathematical oracle, not measured display pixels.

Native iOS app compile, actual simulator touch/AX geometry, and physical iPhone test are still unverified in this checkpoint. The workflow retains all 14 native selectors and requires new hold/pinch runtime receipts. Do not publish a release or claim full native acceptance absent those gates.

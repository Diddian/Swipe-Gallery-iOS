# Swipe #44 — full disposable QA manifest, source/test-only
Exact product parent c54a430015101a20d9d9036971905ccb143f6026. No app/runtime source, version, signing or workflow changes.

Run from a clean checkout, on Mac with Xcode 26.3 + installed iOS simulator:
```bash
bash scripts/run-disposable-simulator-qa.sh --focused "$HOME/Desktop/Swipe-44-focused-QA"
bash scripts/run-disposable-simulator-qa.sh --full "$HOME/Desktop/Swipe-44-full-QA"
```
Both paths require new output directories; focused is default and executes 9 native host executables and 10 XCUI tests. Full adds the remaining five host executables and seven UI tests (14/14 and 17/17 explicitly named). Full additionally needs FFmpeg 6+ with `-display_rotation`, libx264/libx265 and ffprobe; no preexisting videos or external URLs. The 4-second short benchmark has 24fps and silent AAC; long 155-second 3840×2160 clips at 4fps are synthetic H.264/AAC, linked-timecode MOV and HEVC/AAC metadata preservation fixtures. Their rotation is stream display metadata, not baked pixels. The transform executable also runs its optional actual video and still copy round trip using these synthetic fixtures. They test orientation/duration/codec/timecode and source preservation, not full-frame iPhone video render or transfer rates.

## Isolation and coverage
- Build-for-testing runs once. Primary simulator owns 72 generated stills and one short silent clip. Focused runs the original seven cases, then denied/full unavailable queue and interrupted still crop; full adds video crop mode, transform receipt relaunch, source-owned failed rotation and quick rotation. Quick rotation waits for its confirmed save; the still crop interrupt fixture stays last. No physical target, no 'booted' simulator wildcard, no existing UDID; every simulator is created then validated.
- Full additionally runs Best Shot and photo practice against a fresh empty never-authorized simulator and the comprehensive ReviewAndReturn journey against a separate exactly-two-photo library. This last test expects completion after one Keep and one Queue; seeding 73 media files would misrepresent its intended scenario. It explicitly requires disposable simulator and current truthful crop template labels. All 17 UI methods now use the same simulator compile-time + runner environment gate, including older practice and review fixtures.
- UI tests assert exact passed/failed/skipped counts; skips fail. Every simulator and scratch directory must be removed before a success receipt is written. The old PR #10 cleanup-after-green correction is carried into this candidate, preserving original failure cause on cleanup failure; independent PR remains untouched.
- Retained results: exact SHA/suite, simulator UUID receipts, portable and native logs, Xcode log and per-phase xcresults/summaries with synthetic screenshots. No live media or credentials. Actual simulators are removed; outputs do not contain real Photos or test media copies. Both expensive video tests only run in full mode, not focused.

## Evidence and limits
Manifest contract: #43 2/10 → #44 10/10. Mock orchestration exercises full/targeted coverage, owned targets, exact counts, no green before cleanup, invalid target, wrong app container and build/cleanup failure. Native Swift/Xcode/iPhone run remains unexecuted (Mac unavailable); the QA branch does not claim release or performance acceptance. On reconnect run full first, inspect any genuine native failures rather than downgrading assertions. A real iPhone still requires an explicitly authorized disposable test library and manual playback/4K save/long-press/gesture/Reduced Motion/limited-access review. Real iCloud downloads and Photos OS confirmation cannot be inferred from these local fixtures.

The cloud fixture factory was exercised with FFmpeg 7.1.6 (no Mac/iOS frameworks): its first run exposed ignored legacy rotate metadata and +0.083s HEVC drift; the final same probe validated all four fixtures with input display rotation and no long-video B-frames. Measured ffprobe outputs:

| Fixture | Pixel size | Video duration | AAC duration | Rotation | Data tracks |
|---|---:|---:|---:|---:|---:|
| short | 320×180 | 4.000000 s | 4.000000 s | 90° | 0 |
| h264 | 3840×2160 | 155.000000 s | 155.000000 s | 90° | 0 |
| h264-timecode | 3840×2160 | 155.000000 s | 155.000000 s | 90° | 1 |
| hevc | 3840×2160 | 155.000000 s | 155.000000 s | 90° | 0 |

The FFmpeg probe establishes data-track presence, not the AVFoundation track association or iPhone export correctness. Those remain native gates.

Final focused and full mocked lifecycle targeted reruns passed independently (50.885 s and 77.270 s on the cloud executor; these are mock orchestration timings, not product timings). The full check asserts all 14 host names and all 17 test methods occur once, exactly one build command, exact 73/2 seeded photo counts, no access grant in sample, and only the three created simulator UUIDs are touched and deleted. 39 portable source gate scripts passed excluding the separate lifecycle mock suite. The mock suite is intentionally separate because it checks orchestration, not native test execution.

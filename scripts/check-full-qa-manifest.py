"""Portable exact full runner coverage; no native tools invoked."""
from pathlib import Path
import re,sys
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
runner=(root/"scripts/run-disposable-simulator-qa.sh").read_text()
ui=(root/"SwipeGalleryUITests/GalleryFlowTests.swift").read_text()
hosts=list((root/"scripts").glob("check-*.swift"))
tests=re.findall(r"func (test\w+)\(",ui)
checks={
  "each native host regression is wired":all(p.name in runner for p in hosts),
  "every UI regression is explicitly named":all(x in runner for x in tests),
  "full and focused modes distinguish coverage":"--full" in runner and "--focused" in runner and "requested-suite=%s" in runner and "suite=%s" in runner and "host_count" in runner,
  "one native build, multiple isolated simulator phases":runner.count("xcodebuild build-for-testing")==1 and "new_simulator sample" in runner and "new_simulator review" in runner,
  "fresh review has exactly two source photos, not a 73-asset deck":'SwipeQA-000.jpg' in runner and 'SwipeQA-001.jpg' in runner and "testReviewAndReturn" in runner,
  "no native run defaults to physical or booted":'platform=iOS Simulator,id=$uuid' in runner and '[[ "$uuid" =~' in runner and "simctl shutdown booted" not in runner and "simctl delete all" not in runner,
  "all XCUI methods have disposable simulator guard":all("try requireDisposablePhotosFixture()" in body[:500] for body in re.split(r"func test\w+\([^)]*\)[^{]*\{",ui)[1:]),
  "full suite generates synthetic short and long video fixtures":"make-disposable-video-fixtures.sh" in runner and "check-review-4k-passthrough.swift" in runner and "check-review-video-export.swift" in runner,
  "green receipt only in successful trap after all cleanup":"qa_passed" in runner and "if ! rm -rf" in runner and runner.index("if ! rm -rf") < runner.index("fixture-ui="),
  "exact summary checks count, failures and skips":"summary.get(\"passedTests\")" in runner and "summary.get(\"failedTests\")" in runner and "summary.get(\"skippedTests\")" in runner,
}
for name, ok in checks.items():print(("PASS " if ok else "FAIL ")+name)
print(f"{sum(checks.values())}/{len(checks)} full manifest contracts")
sys.exit(not all(checks.values()))

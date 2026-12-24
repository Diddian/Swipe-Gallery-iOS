"""Static and mocked orchestration checks; never call a real simulator or build."""
import json
import os
import re
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
RUNNER = ROOT / "scripts/run-disposable-simulator-qa.sh"
UID = "12345678-ABCD-1234-EF12-1234567890AB"

MOCK = r'''
import json, os, pathlib, sys
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
def after(flag): return args[args.index(flag) + 1]
with open(os.environ["MOCK_LOG"], "a") as log:
    print(json.dumps([name] + args), file=log)
if name == "uname":
    print("Darwin")
elif name == "git":
    if args[0] == "rev-parse": print("a" * 40)
    elif os.environ.get("MOCK_DIRTY"): print("?? untracked")
elif name == "bash":
    if args and args[0].endswith("make-disposable-video-fixtures.sh"):
        root=pathlib.Path(args[1])
        for filename in ("short.mov","h264.mov","h264-timecode.mov","hevc.mov"): (root/filename).touch()
    else: os.execv("/bin/bash", ["/bin/bash"] + args)
elif name in ("ffmpeg", "ffprobe"):
    raise AssertionError("Mocks never invoke external media tools")
elif name == "rm":
    if os.environ.get("MOCK_ASSERT_NO_RECEIPT_AT_DELETE"):
        receipt = pathlib.Path(os.environ["TMPDIR"]) / "result/receipt.txt"
        assert "fixture-ui=" not in receipt.read_text()
    if os.environ.get("MOCK_FAIL_SCRATCH_CLEANUP"):
        sys.exit(87)
    os.execv("/bin/rm", ["/bin/rm"] + args)
elif name == "python3":
    if args and args[0] == "-": os.execv(os.environ["MOCK_PYTHON"], [os.environ["MOCK_PYTHON"]] + args)
elif name == "xcrun":
    if args[:2] == ["simctl", "create"]:
        phase = args[2].split()[-1]
        uid = os.environ["MOCK_UDID"]
        print(uid if phase == "primary" else uid[:-1] + {"sample":"1","review":"2"}[phase])
    elif args[:2] == ["simctl", "delete"]:
        if os.environ.get("MOCK_ASSERT_NO_RECEIPT_AT_DELETE"):
            receipt = pathlib.Path(os.environ["TMPDIR"]) / "result/receipt.txt"
            assert "fixture-ui=" not in receipt.read_text()
        if os.environ.get("MOCK_FAIL_DELETE"): sys.exit(86)
    elif args[:2] == ["simctl", "addmedia"]:
        count=len(args[3:])
        assert count in (73,2) and all(pathlib.Path(f).exists() for f in args[3:])
    elif args[:2] == ["simctl", "get_app_container"]:
        container = pathlib.Path(os.environ["TMPDIR"]) / "CoreSimulator/Devices" / args[2] / "data/Containers/Data/Application/MockBundle"
        container.mkdir(parents=True, exist_ok=True)
        if os.environ.get("MOCK_WRONG_CONTAINER"):
            print(pathlib.Path(os.environ["TMPDIR"]))
        else:
            print(container)
    elif args[:2] == ["xcresulttool", "get"]:
        primary = pathlib.Path(after("--path")).name == "SwipeGallery.xcresult"
        expected = {"SwipeGallery.xcresult":7,"VideoEditRecovery.xcresult":3,"SamplePractice.xcresult":2}.get(pathlib.Path(after("--path")).name,1)
        is_crop_receipt = pathlib.Path(after("--path")).name == "StillCropReceipt.xcresult"
        skip = (primary and bool(os.environ.get("MOCK_SKIP"))) or (
            is_crop_receipt and bool(os.environ.get("MOCK_CROP_RECEIPT_SKIP")))
        print(json.dumps({"passedTests": expected - int(skip), "failedTests": 0, "skippedTests": int(skip)}))
    elif "swiftc" in args:
        output = pathlib.Path(after("-o"))
        fixture = "make-disposable-simulator-media.swift" in " ".join(args)
        body = 'from pathlib import Path\nimport sys\n'
        if fixture:
            body += 'p=Path(sys.argv[1])\nfor i in range(72): (p / ("SwipeQA-%03d.jpg" % i)).touch()\n(p / "SwipeQA-Video.mov").touch()\n'
        expected_args={"transform":5,"video-export":2,"video-4k":4}.get(output.name,0)
        if fixture:
            output.write_text("#!" + os.environ["MOCK_PYTHON"] + " -S\n" + body)
        else:
            output.write_text("#!/bin/sh\n[ \"$#\" -eq " + str(expected_args) + " ]\n")
        output.chmod(0o755)
elif name == "xcodebuild":
    if args[0] == "-version":
        print("Mock Xcode; no native tools invoked")
    elif args[0] == "build-for-testing":
        if os.environ.get("MOCK_FAIL_BUILD"):
            sys.exit(85)
        app = pathlib.Path(after("-derivedDataPath")) / "Build/Products/Debug-iphonesimulator/SwipeGallery.app"
        app.mkdir(parents=True)
    elif args[0] == "test-without-building":
        assert os.environ.get("TEST_RUNNER_SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS") == "1"
        expected = {"SwipeGallery.xcresult":7,"VideoEditRecovery.xcresult":3,"SamplePractice.xcresult":2}.get(pathlib.Path(after("-resultBundlePath")).name,1)
        assert len([arg for arg in args if arg.startswith("-only-testing:")]) == expected
        if pathlib.Path(after("-resultBundlePath")).name == "StillCropReceipt.xcresult":
            assert "-only-testing:SwipeGalleryUITests/GalleryFlowTests/testStillCropReceiptSurvivesRelaunchWithoutPhotosWrite" in args
        pathlib.Path(after("-resultBundlePath")).mkdir()
'''

class HarnessContracts(unittest.TestCase):
    def invoke(self, *, status=0, suite="--focused", **flags):
        with tempfile.TemporaryDirectory(prefix="swipe-qa-runner-mock-") as temp:
            temp = Path(temp)
            binpath = temp / "bin"
            binpath.mkdir()
            for name in ("uname", "git", "python3", "xcrun", "xcodebuild", "bash", "rm", "ffmpeg", "ffprobe"):
                script = binpath / name
                # Portable source checks are independently run by the real
                # harness. No-op individual checks here without spawning a
                # second Python for every gate in each mocked lifecycle.
                if name == "python3":
                    script.write_text('#!/bin/sh\nif [ "$1" = "-" ]; then exec "$MOCK_PYTHON" "$@"; fi\nexit 0\n')
                else:
                    script.write_text("#!" + sys.executable + " -S\n" + MOCK)
                script.chmod(0o755)
            environment = dict(os.environ, PATH=str(binpath) + os.pathsep + os.environ["PATH"],
                               MOCK_LOG=str(temp / "argv.jsonl"), MOCK_PYTHON=sys.executable,
                               MOCK_UDID=UID, TMPDIR=str(temp))
            environment.update(flags)
            proc = subprocess.run(["bash", str(RUNNER), suite, str(temp / "result")],
                                  text=True, capture_output=True, env=environment)
            self.assertEqual(proc.returncode, status, proc.stdout + proc.stderr)
            calls = [json.loads(line) for line in (temp / "argv.jsonl").read_text().splitlines()]
            sims = [call for call in calls if call[:2] == ["xcrun", "simctl"]]
            receipt_path = temp / "result/receipt.txt"
            self.last_calls=calls
            return sims, receipt_path.read_text() if receipt_path.exists() else ""

    def test_happy_path_touches_only_new_simulator_and_report_is_truthful(self):
        calls, receipt = self.invoke()
        self.assertEqual(calls[0][2], "create")
        ops = [call[2] for call in calls]
        self.assertEqual(ops, ["create", "boot", "bootstatus", "addmedia", "install", "privacy",
                               "terminate", "get_app_container", "privacy", "terminate", "privacy", "shutdown", "delete"])
        self.assertTrue(all(call[3] == UID for call in calls[1:]))
        self.assertIn("fixture-ui=10 passed, 0 failed, 0 skipped", receipt)

    def test_full_wires_all_hosts_and_ui_once_on_owned_simulators(self):
        calls, receipt = self.invoke(suite="--full", MOCK_ASSERT_NO_RECEIPT_AT_DELETE="1")
        self.assertIn("fixture-ui=17 passed, 0 failed, 0 skipped", receipt)
        self.assertIn("host-executables=14 passed", receipt)
        self.assertIn("suite=full", receipt)
        ids=[UID,UID[:-1]+"1",UID[:-1]+"2"]
        created=set()
        deleted=set()
        for call in calls:
            if call[2]=="create":
                created.add(ids[len(created)])
            else:
                self.assertIn(call[3],created-deleted)
                if call[2]=="delete": deleted.add(call[3])
        self.assertEqual(created, set(ids))
        self.assertEqual(created, deleted)
        self.assertEqual([len(c[4:]) for c in calls if c[2]=="addmedia"], [73,2])
        self.assertFalse(any(c[2]=="privacy" and c[3]==ids[1] for c in calls), "sample has no permission change")
        builds=[c for c in self.last_calls if c[:2]==["xcodebuild","build-for-testing"]]
        self.assertEqual(len(builds),1)
        executed=[a.rsplit("/",1)[1] for c in self.last_calls if c[:2]==["xcodebuild","test-without-building"] for a in c if a.startswith("-only-testing:")]
        tests=re.findall(r"func (test\w+)\(", (ROOT/"SwipeGalleryUITests/GalleryFlowTests.swift").read_text())
        self.assertCountEqual(executed, tests)
        compiled=[a for c in self.last_calls if c[0]=="xcrun" and "swiftc" in c for a in c if a.startswith("scripts/check-") and a.endswith(".swift")]
        self.assertCountEqual(compiled, [str(p.relative_to(ROOT)) for p in (ROOT/"scripts").glob("check-*.swift")])

    def test_success_receipt_is_not_written_before_delete(self):
        calls, receipt=self.invoke(MOCK_ASSERT_NO_RECEIPT_AT_DELETE="1")
        self.assertEqual(calls[-1],["xcrun","simctl","delete",UID])
        self.assertEqual(receipt.count("fixture-ui=10 passed, 0 failed, 0 skipped"),1)

    def test_failed_cleanup_blocks_success_receipt(self):
        calls, receipt=self.invoke(status=1, MOCK_FAIL_DELETE="1")
        self.assertEqual(calls[-1],["xcrun","simctl","delete",UID])
        self.assertNotIn("fixture-ui=",receipt)

    def test_scratch_cleanup_failure_blocks_success_receipt(self):
        calls, receipt=self.invoke(status=1, MOCK_FAIL_SCRATCH_CLEANUP="1")
        self.assertEqual(calls[-1],["xcrun","simctl","delete",UID])
        self.assertNotIn("fixture-ui=",receipt)

    def test_build_failure_preserves_cause_when_cleanup_also_fails(self):
        calls, receipt=self.invoke(status=85, MOCK_FAIL_BUILD="1", MOCK_FAIL_DELETE="1")
        self.assertEqual(calls[-1],["xcrun","simctl","delete",UID])
        self.assertNotIn("fixture-ui=",receipt)

    def test_invalid_simulator_id_never_reaches_mutating_actions(self):
        calls, receipt=self.invoke(status=65, MOCK_UDID="booted")
        self.assertEqual([c[2] for c in calls],["create"])
        self.assertNotIn("fixture-ui=",receipt)

    def test_skip_is_nonpass_and_lifecycle_still_cleans_up(self):
        calls, receipt = self.invoke(status=1, MOCK_SKIP="1")
        self.assertEqual(calls[-1], ["xcrun", "simctl", "delete", UID])
        self.assertNotIn("fixture-ui=", receipt)

    def test_skipped_receipt_fixture_does_not_get_a_success_receipt(self):
        calls, receipt = self.invoke(status=1, MOCK_CROP_RECEIPT_SKIP="1")
        self.assertEqual(calls[-1], ["xcrun", "simctl", "delete", UID])
        self.assertNotIn("fixture-ui=", receipt)

    def test_failed_build_propagates_and_only_created_uuid_is_deleted(self):
        calls, receipt = self.invoke(status=85, MOCK_FAIL_BUILD="1")
        self.assertNotIn("install", [call[2] for call in calls])
        self.assertEqual(calls[-1], ["xcrun", "simctl", "delete", UID])
        self.assertNotIn("fixture-ui=", receipt)

    def test_dirty_source_refuses_to_make_a_simulator(self):
        calls, receipt = self.invoke(status=64, MOCK_DIRTY="1")
        self.assertEqual(calls, [])
        self.assertEqual(receipt, "")

    def test_unrelated_app_container_is_refused_before_permission_changes(self):
        calls, receipt = self.invoke(status=1, MOCK_WRONG_CONTAINER="1")
        self.assertIn("get_app_container", [call[2] for call in calls])
        self.assertFalse(any("revoke" in call for call in calls))
        self.assertEqual(calls[-1], ["xcrun", "simctl", "delete", UID])
        self.assertNotIn("fixture-ui=", receipt)

    def test_seams_are_simulator_debug_only_and_fail_closed(self):
        card = (ROOT / "SwipeGallery/ReviewCard.swift").read_text()
        copy = (ROOT / "SwipeGallery/ReviewMediaCopyJob.swift").read_text()
        test = (ROOT / "SwipeGalleryUITests/GalleryFlowTests.swift").read_text()
        for source, token in [(card, 'SWIPE_GALLERY_TEST_HOLD_VIDEO'), (copy, 'SWIPE_GALLERY_TEST_HOLD_COPY')]:
            before = source.split(token, 1)[0].rsplit("#if", 1)[1]
            self.assertTrue(before.lstrip().startswith("DEBUG && targetEnvironment(simulator)"))
            self.assertNotIn("#endif", before)
        self.assertIn('throw ReviewMediaRenderError.unavailable', copy.partition("SWIPE_GALLERY_TEST_HOLD_COPY")[2].partition("#endif")[0])
        self.assertIn('This fixture must never run on a real device', test)
        self.assertIn('XCTAssertEqual(final.height, initial.height, accuracy: 1)', test)
        store = (ROOT / "SwipeGallery/GalleryStore.swift").read_text()
        self.assertEqual(store.count('fixture["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1"'), 4)
        for token in ("preflight-rejected", "interrupt-before-dispatch"):
            self.assertTrue(store.split(token, 1)[0].rsplit("#if", 1)[1].lstrip()
                            .startswith("DEBUG && targetEnvironment(simulator)"))
        self.assertIn("fixture_test StillCropReceipt testStillCropReceiptSurvivesRelaunchWithoutPhotosWrite",
                      RUNNER.read_text())

if __name__ == "__main__":
    unittest.main()

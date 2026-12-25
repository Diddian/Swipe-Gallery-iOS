#!/usr/bin/env python3
"""Run the actual workflow collector on synthetic receipts. No simulator."""
from pathlib import Path
import json, tempfile, subprocess, sys, os, textwrap
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
s=(root/".github/workflows/ipa.yml").read_text()
section=s.split("name: Preserve native comparison test diagnostics",1)[1]
collector=textwrap.dedent(section.split("<<'PY'\n",1)[1].split("\n          PY",1)[0])
compile(collector,"<actual workflow collector>","exec")
uid="AA000000-0000-0000-0000-000000000001"
fixed={"snapshotAvailable","ledgerUnchanged","archiveUnchanged","receiptFilesUnchanged",
       "photosCountUnchanged","currentIdentityUnchanged","routeStateUnchanged","preferencesUnchanged"}
events=["comparison.scrub.begin","comparison.scrub.blend","comparison.scrub.end","review.metadata-hold.began","review.pinch-zoom.ended",
        "navigation.drag.begin","navigation.drag.cancel","navigation.drag.begin","navigation.drag.commit"]
for intent in ("tap","tap","cancel","tap","tap","drag","drag","tap","tap","drag","tap","drag","cancel"):
    events += {"tap":["action.slide.direct"],"drag":["action.slide.preview","action.slide.commit","action.slide.dispatch"],
               "cancel":["action.slide.preview","action.slide.cancel"]}[intent]
with tempfile.TemporaryDirectory(prefix="swipe-demo-receipt-") as d:
    home=Path(d); phone=home/"phone";phone.write_text(uid)
    receipt=home/"receipt";receipt.mkdir()
    containers=home/"Library/Developer/CoreSimulator/Devices"/uid/"data/Containers/Data/Application"
    app=containers/"a"/"Library/Application Support/Swipe Gallery";app.mkdir(parents=True)
    (app/"diagnostics.txt").write_text("\n".join("2026-01-01T00:00:00Z "+e for e in events))
    proof=app/"demo-isolation-receipt.json"
    good={k:True for k in fixed}
    env=dict(os.environ, HOME=d)
    def collect():
        subprocess.run([sys.executable,"-c",collector,str(phone),str(receipt)],check=True,env=env,capture_output=True)
        return json.loads((receipt/"interaction-receipt.json").read_text())
    proof.write_text(json.dumps(good))
    assert all(collect().values())
    proof.unlink(); assert collect()["demoRealStateUnchanged"] is False
    for key in fixed:
        proof.write_text(json.dumps(good | {key:False})); assert collect()["demoRealStateUnchanged"] is False
    proof.write_text(json.dumps({k:True for k in fixed if k!="ledgerUnchanged"})); assert not collect()["demoRealStateUnchanged"]
    proof.write_text(json.dumps(good | {"unexpected":True})); assert not collect()["demoRealStateUnchanged"]
    proof.write_text("invalid"); assert not collect()["demoRealStateUnchanged"]
    proof.write_text(json.dumps(good))
    other=containers/"b"/"Library/Application Support/Swipe Gallery";other.mkdir(parents=True)
    (other/"demo-isolation-receipt.json").write_text(json.dumps(good))
    assert not collect()["demoRealStateUnchanged"],"do not combine different application containers"
    (other/"demo-isolation-receipt.json").unlink()
    (app/"diagnostics.txt").write_text("\n".join("2026-01-01T00:00:00Z "+e for e in events+["action.slide.direct"]))
    gates=collect(); assert gates["demoRealStateUnchanged"] and not gates["actionSlideActualCancelThenCommit"]
print("PASS 15 actual collector cases: exact demo booleans mandatory, missing/false/malformed/duplicate rejected; old action gate still rejects duplicate dispatch.")

"""Portable transliteration of the production Swift directional expressions; native fixture is separate."""
import math
from pathlib import Path
import re
import sys

source = (Path(sys.argv[1]) if len(sys.argv) > 1 else
          Path(__file__).resolve().parents[1] / "SwipeGallery/GalleryDragSelection.swift").read_text()


def body(name):
    return source.split("static func " + name + "(", 1)[1].split("\n    }", 1)[0]


def result(block, **values):
    swift = block.split("return ", 1)[1].splitlines()[0]
    expression = (swift.replace("horizontal.isFinite", "isfinite(horizontal)")
                  .replace("vertical.isFinite", "isfinite(vertical)")
                  .replace("&&", " and ").replace("||", " or ").replace("!", " not "))
    return bool(eval(expression, {"__builtins__": {}}, values))


def horizontal_intent(x, y):
    owner = "acceptsSelectionDirection" if "static func acceptsSelectionDirection(" in source else "startsSelection"
    return result(body(owner), horizontal=x, vertical=y, isfinite=math.isfinite)


def handoff(dx, dy):
    x, y = abs(dx), abs(dy)
    return result(body("yieldsToScroll"), horizontal=x, vertical=y,
                  travel=math.hypot(x, y), lateral=horizontal_intent(x, y), isfinite=math.isfinite)


cases = [
    ("selected tile: slight right drift", handoff(11, -10)),
    ("unselected tile: slight left drift", handoff(-11, -10)),
    ("thumb can scroll downward in diagonal band", handoff(-9, 8)),
    ("vertical path yields by five points, up", handoff(1, -5)),
    ("vertical path yields by five points, down", handoff(3, 5)),
    ("balanced diagonal yields early", handoff(5, 5)),
    ("rest jitter is unclassified", not handoff(1, 3)),
    ("short near-diagonal stays undecided", not handoff(6, 5)),
    ("established horizontal remains selection", not handoff(10, -5) and horizontal_intent(10, 5)),
    ("left selection has the same cutoff", not handoff(-10, -8) and horizontal_intent(10, 8)),
    ("invalid touch cannot classify", not handoff(float("nan"), 10)),
    ("ambiguous direction never selects", not horizontal_intent(11, 10)),
    ("native dependency can still release early", "state = .failed" in source and
     "if GalleryDragGrid.yieldsToScroll(translation: translation)" in source and
     "target.panGestureRecognizer.require(toFail: self.pan)" in source),
]
for name, passed in cases:
    if not passed:
        print("FAIL:", name)
print(f"{sum(passed for _, passed in cases)}/{len(cases)} scroll-intent policy checks")
sys.exit(not all(passed for _, passed in cases))

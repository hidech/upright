"""Coach: concrete framing feedback, never the same sentence on a loop."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from coach import Coach, framing, visible_parts  # noqa: E402


def lm_with(parts_visible):
    from coach import PARTS
    lm = [(0.5, 0.5, 0.0)] * 33
    lm = list(lm)
    for p in parts_visible:
        for i in PARTS[p]:
            lm[i] = (0.5, 0.5, 0.9)
    return lm


def test_visible_parts():
    assert visible_parts(None) == set()
    assert visible_parts(lm_with(["head", "shoulders"])) == {"head", "shoulders"}
    off = lm_with(["knees"])
    off[25] = (1.4, 0.5, 0.9)  # outside the image
    off[26] = (1.4, 0.5, 0.9)
    assert "knees" not in visible_parts(off)


def test_framing_names_what_is_missing():
    k, t = framing({"head", "shoulders"})
    assert "head and shoulders" in t and "hips, knees and feet" in t and "Step back" in t
    assert framing(set())[0] == "nobody"
    assert framing({"head", "shoulders", "hips", "knees", "feet"})[0] == "full"
    k, t = framing({"hips", "knees", "feet"})
    assert "not your head or shoulders" in t
    assert "rodillas" in framing({"head"}, "es")[1]


class Clock:
    t = 0.0

    def __call__(self):
        return self.t


def test_coach_speaks_on_change_not_on_loop():
    c = Clock()
    co = Coach(clock=c, settle=1.0, remind=25)
    said = []
    for i in range(600):  # 60 s in bed: only the head is visible
        c.t = i / 10
        s = co.update({"head"})
        if s:
            said.append((c.t, s))
    # first after settling, then at most one reminder every 25 s, and never twice in a row the same text quickly
    assert 1 <= len(said) <= 3
    assert all(b[0] - a[0] >= 25 for a, b in zip(said, said[1:]))
    # the situation changes: it says the new thing after settling
    out = None
    for i in range(30):
        c.t += 0.1
        out = co.update({"head", "shoulders", "hips", "knees", "feet"}) or out
    assert out and "whole body" in out


def test_summary_reasons():
    co = Coach(clock=Clock())
    for _ in range(100):
        co.update(set())
    assert "couldn't see anyone" in co.summary(0, 5)
    co = Coach(clock=Clock())
    for _ in range(100):
        co.update({"head", "shoulders", "hips"})
    s = co.summary(0, 5)
    assert "knees" in s or "feet" in s

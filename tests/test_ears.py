"""Ears: only questions, only new lines, never while upright itself is speaking."""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from squats import Ears  # noqa: E402


class FakeVoice:
    def __init__(self, busy=False):
        self._busy = busy

    def busy(self):
        return self._busy


def test_ears(tmp_path):
    f = tmp_path / "heard.txt"
    f.write_text("old question can you see me\n")
    e = Ears(str(f))
    v = FakeVoice()
    assert e.questions(v) == []                      # what was there before does not count
    with open(f, "a") as h:
        h.write("good morning\n")                    # not a question
    assert e.questions(v) == []
    with open(f, "a") as h:
        h.write("Can you see me now?\n")
    assert e.questions(v) == ["Can you see me now?"]
    with open(f, "a") as h:
        h.write("I can see your head\n")             # upright talking, heard by the mic
    assert e.questions(FakeVoice(busy=True)) == []
    e.mute(v, tail=5)
    with open(f, "a") as h:
        h.write("how many\n")
    assert e.questions(v) == []                      # right after upright spoke: ignored
    e.quiet_until = time.monotonic() - 1
    with open(f, "a") as h:
        h.write("how many do I have\n")
    assert e.questions(v) == ["how many do I have"]

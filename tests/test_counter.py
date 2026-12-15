"""Squat counter tests with synthetic landmark sequences (no camera, no MediaPipe)."""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from squats import Counter, angle  # noqa: E402


def pose(knee_angle, drop, legs_vis=0.9, x0=0.5, scale=1.0):
    """Side view: shoulder on top, hip, knee, ankle."""
    torso = 0.25 * scale
    thigh = 0.22 * scale
    shin = 0.22 * scale
    ankle = (x0, 0.95)
    knee = (x0, ankle[1] - shin)
    # hip at "thigh" distance from the knee, at the requested angle with the shin
    a = math.radians(180 - knee_angle)
    hip = (knee[0] - thigh * math.sin(a), knee[1] - thigh * math.cos(a))
    shoulder = (hip[0], hip[1] - torso)
    lm = [(0.5, 0.1, 0.9)] * 33
    for i, p in ((11, shoulder), (12, shoulder), (23, hip), (24, hip)):
        lm[i] = (p[0], p[1], 0.95)
    for i, p in ((25, knee), (26, knee), (27, ankle), (28, ankle)):
        lm[i] = (p[0], p[1], legs_vis)
    return lm


def sequence(c, angles, **kw):
    return sum(c.update(pose(a, 0, **kw)) for a in angles)


def rep(lowest=70, steps=10):
    down = [175 - (175 - lowest) * i / steps for i in range(steps + 1)]
    return [175] * 5 + down + down[::-1] + [175] * 5


def test_angle():
    assert abs(angle((0, 1), (0, 0), (1, 0)) - 90) < 1e-6
    assert abs(angle((0, 1), (0, 0), (0, -1)) - 180) < 1e-6
    assert angle((0, 0), (0, 0), (1, 1)) is None


def test_five_squats():
    c = Counter()
    assert sequence(c, rep() * 5) == 5 and c.reps == 5


def test_half_squat_does_not_count():
    c = Counter()
    sequence(c, rep(lowest=130) * 5)  # knee never goes below 110
    assert c.reps == 0


def test_going_down_without_coming_up_does_not_count():
    c = Counter()
    sequence(c, rep()[:16] + [70] * 50)
    assert c.reps == 0


def test_no_pose_does_not_count():
    c = Counter()
    for _ in range(100):
        c.update(None)
    assert c.reps == 0


def test_single_noisy_frame_does_not_count():
    c = Counter()
    sequence(c, ([175] * 10 + [60] + [175] * 10) * 5)  # the 3-frame median filters it out
    assert c.reps == 0


def test_legs_out_of_frame_counts_by_hip():
    c = Counter()
    sequence(c, rep(lowest=50) * 5, legs_vis=0.1)
    assert c.reps == 5, c.reps


def test_bent_knee_without_hip_drop_does_not_count():
    # e.g. lifting one leg: low knee angle, hip stays up
    c = Counter()
    for _ in range(5):
        for a in [175] * 5 + [80] * 8 + [175] * 5:
            lm = list(pose(175, 0))
            lm2 = pose(a, 0)
            lm[26] = lm2[26]
            lm[28] = lm2[28]
            c.update(lm)
    assert c.reps == 0, c.reps


def test_exact_count_with_long_standing():
    c = Counter()
    sequence(c, ([175] * 80 + rep()) * 3)
    assert c.reps == 3

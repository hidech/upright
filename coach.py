"""Coaching for the squat stage: what the camera sees, what to say, and the live preview window.

- `visible_parts(landmarks)`: which body parts are in frame (head, shoulders, hips, knees, feet).
- `Coach`: turns that into short, concrete spoken feedback ("I can see your head and shoulders, not your
  knees or feet. Step back.") that is only spoken when it changes, never the same sentence on a loop.
- `Preview`: a big window with the live (mirrored) camera, the skeleton, the squat count, the time left
  and the current instruction, so you can see yourself and fix the framing. OpenCV highgui, no new
  permission: the frames are the ones the camera app already gets.
"""
import time
import unicodedata

NOSE = 0
PARTS = {  # part -> landmark indices (any of them visible = part visible)
    "head": (0, 2, 5, 7, 8),
    "shoulders": (11, 12),
    "hips": (23, 24),
    "knees": (25, 26),
    "feet": (27, 28, 29, 30, 31, 32),
}
ORDER = ["head", "shoulders", "hips", "knees", "feet"]
# skeleton for the preview (MediaPipe Pose indices)
BONES = [(11, 12), (11, 13), (13, 15), (12, 14), (14, 16), (11, 23), (12, 24), (23, 24),
         (23, 25), (25, 27), (24, 26), (26, 28), (27, 31), (28, 32), (27, 29), (28, 30), (0, 11), (0, 12)]

NAMES = {
    "en": {"head": "head", "shoulders": "shoulders", "hips": "hips", "knees": "knees", "feet": "feet"},
    "es": {"head": "cabeza", "shoulders": "hombros", "hips": "cadera", "knees": "rodillas", "feet": "pies"},
}


def visible_parts(lm, vis=0.5):
    """lm: list of (x, y, visibility) or None. Returns the set of visible parts."""
    if not lm:
        return set()
    seen = set()
    for part, idx in PARTS.items():
        for i in idx:
            x, y, v = lm[i]
            if v >= vis and -0.02 <= x <= 1.02 and -0.02 <= y <= 1.02:
                seen.add(part)
                break
    return seen


def _join(words, lang):
    if not words:
        return ""
    if len(words) == 1:
        return words[0]
    last = " and " if lang == "en" else " y "
    return ", ".join(words[:-1]) + last + words[-1]


def framing(parts, lang="en"):
    """(key, sentence): what is wrong with the framing, or ('full', ...) when the whole body is visible."""
    n = NAMES.get(lang, NAMES["en"])
    es = lang == "es"
    if not parts:
        return "nobody", ("No veo a nadie. Párate frente a la laptop, a dos pasos." if es else
                          "I can't see anyone. Stand in front of the laptop, about two steps back.")
    if {"shoulders", "hips", "knees", "feet"} <= parts:
        return "full", ("Te veo de cuerpo entero. Ahora las sentadillas: baja hasta que los muslos queden "
                        "paralelos al piso y vuelve a pararte." if es else
                        "I can see your whole body. Now squat: go down until your thighs are level, then stand up.")
    have = [n[p] for p in ORDER if p in parts]
    miss = [n[p] for p in ORDER if p not in parts]
    key = "missing:" + ",".join(p for p in ORDER if p not in parts)
    if parts <= {"hips", "knees", "feet"} and "head" not in parts and "shoulders" not in parts:
        return key, (f"Veo tus {_join(have, lang)}, pero no tu cabeza ni tus hombros. Aléjate o baja la pantalla."
                     if es else f"I can see your {_join(have, lang)}, but not your head or shoulders. "
                     "Step back or tilt the screen down.")
    if es:
        return key, f"Veo tu {_join(have, lang)}, pero no tus {_join(miss, lang)}. Aléjate un paso más."
    return key, f"I can see your {_join(have, lang)}, but not your {_join(miss, lang)}. Step back a bit more."


def progress(reps, goal, lang="en"):
    left = goal - reps
    if lang == "es":
        return f"Llevas {reps} de {goal}." + (f" Faltan {left}." if left > 0 else "")
    return f"{reps} of {goal}." + (f" {left} to go." if left > 0 else "")


class Coach:
    """Decides what to say. Rules: speak when the situation changes (after it is stable for `settle` s);
    if it does not change, remind at most every `remind` s and never the exact same sentence twice in a row."""

    def __init__(self, lang="en", settle=1.5, remind=25.0, clock=time.monotonic):
        self.lang = lang
        self.settle = settle
        self.remind = remind
        self.clock = clock
        self.key = None          # current situation
        self.key_since = None
        self.said_key = None     # last situation spoken about
        self.said_at = -1e9
        self.last_text = None
        self.said_text_at = {}   # sentence -> when it was last said (no repeats within `remind`)
        self.text = ""           # current instruction (shown on screen)
        self.min_angle = None    # deepest knee angle since the last rep (for "go lower")
        self.stats = {"nobody": 0, "full": 0, "partial": 0, "frames": 0}
        self.missing_count = {p: 0 for p in ORDER}

    def on_rep(self):
        self.min_angle = None

    def update(self, parts, angle=None, reps=0, goal=5):
        """Call once per frame. Returns a sentence to speak now, or None."""
        now = self.clock()
        key, text = framing(parts, self.lang)
        self.stats["frames"] += 1
        self.stats["nobody" if key == "nobody" else "full" if key == "full" else "partial"] += 1
        if key != "nobody":
            for p in ORDER:
                if p not in parts:
                    self.missing_count[p] += 1
        if key == "full" and angle is not None:
            self.min_angle = angle if self.min_angle is None else min(self.min_angle, angle)
        if key == "full" and self.said_key == "full" and now - self.said_at > 12 and self.min_angle is not None:
            # in frame for a while, no rep: is it too shallow?
            if self.min_angle > 100:
                key = "shallow"
                text = ("Te estás agachando, pero no lo suficiente. Baja más, hasta que las rodillas doblen bien."
                        if self.lang == "es" else
                        "You're bending, but not deep enough. Go lower, until your knees bend all the way.")
        self.text = text
        if key != self.key:
            self.key, self.key_since = key, now
            return None
        if now - self.key_since < self.settle:
            return None
        if key != self.said_key or now - self.said_at >= self.remind:
            if now - self.said_text_at.get(text, -1e9) < self.remind:
                return None
            self.said_key, self.said_at, self.last_text = key, now, text
            self.said_text_at[text] = now
            if key == "shallow":
                self.min_angle = None  # judge the next attempts fresh
            return text
        return None

    def summary(self, reps, goal):
        """One sentence for the end of an attempt that did not reach the goal: the main reason."""
        es = self.lang == "es"
        f = max(1, self.stats["frames"])
        n = NAMES.get(self.lang, NAMES["en"])
        if self.stats["nobody"] / f > 0.7:
            return (f"Conté {reps} de {goal}. Casi todo el tiempo no vi a nadie frente a la cámara."
                    if es else f"I counted {reps} of {goal}. Most of the time I couldn't see anyone in front of the camera.")
        if self.stats["full"] / f < 0.3:
            worst = max(ORDER, key=lambda p: self.missing_count[p])
            return (f"Conté {reps} de {goal}. Casi todo el tiempo no vi tus {n[worst]}: aléjate más de la laptop."
                    if es else f"I counted {reps} of {goal}. Most of the time I couldn't see your {n[worst]}: "
                    "step further back from the laptop.")
        return (f"Conté {reps} de {goal}. Te vi bien, pero no conté una sentadilla completa: baja hasta que los muslos "
                "queden paralelos al piso y vuelve a pararte del todo."
                if es else f"I counted {reps} of {goal}. I could see you, but I did not see a full squat: go down until "
                "your thighs are level, then stand all the way up.")

    def answer(self, question, parts, reps, goal):
        """Rule-based reply to a spoken question ("can you see me?", "how many?")."""
        q = (question or "").lower()
        es = self.lang == "es"
        if any(w in q for w in ("how many", "count", "cuántas", "cuantas", "llevo")):
            return progress(reps, goal, self.lang)
        if any(w in q for w in ("time", "tiempo")):
            return None  # the caller knows the time left
        return framing(parts, self.lang)[1]


def bring_to_front(level=3):
    """Put this process's windows above everything (NSFloatingWindowLevel = 3) and activate it.
    OpenCV's WND_PROP_TOPMOST does nothing on macOS, so this talks to AppKit through the ObjC runtime
    (no PyObjC needed). Returns the window levels, [] if it could not."""
    import ctypes
    import ctypes.util
    objc = ctypes.cdll.LoadLibrary(ctypes.util.find_library("objc"))
    objc.objc_getClass.restype = ctypes.c_void_p
    objc.objc_getClass.argtypes = [ctypes.c_char_p]
    objc.sel_registerName.restype = ctypes.c_void_p
    objc.sel_registerName.argtypes = [ctypes.c_char_p]

    def msg(obj, sel, *args, restype=ctypes.c_void_p, argtypes=()):
        f = ctypes.CFUNCTYPE(restype, ctypes.c_void_p, ctypes.c_void_p, *argtypes)(("objc_msgSend", objc))
        return f(obj, objc.sel_registerName(sel), *args)

    app = msg(objc.objc_getClass(b"NSApplication"), b"sharedApplication")
    if not app:
        return []
    msg(app, b"activateIgnoringOtherApps:", True, restype=None, argtypes=(ctypes.c_bool,))
    wins = msg(app, b"windows")
    levels = []
    for i in range(msg(wins, b"count", restype=ctypes.c_ulong)):
        w = msg(wins, b"objectAtIndex:", i, argtypes=(ctypes.c_ulong,))
        msg(w, b"setLevel:", level, restype=None, argtypes=(ctypes.c_long,))
        msg(w, b"orderFrontRegardless", restype=None)
        levels.append(msg(w, b"level", restype=ctypes.c_long))
    return levels


class Preview:
    """Live camera window. Never raises: if the window cannot be shown, it just turns itself off."""

    W, H = 1280, 720

    def __init__(self, title="Upright", snapshot_dir=None, snapshot_every=5.0):
        self.ok = False
        self.title = title
        self.snap_dir = snapshot_dir
        self.snap_every = snapshot_every
        self.snap_at = 0.0
        self.fronted = 0.0
        try:
            import cv2
            self.cv2 = cv2
            cv2.namedWindow(title, cv2.WINDOW_NORMAL)
            cv2.resizeWindow(title, self.W, self.H)
            try:
                cv2.setWindowProperty(title, cv2.WND_PROP_TOPMOST, 1)
            except Exception:
                pass
            self.ok = True
        except Exception as e:
            print(f"[preview] off: {e}", flush=True)

    def show(self, rgb, lm, parts, reps, goal, left_s, text, listening=False, heard=None):
        if not self.ok:
            return
        try:
            cv2 = self.cv2
            img = cv2.cvtColor(rgb, cv2.COLOR_RGB2BGR)
            img = cv2.flip(img, 1)  # mirror: move left, the image moves left
            img = cv2.resize(img, (self.W, self.H))
            if lm:
                pts = {}
                for i, (x, y, v) in enumerate(lm):
                    if v >= 0.5:
                        pts[i] = (int((1 - x) * self.W), int(y * self.H))
                for a, b in BONES:
                    if a in pts and b in pts:
                        cv2.line(img, pts[a], pts[b], (80, 230, 120), 5, cv2.LINE_AA)
                for i, p in pts.items():
                    if i > 10 or i == 0:
                        cv2.circle(img, p, 8, (255, 255, 255), -1, cv2.LINE_AA)
            # top bar: count + time
            over = img.copy()
            cv2.rectangle(over, (0, 0), (self.W, 120), (20, 16, 11), -1)
            cv2.rectangle(over, (0, self.H - 150), (self.W, self.H), (20, 16, 11), -1)
            img = cv2.addWeighted(over, 0.72, img, 0.28, 0)
            cv2.putText(img, f"SQUATS {reps} / {goal}", (30, 85), cv2.FONT_HERSHEY_DUPLEX, 2.4,
                        (61, 209, 255) if reps < goal else (120, 230, 120), 4, cv2.LINE_AA)
            m, s = divmod(max(0, int(left_s)), 60)
            cv2.putText(img, f"{m}:{s:02d} left", (self.W - 330, 85), cv2.FONT_HERSHEY_DUPLEX, 1.8,
                        (255, 255, 255), 3, cv2.LINE_AA)
            # body checklist
            x = 30
            for p in ORDER:
                on = p in parts
                color = (120, 230, 120) if on else (90, 90, 235)
                cv2.circle(img, (x + 12, self.H - 118), 11, color, -1, cv2.LINE_AA)
                cv2.putText(img, p.upper(), (x + 32, self.H - 108), cv2.FONT_HERSHEY_SIMPLEX, 0.85,
                            (255, 255, 255), 2, cv2.LINE_AA)
                x += 40 + 22 * len(p)
            if listening:
                cv2.putText(img, "LISTENING - ask: can you see me?", (self.W - 520, self.H - 108),
                            cv2.FONT_HERSHEY_SIMPLEX, 0.75, (200, 200, 200), 2, cv2.LINE_AA)
            # instruction, wrapped in two lines
            for k, line in enumerate(_wrap(heard and f'You: "{heard}"  ->  {text}' or text, 62)[:2]):
                cv2.putText(img, line, (30, self.H - 62 + 40 * k), cv2.FONT_HERSHEY_SIMPLEX, 1.15,
                            (255, 255, 255), 2, cv2.LINE_AA)
            cv2.imshow(self.title, img)
            cv2.waitKey(1)
            if time.monotonic() - self.fronted > 10:  # on top at once, and again if something covered it
                self.fronted = time.monotonic()
                try:
                    lv = bring_to_front()
                    if self.fronted and not getattr(self, "_logged", False):
                        print(f"[preview] on top (window levels {lv})", flush=True)
                        self._logged = True
                except Exception as e:
                    print(f"[preview] could not bring it to the front: {e}", flush=True)
            now = time.monotonic()
            if self.snap_dir and now - self.snap_at >= self.snap_every:
                self.snap_at = now
                cv2.imwrite(f"{self.snap_dir}/preview-{int(time.time())}.png", img)
        except Exception as e:
            print(f"[preview] off: {e}", flush=True)
            self.ok = False

    def close(self):
        if self.ok:
            try:
                self.cv2.destroyAllWindows()
                self.cv2.waitKey(1)
            except Exception:
                pass


def _ascii(s):  # OpenCV fonts have no accents
    return unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode()


def _wrap(text, width):
    text = _ascii(text)
    words, lines, cur = text.split(), [], ""
    for w in words:
        if len(cur) + len(w) + 1 > width and cur:
            lines.append(cur)
            cur = w
        else:
            cur = (cur + " " + w).strip()
    if cur:
        lines.append(cur)
    return lines

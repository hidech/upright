#!/usr/bin/env python3
"""Count squats with the Mac camera (or a test video) using MediaPipe Pose.

Exit codes (also written to the --result JSON):
  0 = did the N squats
  2 = did not reach N within the time limit
  3 = HARD camera failure: no camera device (ffmpeg exits without frames), MediaPipe error, crash
  5 = SOFT camera failure: covered / black image, camera stuck without frames (lid closed), frozen
      (upright.sh just retries a soft failure with the siren: covering the camera is never a way out)
Any unexpected error ends in 3, never in 0.
"""
import argparse
import json
import math
import os
import queue
import re
import shutil
import signal
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
WORDS = {
    "en": ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"],
    "es": ["una", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve", "diez"],
}
DONE_WORD = {"en": "... done", "es": "... listo"}
NOT_SEEN = {"en": "I can't see you. Step back from the laptop so your whole body is visible.",
            "es": "No te veo. Aléjate un poco de la laptop, que se te vea de cuerpo entero."}
NO_KNEES = {"en": "I can't see your knees. Step back so your legs are visible too.",
            "es": "No veo tus rodillas. Aléjate un poco, que se te vean las piernas."}

# MediaPipe Pose landmark indices
SHOULDER_L, SHOULDER_R, HIP_L, HIP_R, KNEE_L, KNEE_R, ANKLE_L, ANKLE_R = 11, 12, 23, 24, 25, 26, 27, 28


def find_ffmpeg():
    for c in (os.environ.get("UPRIGHT_FFMPEG"), shutil.which("ffmpeg"), "/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"):
        if c and os.path.exists(c):
            return c
    return "ffmpeg"


def pick_camera(ffmpeg):
    """Camera by NAME (never an iPhone Continuity Camera by accident). UPRIGHT_CAMERA wins; else the first
    built-in looking device ("MacBook", "FaceTime", "Built-in"); else device 0."""
    name = os.environ.get("UPRIGHT_CAMERA", "").strip()
    if name:
        return name
    try:
        out = subprocess.run([ffmpeg, "-hide_banner", "-f", "avfoundation", "-list_devices", "true", "-i", ""],
                             capture_output=True, text=True, timeout=10).stderr
    except Exception:
        return "0"
    video = out.split("audio devices")[0]
    names = re.findall(r"\[\d+\] (.+)", video)
    for n in names:
        if re.search(r"MacBook|FaceTime|Built-in", n, re.I):
            return n.strip()
    return "0"


def angle(a, b, c):
    """Angle at b (degrees) between b->a and b->c. a, b, c: 2D or 3D tuples."""
    ba = [x - y for x, y in zip(a, b)]
    bc = [x - y for x, y in zip(c, b)]
    na = math.sqrt(sum(v * v for v in ba))
    nc = math.sqrt(sum(v * v for v in bc))
    if na < 1e-9 or nc < 1e-9:
        return None
    cos = sum(x * y for x, y in zip(ba, bc)) / (na * nc)
    return math.degrees(math.acos(max(-1.0, min(1.0, cos))))


class Counter:
    """State machine: UP -> DOWN (knee < down and hip dropped) -> UP (knee > up) = 1 rep.

    Per frame it receives 33 landmarks (x, y, visibility) in normalized image coordinates (y grows
    downward) and, optionally, the 33 "world" landmarks (x, y, z in meters).
    The knee angle is 2D by default (on 6 test videos 2D was right; 3D "world" over/under-counted because
    standing reads ~150-160 degrees). It also requires the hip to drop (relative to torso length).
    Anti-cheat rules (a half squat, a hip-only bob or a tilted camera must not count):
      - the knee (hip, knee and ankle of at least one leg) must be visible: no knee, no rep;
      - down means knee angle < `down` (100) AND hip dropped; up again means knee angle > `up` (160);
      - at least `min_down_s` seconds below and `min_rep_s` seconds between two reps (frame based, so
        it works the same live and on a test video).
    """

    def __init__(self, down=100.0, up=160.0, drop_min=0.20, drop_up=0.15, vis=0.5, ref_window=60,
                 smoothing=3, fps=10, min_down_s=0.4, min_rep_s=1.2):
        self.down = down
        self.up = up
        self.drop_min = drop_min
        self.drop_up = drop_up
        self.vis = vis
        self.ref_window = ref_window
        self.smoothing = smoothing
        self.min_down = max(1, int(round(min_down_s * fps)))
        self.min_rep = max(1, int(round(min_rep_s * fps)))
        self.reps = 0
        self.state = "up"
        self.n = 0                 # frames seen (with or without pose)
        self._down_at = None       # frame where the current "down" started
        self._last_rep_at = None   # frame of the last counted rep
        self._angles = []
        self._ref = []  # recent hip_y values for the "standing" reference
        self._torsos = []
        self.last = {}

    def _knee(self, lm, world):
        angles = []
        for hip, knee, ankle in ((HIP_L, KNEE_L, ANKLE_L), (HIP_R, KNEE_R, ANKLE_R)):
            if min(lm[hip][2], lm[knee][2], lm[ankle][2]) < self.vis:
                continue
            if world is not None:
                a = angle(world[hip][:3], world[knee][:3], world[ankle][:3])
            else:
                a = angle(lm[hip][:2], lm[knee][:2], lm[ankle][:2])
            if a is not None:
                angles.append(a)
        if not angles:
            return None
        return min(angles)  # the more bent leg

    def update(self, lm, world=None):
        """Return True if a squat was completed on this frame."""
        self.n += 1
        if lm is None:
            self.last = {"pose": False}
            return False
        if min(lm[SHOULDER_L][2], lm[SHOULDER_R][2], lm[HIP_L][2], lm[HIP_R][2]) < 0.3:
            self.last = {"pose": False}
            return False
        shoulder_y = (lm[SHOULDER_L][1] + lm[SHOULDER_R][1]) / 2
        shoulder_x = (lm[SHOULDER_L][0] + lm[SHOULDER_R][0]) / 2
        hip_y = (lm[HIP_L][1] + lm[HIP_R][1]) / 2
        hip_x = (lm[HIP_L][0] + lm[HIP_R][0]) / 2
        torso = math.hypot(shoulder_x - hip_x, shoulder_y - hip_y)
        if torso < 1e-3:
            self.last = {"pose": False}
            return False

        ang = self._knee(lm, world)
        if ang is not None:
            self._angles.append(ang)
            self._angles = self._angles[-self.smoothing:]
            ang_s = sorted(self._angles)[len(self._angles) // 2]  # median
        else:
            self._angles = []
            ang_s = None

        # "standing" reference: highest hip (smallest y) in the recent window; torso = recent upper quartile
        self._ref.append(hip_y)
        self._ref = self._ref[-self.ref_window:]
        self._torsos.append(torso)
        self._torsos = self._torsos[-self.ref_window:]
        torso_ref = sorted(self._torsos)[len(self._torsos) * 3 // 4]  # standing, the torso looks longer
        drop = (hip_y - min(self._ref)) / torso_ref

        new = False
        if ang_s is None:
            # no visible knee: nothing counts (a hip-only bob or a tilted camera is not a squat)
            pass
        elif self.state == "up":
            if ang_s < self.down and drop > self.drop_min:
                self.state = "down"
                self._down_at = self.n
        elif ang_s > self.up and drop < self.drop_up + 0.15:
            long_enough = self.n - self._down_at >= self.min_down
            spaced = self._last_rep_at is None or self.n - self._last_rep_at >= self.min_rep
            self.state = "up"
            if long_enough and spaced:
                self.reps += 1
                self._last_rep_at = self.n
                new = True
        self.last = {"pose": True, "knees": ang_s is not None,
                     "ang": None if ang_s is None else round(ang_s, 1),
                     "drop": round(drop, 3), "state": self.state}
        return new


# ---------------------------------------------------------------- voice

class Voice:
    def __init__(self, silent, voice=None):
        self.silent = silent
        self.voice = voice
        self.proc = None

    def busy(self):
        return self.proc is not None and self.proc.poll() is None

    def say(self, text, wait=False, priority=False):
        """Never blocks the camera loop: if something is still being said, a normal message is skipped
        (returns False) and a priority one (the squat count) cuts it off."""
        if self.silent:
            print(f"[voice, silent] {text}", flush=True)
            return True
        if self.busy():
            if not priority:
                return False
            try:
                self.proc.terminate()
            except Exception:
                pass
        try:
            cmd = ["/usr/bin/say", "-r", "190", text]
            if self.voice:
                cmd[1:1] = ["-v", self.voice]
            self.proc = subprocess.Popen(cmd)
            if wait:
                self.proc.wait(timeout=20)
        except Exception as e:
            print(f"[voice] error: {e}", flush=True)
        return True


# ---------------------------------------------------------------- capture

class Capture:
    """ffmpeg -> rgb24 rawvideo on stdout. Source: the camera (by name) or a video file (tests)."""

    def __init__(self, ffmpeg, width, height, fps, video=None, real_time=True, mode=0, camera="0"):
        self.width, self.height, self.fps = width, height, fps
        self.size = width * height * 3
        cmd = [ffmpeg, "-hide_banner", "-loglevel", "error", "-nostdin"]
        if video:
            if real_time:
                cmd += ["-re"]
            cmd += ["-i", video]
        else:
            cmd += ["-f", "avfoundation"]
            if mode == 0:
                cmd += ["-framerate", "30", "-video_size", "1280x720"]
            elif mode == 1:
                cmd += ["-framerate", "30"]
            cmd += ["-i", f"{camera}:none"]
        cmd += ["-an", "-vf", f"fps={fps},scale={width}:{height}", "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1"]
        self.cmd = cmd
        self.err = []
        self.q = queue.Queue(maxsize=4)
        self.ended = False
        self.drop_old = not (video and not real_time)  # offline: never drop frames
        self.p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, stdin=subprocess.DEVNULL,
                                  start_new_session=True)
        threading.Thread(target=self._read, daemon=True).start()
        threading.Thread(target=self._read_err, daemon=True).start()

    def _read(self):
        try:
            while True:
                buf = self.p.stdout.read(self.size)
                if not buf or len(buf) < self.size:
                    break
                if self.drop_old and self.q.full():
                    try:
                        self.q.get_nowait()  # keep the newest frame
                    except queue.Empty:
                        pass
                self.q.put(buf)
        finally:
            self.ended = True

    def _read_err(self):
        for line in self.p.stderr:
            self.err.append(line.decode("utf-8", "replace").rstrip())
            self.err = self.err[-30:]

    def frame(self, timeout):
        try:
            return self.q.get(timeout=timeout)
        except queue.Empty:
            return None

    def close(self):
        try:
            os.killpg(self.p.pid, signal.SIGKILL)  # TERM is not always enough (ffmpeg stuck waiting for permission)
        except Exception:
            pass
        try:
            self.p.wait(timeout=3)
        except Exception:
            pass


class Ears:
    """Reads what you said from the file UprightListen (on-device speech recognition) appends to.
    Ignores what is heard while upright itself is speaking (and right after), so it never answers itself."""
    TRIGGERS = ("see me", "see my", "you see", "can you see", "am i", "how many", "how much", "count", "time",
                "left", "hello", "upright", "me ves", "ves", "cuántas", "cuantas", "llevo", "tiempo", "hola")

    def __init__(self, path):
        self.path = path
        self.pos = 0
        self.quiet_until = 0.0
        try:
            self.pos = os.path.getsize(path)  # only what is said from now on
        except OSError:
            pass

    def mute(self, voice, tail=1.5):
        self.quiet_until = time.monotonic() + tail
        self.voice = voice

    def questions(self, voice):
        try:
            with open(self.path, "r", encoding="utf-8", errors="replace") as f:
                f.seek(self.pos)
                data = f.read()
                self.pos = f.tell()
        except OSError:
            return []
        if not data:
            return []
        if voice.busy() or time.monotonic() < self.quiet_until:
            if voice.busy():
                self.quiet_until = time.monotonic() + 1.5
            return []  # probably our own voice
        out = []
        for line in data.splitlines():
            q = line.strip().lower()
            if q and any(t in q for t in self.TRIGGERS):
                out.append(line.strip())
        return out[-1:]


def lid_closed():
    """True if the MacBook lid is closed (then the camera gives an I/O error, not a hard failure)."""
    if os.environ.get("UPRIGHT_FAKE_LID") in ("closed", "open"):
        return os.environ["UPRIGHT_FAKE_LID"] == "closed"
    try:
        out = subprocess.run(["/usr/sbin/ioreg", "-r", "-k", "AppleClamshellState", "-d", "4"],
                             capture_output=True, text=True, timeout=5).stdout
        return '"AppleClamshellState" = Yes' in out
    except Exception:
        return False


def open_pose(model):
    import mediapipe as mp
    from mediapipe.tasks.python import BaseOptions, vision
    opts = vision.PoseLandmarkerOptions(
        base_options=BaseOptions(model_asset_path=model, delegate=BaseOptions.Delegate.CPU),
        running_mode=vision.RunningMode.VIDEO, num_poses=1,
        min_pose_detection_confidence=0.5, min_pose_presence_confidence=0.5, min_tracking_confidence=0.5)
    return mp, vision.PoseLandmarker.create_from_options(opts)


def run(args):
    voice = Voice(args.silent, args.voice)
    words = WORDS.get(args.lang, WORDS["en"])
    t0 = time.monotonic()
    res = {"code": 3, "reason": "start", "reps": 0, "frames": 0, "frames_with_pose": 0, "seconds": 0.0}

    try:
        mp, pose = open_pose(args.model)
    except Exception as e:
        res["reason"] = f"mediapipe: {e}"
        return res

    ffmpeg = find_ffmpeg()
    camera = "0" if args.video else pick_camera(ffmpeg)
    cap = None
    try:
        # open the camera: try modes until the first frame arrives
        first = None
        if not args.video and lid_closed():
            res.update(code=5, reason="the lid is closed (no camera): soft failure, retry")
            return res
        modes = [0] if args.video else [0, 1, 2]
        for mode in modes:
            cap = Capture(ffmpeg, args.width, args.height, args.fps, video=args.video, real_time=args.real_time,
                          mode=mode, camera=camera)
            limit = time.monotonic() + args.first_frame
            while time.monotonic() < limit:
                first = cap.frame(timeout=0.5)
                if first is not None or (cap.ended and cap.q.empty()):
                    break
            if first is not None:
                res["camera_mode"] = mode
                break
            err = " | ".join(cap.err[-4:])
            cap.close()
            res["reason"] = (f"no-frames (mode {mode}, {args.first_frame}s): "
                             f"{err or 'ffmpeg silent (stuck: permission or lid closed)'}")
            # if ffmpeg hung (did not exit), other modes will not help: it is permission or the lid.
            # That is SOFT (5): the camera exists, it just gives nothing (lid closed, covered, busy).
            if not cap.ended:
                res["code"] = 5
                break
        if first is None:
            if not args.video and lid_closed():  # closed while trying: not a broken camera
                res.update(code=5, reason="the lid is closed (no camera): soft failure, retry")
            return res

        import numpy as np
        from coach import Coach, Preview, visible_parts
        counter = Counter(fps=args.fps)
        coach = Coach(lang=args.lang)
        preview = Preview(snapshot_dir=args.snapshot_dir) if args.preview else None
        ears = Ears(args.listen) if args.listen else None
        heard, heard_until = None, 0.0
        start = time.monotonic()
        last_with_pose = start
        last_warning = start
        last_with_knees = start
        last_frame = start
        blacks = 0
        trace = open(args.trace, "w") if args.trace else None
        if trace:
            trace.write("t,frame,pose,ang,drop,state,reps\n")
        frame = first
        n = 0
        while True:
            now = time.monotonic()
            if now - start > args.limit:
                res.update(code=2, reason=f"time ({args.limit}s) with {counter.reps}/{args.goal}")
                break
            if frame is None:
                if cap.ended and cap.q.empty():
                    if args.video:
                        res.update(code=2, reason=f"end of video with {counter.reps}/{args.goal}")
                    else:
                        res.update(code=5, reason="the camera stopped sending frames: " + " | ".join(cap.err[-3:]))
                    break
                frame = cap.frame(timeout=0.5)
                if frame is None and not args.video and time.monotonic() - last_frame > args.first_frame:
                    res.update(code=5, reason=f"the camera froze (no frames for {args.first_frame}s)")
                    break
                continue
            last_frame = time.monotonic()
            n += 1
            arr = np.frombuffer(frame, dtype=np.uint8).reshape(args.height, args.width, 3)
            frame = None
            if arr.mean() < 6:
                blacks += 1
                if blacks >= args.fps * 10:
                    res.update(code=5, reason="black image for 10 s (lid closed or camera covered)")
                    break
            else:
                blacks = 0
            img = mp.Image(image_format=mp.ImageFormat.SRGB, data=np.ascontiguousarray(arr))
            ts = int(n * 1000 / args.fps)
            r = pose.detect_for_video(img, ts)
            lm = world = None
            if r.pose_landmarks:
                lm = [(p.x, p.y, p.visibility if p.visibility is not None else 1.0) for p in r.pose_landmarks[0]]
                if r.pose_world_landmarks and args.use_3d:
                    world = [(p.x, p.y, p.z) for p in r.pose_world_landmarks[0]]
            new = counter.update(lm, world)
            u = counter.last
            if u.get("pose"):
                res["frames_with_pose"] += 1
                last_with_pose = time.monotonic()
                if u.get("knees"):
                    last_with_knees = last_with_pose
            if trace:
                trace.write(f"{ts/1000:.2f},{n},{int(bool(u.get('pose')))},{u.get('ang','')},{u.get('drop','')},"
                            f"{u.get('state','')},{counter.reps}\n")
            parts = visible_parts(lm)
            tip = coach.update(parts, u.get("ang"), counter.reps, args.goal)
            if new:
                coach.on_rep()
                print(f"squat {counter.reps} (t={ts/1000:.1f}s)", flush=True)
                if counter.reps <= len(words):
                    voice.say(words[counter.reps - 1] + (DONE_WORD.get(args.lang, "") if counter.reps >= args.goal else ""),
                              priority=True)
                if counter.reps >= args.goal:
                    res.update(code=0, reason=f"{counter.reps} squats")
                    if preview:
                        preview.show(arr, lm, parts, counter.reps, args.goal, args.limit - (time.monotonic() - start),
                                     "Done!" if args.lang != "es" else "Listo")
                    break
            elif tip:
                print(f"coach: {tip}", flush=True)
                if not voice.say(tip):
                    coach.said_key = None  # was busy speaking: try again on a later frame
                else:
                    ears and ears.mute(voice)
            if ears:
                for q in ears.questions(voice):
                    left_s = int(args.limit - (time.monotonic() - start))
                    reply = coach.answer(q, parts, counter.reps, args.goal) or (
                        f"{left_s} seconds left." if args.lang != "es" else f"Quedan {left_s} segundos.")
                    print(f'heard: "{q}" -> {reply}', flush=True)
                    voice.say(reply, priority=True)
                    ears.mute(voice)
                    heard, heard_until = q, time.monotonic() + 5
            if preview:
                preview.show(arr, lm, parts, counter.reps, args.goal, args.limit - (time.monotonic() - start), coach.text,
                             listening=bool(ears), heard=heard if time.monotonic() < heard_until else None)
        if trace:
            trace.close()
        res["reps"] = counter.reps
        res["frames"] = n
        res["frames_full_body"] = coach.stats["full"]
        if res.get("code") != 0:
            res["feedback"] = coach.summary(counter.reps, args.goal)
        if preview:
            preview.close()
    except Exception as e:
        res.update(code=3, reason=f"error: {type(e).__name__}: {e}")
    finally:
        if cap is not None:
            cap.close()
        try:
            pose.close()
        except Exception:
            pass
        res["seconds"] = round(time.monotonic() - t0, 1)
    return res


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--video", help="test video instead of the camera")
    ap.add_argument("--real-time", action="store_true", help="with --video: read it at real speed")
    ap.add_argument("--goal", type=int, default=5)
    ap.add_argument("--limit", type=float, default=180, help="seconds to reach the goal")
    ap.add_argument("--first-frame", type=float, default=8, help="max seconds waiting for the first frame")
    ap.add_argument("--fps", type=int, default=10)
    ap.add_argument("--width", type=int, default=640)
    ap.add_argument("--height", type=int, default=360)
    ap.add_argument("--model", default=os.path.join(HERE, "models", "pose_landmarker_full.task"))
    ap.add_argument("--result", help="output JSON file")
    ap.add_argument("--trace", help="per-frame CSV (debugging)")
    ap.add_argument("--lang", default="en", choices=sorted(WORDS))
    ap.add_argument("--voice", default=None, help="macOS voice for counting (say -v '?')")
    ap.add_argument("--silent", action="store_true")
    ap.add_argument("--preview", action="store_true", help="show the live camera window (skeleton, count, tips)")
    ap.add_argument("--snapshot-dir", default=None, help="with --preview: save the window as PNG every 5 s")
    ap.add_argument("--listen", default=None, help="file UprightListen appends what you say to (voice questions)")
    ap.add_argument("--use-3d", action="store_true",
                    help="knee angle from world landmarks (worse in tests: standing reads ~155, not ~175)")
    args = ap.parse_args()
    if os.environ.get("UPRIGHT_SILENT") == "1":
        args.silent = True
    try:
        res = run(args)
    except BaseException as e:  # nothing ends in 0 by accident
        res = {"code": 3, "reason": f"fatal: {type(e).__name__}: {e}", "reps": 0}
    print(json.dumps(res, ensure_ascii=False), flush=True)
    if args.result:
        tmp = args.result + ".tmp"
        with open(tmp, "w") as f:
            json.dump(res, f, ensure_ascii=False)
        os.replace(tmp, args.result)
    sys.exit(res.get("code", 3))


if __name__ == "__main__":
    main()

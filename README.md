<div align="center">

<img src="assets/logo.svg" width="112" alt="upright logo: an arrow rising out of a sunrise, with sound waves">

# upright

**The macOS alarm that only stops once you're actually up.**<br>
A siren you can't sleep through, a code you have to read, **5 squats counted on camera**,
and a "still awake?" check 5 minutes later. Runs locally. Nothing is recorded or uploaded.

[![License: MIT](https://img.shields.io/badge/license-MIT-FFD166?labelColor=0B1024)](LICENSE)
![macOS 13+, tested on 27](https://img.shields.io/badge/macOS-13%2B%20%C2%B7%20tested%20on%2027-FF7A3D?labelColor=0B1024)
![MediaPipe Pose](https://img.shields.io/badge/pose-MediaPipe-c9c2e0?labelColor=0B1024)
![Tests](https://img.shields.io/badge/e2e-silent%2C%20no%20camera-8BD3A0?labelColor=0B1024)

[Quickstart](#quickstart) · [How it works](#how-it-works) · [What works today](#what-works-today) · [The science](#the-science-and-its-limits) · [Help](#getting-help) · [Español](README.es.md)

<img src="assets/social-preview.png" width="760" alt="upright: 520 Hz siren, type the code, 5 squats on camera, still awake?">

</div>

## Why

- **Waking up isn't the hard part. Staying up is.** You can type a code half-asleep and crawl back to bed. Standing up and moving is what the evidence points to for shaking off sleep inertia, so that is what turns upright off.
- **Your laptop already has everything:** speakers, a camera, a scheduler. No new gadget, no subscription, no account.
- **Private by design.** The camera frames go straight into MediaPipe Pose on your Mac and are thrown away. Nothing is saved, nothing leaves the machine.

## How it works

```
 launchd (7:00) ─► SIREN + VOICE ──type the 6-digit code──► 5 SQUATS ON CAMERA ──counted──► wait 5 min
                   520 Hz T3 / warble                         │ no camera / permission denied     │
                                                              └──► PLAN B: 10 codes, 1 per minute ►│
                                                                                                  ▼
            done for today ◄──── yes ──── "STILL AWAKE?" (4-digit code, 60 s) ── no answer ──► siren, squats again
            (later alarms stay silent)
```

- **Siren**: alternates a 520 Hz square wave in the T3 pattern (ISO 8201) with a 200-1600 Hz warble, at full volume (unmuted), with a voice calling your name and telling you the time. Everything is in English by default, spoken by the most natural English voice installed (a Premium or Enhanced voice if you downloaded one, else Samantha); Spanish is one setting away (`LANGUAGE="es"`).
- **Code**: a random 6-digit code in a dialog. The siren keeps going until you type it.
- **Squats**: a tiny ad-hoc-signed helper app asks for camera permission once, then MediaPipe Pose tracks hips, knees and ankles. A rep counts only when **a knee is visible**, it bends below **100 degrees** while the hip drops, and you stand back up above **160 degrees**, with a minimum time down (0.4 s) and between reps (1.2 s). Half squats, a hip-only bob with the legs out of frame, tilting the camera, lifting one leg or a single noisy frame don't count.
- **You see what it sees**: a big window opens on top with the live (mirrored) camera, your skeleton, `SQUATS 2 / 5`, the time left, a HEAD / SHOULDERS / HIPS / KNEES / FEET checklist and the current instruction. No new permission: it is the same frames the camera app already gets.
- **Concrete feedback, not a loop**: the voice says what is actually wrong ("I can see your head and shoulders, but not your hips, knees and feet. Step back a bit more."), only when that changes (at most a reminder every 25 s), and "you're bending, but not deep enough" when you are in frame but the reps don't count. If an attempt fails it says why ("Most of the time I couldn't see your feet") before the siren comes back.
- **Talk to it (optional, 100% local)**: ask "can you see me?", "how many?" or "how much time?" during the squats and it answers from what the camera sees. Speech is recognized on your Mac only (Apple's on-device recognition; it refuses to use the network). Off until you run `scripts/voice_setup.sh` once while awake and allow the microphone and speech recognition, so no permission prompt ever shows up at 7 a.m.
- **No cheap way out**: covering the camera, closing the lid, leaving the frame or ignoring the permission prompt is **not** a camera failure: the siren comes back for a minute and it tries again, until the 30-minute cap.
- **Plan B (harder than squats on purpose)**: only when the camera really can't work (no camera device, permission **denied**, MediaPipe broken: 2 hard failures), or after 4 attempts in which it saw you but did not count your squats. The siren keeps going while you type a new 8-digit code every minute, `PLAN_B_MINUTES` (10) times in a row; miss one and the count restarts. Five squats take ~30 seconds; plan B takes 10 minutes of siren.
- **Shutting down is not a way out**: from 30 minutes before the first alarm until you finish, a tiny guard app (`Upright`, in the Dock) refuses to quit, so **Shut Down, Restart and Log Out from the Apple menu should be cancelled** (tested against the quit request they send; see Limitations to check it on your Mac). If you still power it off (holding the power button) and turn it back on, it **rings again as soon as you log in**, until `RING_UNTIL` (12:00) if you are not done today. See [Limitations](#limitations) for what software cannot block.
- **Wakes a sleeping Mac**: `install.sh` sets `pmset repeat wakeorpoweron` 2 minutes before your first alarm (asks for your password), and while ringing upright runs `caffeinate` so the Mac and the screen stay awake.
- **Puts things back**: restores the exact volume and mute state you had. If the output is headphones or Bluetooth it switches to the built-in speakers while ringing (needs `brew install switchaudio-osx`; without it, it only logs a warning) and switches back at the end.
- **Backup alarms**: schedule 7:00, 7:05 and 7:10. Once you finish the routine, the later ones stay silent that day.

## What works today

| | Status |
|---|---|
| macOS 27 on Apple Silicon | **Tested** (installed on the author's Mac; 18-scenario silent e2e suite) |
| macOS 13, 14, 15 and 26; Intel Macs | **Not tested** (the apps declare macOS 13.0 as their minimum) |
| Blocking Shut Down / Restart / Log Out from the Apple menu | Tested against the quit request they send, not by shutting a Mac down in CI |
| Powering **on** from a full shut down (`pmset repeat wakeorpoweron`) | Not dependable on recent Apple silicon (mixed reports); waking from sleep is |
| Linux, Windows | Not supported (launchd, `say`, AppleScript) |

## Quickstart

Requirements: macOS 13+ (only tested on macOS 27 on Apple Silicon), `ffmpeg` (`brew install ffmpeg`), Xcode Command Line Tools (`xcode-select --install`), Python 3.10+ ([uv](https://docs.astral.sh/uv/) recommended).

```bash
git clone https://github.com/hidech/upright && cd upright
./install.sh                    # venv + MediaPipe + pose model + sounds + camera app + config + schedule
```

Then edit `~/.config/upright/config` (your name, language, voice, times) and re-run `./install.sh --schedule`.

**Give it the camera permission tonight, not at 7 a.m.:** run `scripts/camera_test.sh` (silent: no siren, no voice; it opens the live camera window so you can check the framing). macOS asks "Upright Squats would like to access the camera": click **Allow**, then do 2 squats. Re-running `./install.sh` does not rebuild the camera app unless its sources changed, so the permission stays valid.
Try the whole thing once before trusting it: `zsh upright.sh 120` (it **will** ring, capped at 120 s).

```bash
./install.sh --no-schedule      # install without loading the LaunchAgent
./install.sh --wake             # only (re)set the daily wake: sudo pmset repeat wakeorpoweron MTWRF 06:58:00
                                # (every day: DAYS="1 2 3 4 5 6 7" -> MTWRFSU)
./uninstall.sh                  # remove the schedule (keeps your config and log)
```

`pmset` keeps a single repeating wake for the whole Mac: `--wake` replaces any other `pmset repeat` you had. Undo it with `sudo pmset repeat cancel`.

### Config

| Key | Default | What |
|---|---|---|
| `NAME` | empty | Your name, said by the voice |
| `LANGUAGE` | `en` | `en` or `es` |
| `VOICE` | best installed | Any `say -v '?'` voice. Empty = the most natural installed voice of `LANGUAGE` (Premium, Enhanced, then Samantha / Paulina). Get better ones in System Settings > Accessibility > Spoken Content > System voice > Manage Voices |
| `MORNING_NOTE` | empty | A sentence said after the time, e.g. "Standup is at nine." |
| `SQUATS` | `5` | Squats needed |
| `PLAN_B_MINUTES` | `10` | Plan B length: one code per minute, this many in a row |
| `RESTORE_VOLUME` | `60` | Volume at the end only if the previous one could not be read |
| `CAMERA` | built-in | Camera name as ffmpeg sees it; never picks an iPhone Continuity Camera by accident |
| `DAYS` / `TIMES` | `1 2 3 4 5` / `07:00 07:05 07:10` | Schedule (1 = Monday ... 7 = Sunday; every day: `1 2 3 4 5 6 7`) |
| `GUARD_MINUTES` | `30` | Shut Down / Restart / Log Out are blocked from this long before the first alarm |
| `RING_UNTIL` | `12:00` | Turned the Mac off to escape? If you log in again before this time and are not done today, it rings |

Log: `~/.local/state/upright/log.txt` (when you typed the code, each squat attempt, the "still awake?" answer).

## Tests

```bash
.venv/bin/python -m pytest -q tests/      # squat counter, coach and voice questions (no camera, no mic)
tests/e2e.sh                              # 18 end-to-end scenarios, fully SILENT
```

The end-to-end suite never makes a sound, never opens the camera and never shows a dialog: a CC BY-SA video stands in for the camera
(["Squat and Frontal Raise", Taco fleur, Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Squat_and_Frontal_Raise.webm), downloaded by `tests/fetch_videos.sh`, not redistributed),
and a file of scripted answers stands in for the dialogs. It covers: happy path, no camera -> plan B, standing without squatting -> plan B with a missed code that restarts the count,
falling back asleep (in Spanish, with quotes in the name), never typing the code, already done today, a second instance, a stale pid reused by another process,
the no-app fallback, the global time cap, a covered camera and an empty room (both retry and never reach plan B), a `kill -9` (no orphan dialogs),
the launchd window (silent at night, after `RING_UNTIL` and on days off; rings at login after a shut down) and the armed guard
(it refuses the same quit request a Shut Down sends, then rings, then goes away; this one starts the invisible guard app, still silent).

## The science (and its limits)

What upright is built on (findings as reported in each paper's abstract or text):

- **Low-pitched square waves wake people better.** In 39 young adults in deep sleep, 400 and 520 Hz square waves woke people at lower volumes than pure tones, "whoop" sweeps or white noise ([Bruck, Ball, Thomas & Rouillard, 2009, *J Sleep Res*](https://europepmc.org/article/MED/19302343)). In 38 hard-of-hearing adults, the 520 Hz square wave woke 92% at 75 dBA vs 56% for a 3100 Hz alarm ([Bruck & Thomas, 2009, *Ear Hear*](https://europepmc.org/article/MED/19125029)).
- **A voice works as well as a tone.** In 150 adults woken from deep sleep, voice alarms woke them as fast as the low-pitched tone ([Smith, Kistamgari & Splaingard, 2020, *Inj Epidemiol*](https://europepmc.org/article/MED/33040736)).
- **Sleep inertia is real and lasts.** The review describes a "relatively rapid recovery" in the first 15-30 min after waking, with impairment during that window ([Hilditch & McHill, 2019, *Nat Sci Sleep*](https://pmc.ncbi.nlm.nih.gov/articles/PMC6710480)).
- **Moving helps more than thinking.** In a randomized trial with 42 people, 5 minutes of breathing plus muscular exercises reduced sleep inertia over the first 20 minutes, more consistently than cognitive stimulation ([Beauchamps et al., 2026, *Front Physiol*](https://europepmc.org/article/MED/42707609)).

What we **don't** know, honestly:

- No study we found measures whether "solve a task to dismiss" alarms (codes, math, squats) actually prevent falling back asleep. upright is a reasonable bet, not a proven treatment.
- The movement evidence is a single 2026 trial without replication yet.
- A systematic review found insufficient evidence to choose one alarm sound over another for adults woken abruptly ([McFarlane et al., 2020, *Clocks & Sleep*](https://europepmc.org/article/MED/33118526)).
- If you regularly don't remember turning alarms off, that is worth discussing with a doctor; an alarm can't fix it.

## Limitations

- **macOS only** (launchd, `say`, `afplay`, AppleScript dialogs, AVFoundation).
- **The Mac has to wake up.** launchd runs a missed job when the Mac wakes, so `install.sh --wake` schedules a `pmset` wake 2 minutes earlier. Keep it plugged in. With the **lid closed** a MacBook may only do a dark wake and the camera sees nothing (that counts as covered: the siren keeps going). Put it across the room, lid open, so stopping it means getting up.
- **What can NOT be blocked from software** (no app can, it is how macOS and the hardware work):
  - **Holding the power button** forces a power-off in hardware. Apple documents it as the way to force a shut down. What upright does instead: it rings again at your next login (until `RING_UNTIL`).
  - **Force Quit / `kill -9`** of the alarm and the guard together, `sudo shutdown` / `sudo halt` in a terminal, and pulling the plug on a desktop Mac. (If only the guard is force-quit, the alarm starts it again within a few seconds.)
  - **FileVault**: if the Mac was off, nothing runs until you type your password at the login screen, so it rings after you log in, not before.
  - **Sleep** from the Apple menu or by closing the lid is not blocked; `caffeinate` only prevents *idle* sleep. The siren continues when the Mac wakes.
- **Not verified on every macOS version**: the guard was tested against the quit request a Shut Down sends (macOS answers "User canceled"), not by actually shutting a Mac down in CI. To check yours: `zsh upright.sh 120` and, while it rings, Apple menu > Shut Down: it should be cancelled and the log shows `guard: blocked a shut down`. Turning a Mac **on** with `pmset repeat wakeorpoweron` from a full shut down has mixed user reports on recent Apple silicon Macs (some say it does not power on); waking from sleep is the dependable part.
- **Anyone determined can still get out** (see above). It is a commitment device, not a prison.
- The squat counter was tuned on a handful of public videos and synthetic poses; unusual camera angles may need a step back so your whole body is visible.

## Roadmap

- [x] Wake the Mac automatically (`pmset repeat`) from the config
- [ ] Morning music after the code (melodic sounds may help with inertia; the evidence is weak)
- [ ] More languages for the voice lines
- [ ] Optional streak and wake-time chart from the log

## Getting help

- **It did not ring, or it rang when it should not:** open an [issue](https://github.com/hidech/upright/issues) with your macOS version, your Mac model and the last lines of `~/.local/state/upright/log.txt`.
- **Squats not counted:** say where the camera was and how far you stood; the log has one line per attempt.

## Contributing

Issues and PRs welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) and run `tests/e2e.sh` before opening a PR: it is silent, so you can run it anywhere, even next to someone sleeping.

If upright got you out of bed, a star helps other people find it.

## License

[MIT](LICENSE). The MediaPipe Pose Landmarker model is downloaded from Google's servers by `scripts/fetch_model.sh` (MediaPipe is Apache-2.0) and is not redistributed here. The sounds are generated by `sounds/make_sounds.py`.

---

<div align="center"><sub><b>Español:</b> una alarma para macOS que solo se apaga cuando de verdad te levantas. <a href="README.es.md">Lee el README en español</a>.</sub></div>

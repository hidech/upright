<div align="center">

<img src="assets/logo.svg" width="112" alt="upright logo: an arrow rising out of a sunrise, with sound waves">

# upright

**The macOS alarm that only stops once you're actually up.**<br>
A siren you can't sleep through, a code you have to read, **5 squats counted on camera**,
and a "still awake?" check 5 minutes later. Runs locally. Nothing is recorded or uploaded.

[![License: MIT](https://img.shields.io/badge/license-MIT-FFD166?labelColor=0B1024)](LICENSE)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-FF7A3D?labelColor=0B1024)
![MediaPipe Pose](https://img.shields.io/badge/pose-MediaPipe-c9c2e0?labelColor=0B1024)
![Tests](https://img.shields.io/badge/e2e-silent%2C%20no%20camera-8BD3A0?labelColor=0B1024)

[Quickstart](#quickstart) · [How it works](#how-it-works) · [The science](#the-science-and-its-limits) · [Español](README.es.md)

<img src="assets/social-preview.png" width="760" alt="upright: 520 Hz siren, type the code, 5 squats on camera, still awake?">

</div>

## Why

- **Waking up isn't the hard part. Staying up is.** You can type a code half-asleep and crawl back to bed. Standing up and moving is what the evidence points to for shaking off sleep inertia, so that is what turns upright off.
- **Your laptop already has everything:** speakers, a camera, a scheduler. No new gadget, no subscription, no account.
- **Private by design.** The camera frames go straight into MediaPipe Pose on your Mac and are thrown away. Nothing is saved, nothing leaves the machine.

## How it works

```
 launchd (7:00) ─► SIREN + VOICE ──type the 6-digit code──► 5 SQUATS ON CAMERA ──counted──► wait 5 min
                   520 Hz T3 / warble                         │ camera fails twice                │
                                                              └──► PLAN B: solve a sum ──────────►│
                                                                                                  ▼
            done for today ◄──── yes ──── "STILL AWAKE?" (4-digit code, 60 s) ── no answer ──► siren, squats again
            (later alarms stay silent)
```

- **Siren**: alternates a 520 Hz square wave in the T3 pattern (ISO 8201) with a 200-1600 Hz warble, at full volume (unmuted), with a voice calling your name and telling you the time.
- **Code**: a random 6-digit code in a dialog. The siren keeps going until you type it.
- **Squats**: a tiny ad-hoc-signed helper app asks for camera permission once, then MediaPipe Pose tracks hips, knees and ankles. A rep counts only when the knee bends below 110 degrees **and** the hip drops, then you stand back up. Half squats, lifting one leg or a single noisy frame don't count.
- **Never stuck**: if the camera fails twice (lid closed, permission denied), you solve a sum instead. A hard cap (30 min) always ends the alarm.
- **Backup alarms**: schedule 7:00, 7:05 and 7:10. Once you finish the routine, the later ones stay silent that day.

## Quickstart

Requirements: macOS 13+, `ffmpeg` (`brew install ffmpeg`), Xcode Command Line Tools (`xcode-select --install`), Python 3.10+ ([uv](https://docs.astral.sh/uv/) recommended).

```bash
git clone https://github.com/isjunrod/upright && cd upright
./install.sh                    # venv + MediaPipe + pose model + sounds + camera app + config + schedule
```

Then edit `~/.config/upright/config` (your name, language, voice, times) and re-run `./install.sh --schedule`.
Try it once before trusting it: `zsh upright.sh 120` (it **will** ring, capped at 120 s). The first run asks for camera permission.

```bash
./install.sh --no-schedule      # install without loading the LaunchAgent
./uninstall.sh                  # remove the schedule (keeps your config and log)
```

### Config

| Key | Default | What |
|---|---|---|
| `NAME` | empty | Your name, said by the voice |
| `LANGUAGE` | `en` | `en` or `es` |
| `VOICE` | system default | Any `say -v '?'` voice (Spanish defaults to Paulina if installed) |
| `MORNING_NOTE` | empty | A sentence said after the time, e.g. "Standup is at nine." |
| `SQUATS` | `5` | Squats needed |
| `CAMERA` | built-in | Camera name as ffmpeg sees it; never picks an iPhone Continuity Camera by accident |
| `DAYS` / `TIMES` | `1 2 3 4 5` / `07:00 07:05 07:10` | Schedule (1 = Monday) |

Log: `~/.local/state/upright/log.txt` (when you typed the code, each squat attempt, the "still awake?" answer).

## Tests

```bash
.venv/bin/python -m pytest -q tests/      # squat counter on synthetic poses (no camera)
tests/e2e.sh                              # 9 end-to-end scenarios, fully SILENT
```

The end-to-end suite never makes a sound, never opens the camera and never shows a dialog: a CC BY-SA video stands in for the camera
(["Squat and Frontal Raise", Taco fleur, Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Squat_and_Frontal_Raise.webm), downloaded by `tests/fetch_videos.sh`, not redistributed),
and a file of scripted answers stands in for the dialogs. It covers: happy path, broken camera -> plan B, standing without squatting,
falling back asleep, never typing the code, already done today, a second instance, the no-app fallback and the global time cap.

## The science (and its limits)

What upright is built on (findings as reported in each paper's abstract or text):

- **Low-pitched square waves wake people better.** In 39 young adults in deep sleep, 400 and 520 Hz square waves woke people at lower volumes than pure tones, "whoop" sweeps or white noise ([Bruck, Ball, Thomas & Rouillard, 2009, *J Sleep Res*](https://europepmc.org/article/MED/19302343)). In 38 hard-of-hearing adults, the 520 Hz square wave woke 92% at 75 dBA vs 56% for a 3100 Hz alarm ([Bruck & Thomas, 2009, *Ear Hear*](https://europepmc.org/article/MED/19125029)).
- **A voice works as well as a tone.** In 150 adults woken from deep sleep, voice alarms woke them as fast as the low-pitched tone ([Smith, Kistamgari & Splaingard, 2020, *Inj Epidemiol*](https://europepmc.org/article/MED/33040736)).
- **Sleep inertia is real and lasts.** Grogginess after waking usually takes ~15-30 min to clear ([Hilditch & McHill, 2019, *Nat Sci Sleep*](https://pmc.ncbi.nlm.nih.gov/articles/PMC6710480)).
- **Moving helps more than thinking.** In a randomized trial with 42 people, 5 minutes of breathing plus muscular exercises reduced sleep inertia over the first 20 minutes, more consistently than cognitive stimulation ([Beauchamps et al., 2026, *Front Physiol*](https://europepmc.org/article/MED/42707609)).

What we **don't** know, honestly:

- No study we found measures whether "solve a task to dismiss" alarms (codes, math, squats) actually prevent falling back asleep. upright is a reasonable bet, not a proven treatment.
- The movement evidence is a single 2026 trial without replication yet.
- A systematic review found insufficient evidence to choose one alarm sound over another for adults woken abruptly ([McFarlane et al., 2020, *Clocks & Sleep*](https://europepmc.org/article/MED/33118526)).
- If you regularly don't remember turning alarms off, that is worth discussing with a doctor; an alarm can't fix it.

## Limitations

- **macOS only** (launchd, `say`, `afplay`, AppleScript dialogs, AVFoundation).
- **The Mac has to be awake.** If it is asleep at alarm time, launchd runs the job only when it wakes. Keep it plugged in with sleep disabled, or schedule a wake with `pmset`. Put it across the room so stopping it means getting up.
- **Anyone can force-quit it** (or hold the power button). It is a commitment device, not a prison.
- The squat counter was tuned on a handful of public videos and synthetic poses; unusual camera angles may need a step back so your whole body is visible.

## Roadmap

- [ ] Wake the Mac automatically (`pmset repeat`) from the config
- [ ] Morning music after the code (melodic sounds may help with inertia; the evidence is weak)
- [ ] More languages for the voice lines
- [ ] Optional streak and wake-time chart from the log

## Contributing

Issues and PRs welcome. Run `tests/e2e.sh` before opening a PR: it is silent, so you can run it anywhere, even next to someone sleeping.

## License

[MIT](LICENSE). The MediaPipe Pose Landmarker model is downloaded from Google's servers by `scripts/fetch_model.sh` (MediaPipe is Apache-2.0) and is not redistributed here. The sounds are generated by `sounds/make_sounds.py`.

---

<div align="center"><sub><b>Español:</b> una alarma para macOS que solo se apaga cuando de verdad te levantas. <a href="README.es.md">Lee el README en español</a>.</sub></div>

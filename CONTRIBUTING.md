# Contributing to upright

Thanks for helping. upright wakes people up, so a regression here means someone oversleeps. Two habits keep it safe.

## Run the silent suites

```bash
.venv/bin/python -m pytest -q tests/      # squat counter on synthetic poses (no camera)
tests/fetch_videos.sh                     # once: the public test videos (not redistributed)
tests/e2e.sh                              # 18 end-to-end scenarios; no sound, no camera, no dialogs
```

Every scenario must print `OK` and the last line must be `fails: 0`. Add a scenario to `tests/e2e.sh` for any change to
how the alarm starts, stops, retries or falls back to plan B.

## Keep the escape hatches honest

- A change must never add a way to silence the alarm without getting up (covering the camera, closing the lid,
  quitting the guard). If you find one, open an issue first.
- Anything that cannot be blocked from software goes in the README's Limitations, not in a workaround that only
  looks like it works.
- Claims in the README about sleep science need a link to the paper and must say what the paper actually measured.

## Reporting a bug

Open an [issue](https://github.com/hidech/upright/issues) with your macOS version, your Mac model and the last lines
of `~/.local/state/upright/log.txt`.

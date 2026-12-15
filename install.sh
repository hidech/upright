#!/bin/zsh
# upright installer (macOS 13+, Apple Silicon or Intel).
#   ./install.sh               venv + MediaPipe + pose model + sounds + camera app + config + LaunchAgent
#   ./install.sh --no-schedule everything except loading the LaunchAgent (prints it instead)
#   ./install.sh --schedule    only (re)write and load the LaunchAgent from your config
set -euo pipefail
cd "${0:A:h}"
R=$PWD
LABEL=io.github.isjunrod.upright
PLIST=$HOME/Library/LaunchAgents/$LABEL.plist
CONF=${UPRIGHT_CONFIG:-$HOME/.config/upright/config}
STATE=${UPRIGHT_STATE:-$HOME/.local/state/upright}
MODE=${1:-all}

write_plist() {
  source $CONF
  local entries="" d t
  for d in ${=DAYS}; do for t in ${=TIMES}; do
    entries+="<dict><key>Weekday</key><integer>$d</integer><key>Hour</key><integer>$((10#${t%%:*}))</integer><key>Minute</key><integer>$((10#${t##*:}))</integer></dict>"
  done; done
  cat <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$LABEL</string>
<key>ProgramArguments</key><array><string>/bin/zsh</string><string>$R/upright.sh</string></array>
<key>StartCalendarInterval</key><array>$entries</array>
<key>StandardOutPath</key><string>$STATE/launchd.out.log</string>
<key>StandardErrorPath</key><string>$STATE/launchd.err.log</string>
</dict></plist>
PL
}

schedule() {
  mkdir -p $STATE ${PLIST:h}
  write_plist > $PLIST
  plutil -lint $PLIST >/dev/null
  launchctl bootout gui/$(id -u)/$LABEL 2>/dev/null || true
  launchctl bootstrap gui/$(id -u) $PLIST
  source $CONF
  echo "Scheduled: days [$DAYS] at [$TIMES]  ($PLIST)"
}

if [[ $MODE == --schedule ]]; then schedule; exit 0; fi

command -v ffmpeg >/dev/null || { echo "Missing ffmpeg: brew install ffmpeg" >&2; exit 1; }
command -v clang >/dev/null || { echo "Missing clang: xcode-select --install" >&2; exit 1; }

echo "==> Python venv (MediaPipe, NumPy)"
if command -v uv >/dev/null; then
  [[ -x .venv/bin/python ]] || uv venv -q --python 3.12 .venv
  uv pip install -q --python .venv/bin/python -r requirements.txt
else
  [[ -x .venv/bin/python ]] || python3 -m venv .venv
  .venv/bin/python -m pip install -q -r requirements.txt
fi

echo "==> Pose model (MediaPipe, downloaded from Google; see its model card)"
scripts/fetch_model.sh

echo "==> Sounds"
.venv/bin/python sounds/make_sounds.py

echo "==> Camera app (build/UprightSquats.app)"
A=build/UprightSquats.app
rm -rf $A; mkdir -p $A/Contents/MacOS
cp launcher/Info.plist $A/Contents/Info.plist
clang -fobjc-arc -O2 -framework Foundation -framework AVFoundation launcher/main.m -o $A/Contents/MacOS/UprightSquats
codesign --force --sign - $A >/dev/null 2>&1 || echo "  (ad-hoc codesign failed; the app may still work)"

mkdir -p ${CONF:h} $STATE
if [[ ! -f $CONF ]]; then cp config.example $CONF; echo "==> Config written to $CONF (edit your name, language and times)"; else echo "==> Keeping your config: $CONF"; fi

if [[ $MODE == --no-schedule ]]; then
  echo "==> LaunchAgent NOT loaded (--no-schedule). It would be:"; write_plist
  echo "Load it later with: ./install.sh --schedule"
else
  schedule
fi
echo
echo "Try it now (it WILL ring):   zsh upright.sh 120      # 120 s cap"
echo "Silent end-to-end tests:     tests/e2e.sh   (no sound, no camera, no dialogs)"

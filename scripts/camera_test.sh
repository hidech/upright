#!/bin/zsh
# Silent camera test: no siren, no voice, nothing is recorded. Runs the real camera app the same way the
# alarm does, so the FIRST run makes macOS ask "Upright Squats would like to access the camera": click Allow.
# It opens the live camera window (you, the skeleton, the count, what to fix), like the alarm.
#   scripts/camera_test.sh [squats=2] [seconds=60]
#   UPRIGHT_SNAPSHOT_DIR=<dir> saves the window as PNG every 5 s; UPRIGHT_NO_PREVIEW=1 hides it.
emulate -L zsh
R=${0:A:h:h}
CONF=${UPRIGHT_CONFIG:-$HOME/.config/upright/config}
[[ -f $CONF ]] && source $CONF
T=$(mktemp -d)
PV=(--preview); [[ -n $UPRIGHT_NO_PREVIEW ]] && PV=()
[[ -n $UPRIGHT_SNAPSHOT_DIR ]] && PV+=(--snapshot-dir $UPRIGHT_SNAPSHOT_DIR)
/usr/bin/open -n -W --env UPRIGHT_SILENT=1 --env UPRIGHT_PYTHON=$R/.venv/bin/python --env UPRIGHT_SQUATS_PY=$R/squats.py \
  --env UPRIGHT_CAMERA="${CAMERA:-}" --stdout $T/out --stderr $T/err \
  $R/build/UprightSquats.app --args $T/res.json --goal ${1:-2} --limit ${2:-60} --silent \
  $PV
grep -E '^(camera permission|squat |coach: )' $T/out $T/err 2>/dev/null | sed 's/^[^:]*://'
print "result: $(cat $T/res.json 2>/dev/null)"
case "$(plutil -extract code raw -o - $T/res.json 2>/dev/null)" in
  0) print "OK: the camera works and counted your squats.";;
  2) print "The camera works but did not count ${1:-2} squats (whole body in view, knees below ~100 degrees).";;
  4) print "No camera permission. System Settings > Privacy & Security > Camera > turn on Upright Squats, then run this again.";;
  5) print "No image: is the camera covered or the lid closed?";;
  *) print "Camera failure: see $T/err";;
esac

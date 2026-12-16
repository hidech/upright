#!/bin/zsh
# upright: a macOS alarm that only stops once you are up and moving.
#
# Stages (total cap: UPRIGHT_TOTAL seconds, default 1800):
#   1) siren + voice until you type the 6-digit code shown on screen
#   2) N squats in front of the camera (counted with MediaPipe Pose). If you fail: 60 s of siren and
#      retry. Covering the camera, leaving the frame or ignoring the permission prompt is NOT a way out:
#      it just retries with the siren. Plan B only when the camera really cannot work (no camera
#      device, permission denied, MediaPipe broken: 2 hard failures) or after 4 attempts in which you
#      were seen but the counter did not reach N. Plan B is harder than the squats on purpose: the
#      siren keeps going while you type PLAN_B_MINUTES codes, one per minute (a missed one restarts).
#   3) after UPRIGHT_T_AWAKE seconds: "Still awake?" (4-digit code, 60 s). No answer -> siren + voice
#      and the squat stage runs again once.
# When finished it writes today's date to $STATE/done, so the next scheduled alarms today stay silent.
#
# Config: ~/.config/upright/config (see config.example). Test hooks (nothing rings, no camera, no dialogs):
#   UPRIGHT_SILENT=1  UPRIGHT_STATE=<dir>  UPRIGHT_FAKE_CAM=<video>  UPRIGHT_FAKE_DIALOG=<answers file>
#   (answers file: one line per dialog: CODE | NONE | any other text)
#   UPRIGHT_PLANB_CODES / UPRIGHT_T_PLANB_EVERY shorten plan B in tests.
emulate -L zsh
export PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
R=${0:A:h}                                         # repo (programs, sounds, app)
CONF=${UPRIGHT_CONFIG:-$HOME/.config/upright/config}
[[ -f $CONF ]] && source $CONF

NAME=${NAME:-}                                      # your name, said by the voice (empty = none)
LANGUAGE=${LANGUAGE:-en}                            # en | es
VOICE=${VOICE:-}                                    # macOS voice (say -v '?'); empty = best installed one
MORNING_NOTE=${MORNING_NOTE:-}                      # optional line after the time, e.g. "Standup at nine."
SQUATS=${SQUATS:-5}
PLAN_B_MINUTES=${PLAN_B_MINUTES:-10}
SCHED_DAYS=${DAYS:-1 2 3 4 5}                       # 1 = Monday ... 7 = Sunday
SCHED_TIMES=${TIMES:-07:00 07:05 07:10}
GUARD_MINUTES=${GUARD_MINUTES:-30}                  # shut down is blocked from this long before the first alarm
RING_UNTIL=${RING_UNTIL:-12:00}                     # if the Mac comes back (login) before this and you are not done: it rings
CAP=${UPRIGHT_TOTAL:-${1:-1800}}

D=${UPRIGHT_STATE:-$HOME/.local/state/upright}; mkdir -p $D   # state: done, pid, ok, log.txt
TODAY=$(date +%F)
[[ "$(cat $D/done 2>/dev/null)" == $TODAY ]] && exit 0
# Started by launchd (UPRIGHT_LAUNCHD=1 in the LaunchAgent): at the alarm times, GUARD_MINUTES before the
# first one, and at load (login, reboot, install). It only acts inside today's window:
#   first alarm - GUARD_MINUTES .. first alarm : "armed" (shut down blocked, waits, then rings)
#   first alarm .. RING_UNTIL, not done today  : rings (so shutting the Mac down and back on does not help)
# A manual run (zsh upright.sh 120) always rings.
hm() { print $(( 10#${1%%:*} * 60 + 10#${1##*:} )); }
ARMED_UNTIL=
if [[ -n $UPRIGHT_LAUNCHD ]]; then
  FIRST=${${(o)=SCHED_TIMES}[1]}
  NOW_M=$(hm ${UPRIGHT_NOW:-$(date +%H:%M)})
  (( ${${=SCHED_DAYS}[(Ie)${UPRIGHT_WEEKDAY:-$(date +%u)}]} )) || exit 0
  (( NOW_M < $(hm $FIRST) - GUARD_MINUTES || NOW_M >= $(hm $RING_UNTIL) )) && exit 0
  (( NOW_M < $(hm $FIRST) )) && ARMED_UNTIL=$FIRST
fi
# another run alive? (check it really is upright: after a kill -9 the pid may belong to something else)
OLD=$(cat $D/pid 2>/dev/null)
if [[ -n $OLD ]] && kill -0 $OLD 2>/dev/null && [[ "$(ps -p $OLD -o command= 2>/dev/null)" == *upright.sh* ]]; then exit 0; fi
echo $$ > $D/pid
MAIN=$$

S_WARBLE=$R/sounds/siren-warble.wav
S_T3=$R/sounds/siren-t3.wav          # 520 Hz square wave, T3 pattern (ISO 8201)
NSIR=0
LOG=$D/log.txt
APP=$R/build/UprightSquats.app
PY=${UPRIGHT_PYTHON:-$R/.venv/bin/python}
SIL=${UPRIGHT_SILENT:-0}
T_SQUATS=${UPRIGHT_T_SQUATS:-180}     # seconds to do the squats
T_SIREN=${UPRIGHT_T_SIREN:-60}        # siren between attempts
T_AWAKE=${UPRIGHT_T_AWAKE:-300}       # wait before "Still awake?"
T_ANSWER=${UPRIGHT_T_ANSWER:-60}      # seconds to answer "Still awake?"
T_PERMISSION=${UPRIGHT_T_PERMISSION:-90}  # wait for the camera permission prompt (first run)
END=$((SECONDS+CAP))
# dialogs left on screen by a run that was killed (kill -9 skips the cleanup): close them
for p in $(cat $D/dialogs 2>/dev/null); do
  [[ "$(ps -p $p -o comm= 2>/dev/null)" == *osascript* ]] && kill $p 2>/dev/null
done
: > $D/dialogs

# ---------------------------------------------------------------- strings
if [[ $LANGUAGE == es ]]; then
  DAYNAMES=(lunes martes miércoles jueves viernes sábado domingo)
  N=${NAME:+$NAME, }
  L_WAKE_DLG="DESPIERTA${NAME:+ ${(U)NAME}}\n\nEscribe este código para apagar:\n\n"
  L_WAKE_SAY="${N}párate ya y muévete. Abre la tapa y escribe el código."
  L_UP_SAY="${N}párate ya y muévete. Párate frente a la cámara."
  L_GOOD="Bien${NAME:+, $NAME}."
  L_SQUAT_INTRO="Ahora párate frente a la cámara y haz $SQUATS sentadillas."
  L_SQUAT_HOWTO="Deja la laptop mirando hacia ti y aléjate dos pasos, que se te vea de cuerpo entero. Si aparece un aviso de cámara, pulsa Permitir."
  L_WELL_DONE="Bien hecho."
  L_RETRY="Vuelve la sirena un minuto y lo intentamos otra vez."
  L_AGAIN="Otra vez: frente a la cámara, de cuerpo entero, $SQUATS sentadillas."
  L_PLANB_SAY="No pude usar la cámara. Plan B: la sirena sigue $PLAN_B_MINUTES minutos y cada minuto escribes un código nuevo. Si fallas uno, se reinicia."
  L_PLANB_DLG="PLAN B (sin cámara)\n\nCódigo NNN de $PLAN_B_MINUTES. Si no lo escribes a tiempo, vuelves a empezar.\n\n"
  L_COVERED="No veo nada por la cámara. Destápala o abre la tapa. Esto no apaga la alarma."
  L_DENIED_HINT="Para usar la cámara: Configuración del Sistema, Privacidad, Cámara, activa Upright Squats."
  L_AWAKE_SAY="¿Sigues despierto${NAME:+, $NAME}? Escribe el código de la pantalla."
  L_AWAKE_DLG="¿SIGUES DESPIERTO?\n\nEscribe este código:\n\n"
  L_SLEPT="Te volviste a dormir. Párate frente a la cámara y haz $SQUATS sentadillas."
  L_DONE="Listo${NAME:+, $NAME}. Buen día."
  T_ALARM="ALARMA"; T_PLANB="ALARMA - PLAN B"
  time_said() { local h=$(date +%-H) m=$(date +%-M)
    if (( m == 0 )); then print "Son las $h en punto"; elif (( m == 30 )); then print "Son las $h y media"; else print "Son las $h y $m"; fi; }
  date_said() { print "del ${DAYNAMES[$(date +%u)]} $(date +%-d)"; }
else
  DAYNAMES=(Monday Tuesday Wednesday Thursday Friday Saturday Sunday)
  N=${NAME:+$NAME, }
  L_WAKE_DLG="WAKE UP${NAME:+ ${(U)NAME}}\n\nType this code to stop the siren:\n\n"
  L_WAKE_SAY="${N}get up and move. Open the lid and type the code."
  L_UP_SAY="${N}get up and move. Stand in front of the camera."
  L_GOOD="Good${NAME:+, $NAME}."
  L_SQUAT_INTRO="Now stand in front of the camera and do $SQUATS squats."
  L_SQUAT_HOWTO="Point the laptop at you and step back two steps so your whole body is visible. If a camera prompt appears, click Allow."
  L_WELL_DONE="Well done."
  L_RETRY="The siren comes back for a minute, then we try again."
  L_AGAIN="Again: in front of the camera, full body, $SQUATS squats."
  L_PLANB_SAY="I could not use the camera. Plan B: the siren keeps going for $PLAN_B_MINUTES minutes and every minute you type a new code. Miss one and it starts over."
  L_PLANB_DLG="PLAN B (no camera)\n\nCode NNN of $PLAN_B_MINUTES. Miss it and you start over.\n\n"
  L_COVERED="I can't see anything through the camera. Uncover it or open the lid. That does not stop the alarm."
  L_DENIED_HINT="To use the camera: System Settings, Privacy, Camera, turn on Upright Squats."
  L_AWAKE_SAY="Still awake${NAME:+, $NAME}? Type the code on the screen."
  L_AWAKE_DLG="STILL AWAKE?\n\nType this code:\n\n"
  L_SLEPT="You fell asleep again. Stand in front of the camera and do $SQUATS squats."
  L_DONE="All done${NAME:+, $NAME}. Have a good day."
  T_ALARM="ALARM"; T_PLANB="ALARM - PLAN B"
  time_said() { print "It is $(date +%-I:%M)" | sed 's/:00$/ o clock/'; }
  date_said() { print "on ${DAYNAMES[$(date +%u)]} the $(date +%-d)"; }
fi
# pick the voice: config VOICE if installed, else the most natural installed voice of the language
# (Premium, then Enhanced, then the classic natural ones), never the system default: that one may
# speak another language. Download better ones in System Settings > Accessibility > Spoken Content.
VOICES=$(say -v '?' 2>/dev/null | sed -E 's/^(.+[^ ]) +([a-z]{2}_[A-Z]{2}) +#.*/\1|\2/')
# accept the full name ("Samantha (English (US))") or the short one say also takes ("Samantha")
if [[ -n $VOICE ]]; then
  V=$(print -r -- $VOICES | cut -d'|' -f1 | grep -F -x -- "$VOICE" | head -1)
  [[ -z $V ]] && V=$(print -r -- $VOICES | cut -d'|' -f1 | while read -r n; do [[ $n == "$VOICE ("* ]] && { print -r -- $n; break; }; done)
  VOICE=$V
fi
if [[ -z $VOICE ]]; then
  if [[ $LANGUAGE == es ]]; then
    PREFS=('\(Premium\)\|es_MX' '\(Enhanced\)\|es_MX' '^Paulina' '\(Premium\)\|es_' '\(Enhanced\)\|es_' '^M[oó]nica' '\|es_')
  else
    PREFS=('\(Premium\)\|en_US' '\(Enhanced\)\|en_US' '\(Premium\)\|en_' '\(Enhanced\)\|en_' '^Samantha' '^Daniel' '^Karen' '^Moira')
  fi
  for p in $PREFS; do
    VOICE=$(print -r -- $VOICES | grep -E -- "$p" | head -1 | cut -d'|' -f1)
    [[ -n $VOICE ]] && break
  done
fi

# ---------------------------------------------------------------- helpers
log() { print -r -- "$(date '+%F %T') $*" >> $LOG; [[ $SIL == 1 ]] && print -r -- "[log] $*"; }
vol() {
  if [[ $SIL == 1 ]]; then print "[silent] volume $1"; return; fi
  osascript -e "set volume without output muted" -e "set volume output volume $1"
}
# remember the volume (and mute) you had, to put it back at the end
save_volume() {
  if [[ $SIL == 1 ]]; then PREV_VOL=; PREV_MUTED=; return; fi
  PREV_VOL=$(osascript -e 'output volume of (get volume settings)' 2>/dev/null)
  PREV_MUTED=$(osascript -e 'output muted of (get volume settings)' 2>/dev/null)
  [[ $PREV_VOL == <0-100> ]] || PREV_VOL=
  log "volume before: ${PREV_VOL:-unknown} (muted: ${PREV_MUTED:-unknown})"
}
restore_volume() {
  local v=${PREV_VOL:-${RESTORE_VOLUME:-60}}
  if [[ $SIL == 1 ]]; then print "[silent] volume $v (restore)"; return; fi
  osascript -e "set volume output volume $v" 2>/dev/null
  [[ $PREV_MUTED == true ]] && osascript -e "set volume with output muted" 2>/dev/null
}
# headphones / Bluetooth would make the siren silent in the room: switch to the built-in speakers
# if SwitchAudioSource (brew install switchaudio-osx) is installed; otherwise only log a warning.
PREV_OUT=
force_speakers() {
  [[ $SIL == 1 ]] && return
  if command -v SwitchAudioSource >/dev/null; then
    local cur=$(SwitchAudioSource -c -t output 2>/dev/null)
    local int=$(SwitchAudioSource -a -t output 2>/dev/null | grep -i -E 'speakers|built-in|altavoces|bocinas|parlantes' | head -1)
    if [[ -n $int && $cur != $int ]]; then
      SwitchAudioSource -t output -s "$int" >/dev/null 2>&1 && PREV_OUT=$cur
      log "audio output: '$cur' -> '$int' (forced to the built-in speakers)"
    fi
  else
    local out=$(system_profiler SPAudioDataType 2>/dev/null | grep -A8 'Default Output Device: Yes' | grep -E 'Transport' | head -1)
    [[ -n $out && $out != *Built-in* ]] && log "WARNING: the audio output is not the built-in speakers ($out). Install SwitchAudioSource to force them."
  fi
}
restore_output() {
  [[ -n $PREV_OUT ]] && SwitchAudioSource -t output -s "$PREV_OUT" >/dev/null 2>&1
}
siren() {
  NSIR=$((NSIR+1))
  start_guard
  local f=$S_WARBLE
  (( NSIR % 2 == 0 )) && [[ -s $S_T3 ]] && f=$S_T3
  if [[ $SIL == 1 ]]; then print "[silent] siren ${f:t}"; sleep ${UPRIGHT_T_AFPLAY:-1}; return; fi
  afplay $f
}
speak() {
  if [[ $SIL == 1 ]]; then print -r -- "[silent] voice: $1"; return; fi
  if [[ -n $VOICE ]]; then say -v $VOICE -r ${2:-190} "$1"; else say -r ${2:-190} "$1"; fi
}
left() { print $((END-SECONDS)); }
rand() { jot -r 1 $1 $2; }

# shut-down guard (build/UprightGuard.app): a tiny app that refuses to quit while this process lives, so
# Shut Down / Restart / Log Out from the Apple menu is cancelled. Restarted if someone quits it by force.
GUARD_BIN=${UPRIGHT_GUARD_BIN:-$R/build/UprightGuard.app/Contents/MacOS/UprightGuard}
GUARD_PID=
start_guard() {
  [[ $SIL == 1 && -z $UPRIGHT_GUARD_TEST ]] && return
  [[ -n $GUARD_PID ]] && kill -0 $GUARD_PID 2>/dev/null && return
  if [[ ! -x $GUARD_BIN ]]; then
    [[ -z $GUARD_WARNED ]] && log "WARNING: no build/UprightGuard.app (run ./install.sh): shutting down is not blocked"
    GUARD_WARNED=1; return
  fi
  [[ -n $GUARD_PID ]] && log "guard was gone (force quit?): starting it again"
  $GUARD_BIN --pid $MAIN --log $LOG >/dev/null 2>&1 &
  GUARD_PID=$!
}

# dialog TEXT TITLE SECONDS [RIGHT_ANSWER (tests only)] -> prints what was typed
dialog() {
  if [[ -n $UPRIGHT_FAKE_DIALOG ]]; then
    local r=$(head -1 $UPRIGHT_FAKE_DIALOG 2>/dev/null); sed -i '' 1d $UPRIGHT_FAKE_DIALOG 2>/dev/null
    sleep ${UPRIGHT_FAKE_DIALOG_SEC:-1}
    print "[test] dialog '$2' -> ${r:-NONE}" >&2
    case "$r" in CODE) print -r -- "$4";; NONE|"") print "";; *) print -r -- "$r";; esac
    return
  fi
  local f=$D/answer.$$.$RANDOM
  # text goes in as arguments, never pasted into the AppleScript source (a quote in NAME cannot break it)
  local nl=$'\n'
  osascript - "${1//\\n/$nl}" "$2" "$3" > $f 2>/dev/null <<'AS' &
on run argv
  set r to display dialog (item 1 of argv) default answer "" with title (item 2 of argv) buttons {"OK"} default button 1 giving up after ((item 3 of argv) as integer)
  return text returned of r
end run
AS
  local p=$!
  print $p >> $D/dialogs
  wait $p
  cat $f 2>/dev/null; rm -f $f
}

# siren + voice for N seconds (or until END)
siren_for() {
  local fin=$((SECONDS+$1))
  (( fin > END )) && fin=$END
  vol 100
  while (( SECONDS < fin )); do
    siren
    (( SECONDS < fin )) && speak "$L_UP_SAY" 210
  done
}

# run the squat counter; sets RC and REASON. RC: 0 ok, 2 not enough squats, 3 hard camera failure,
# 4 permission, 5 soft camera failure (covered, black, stuck), 6 no time left for an attempt
run_camera() {
  local res=$D/squats.json lim=$T_SQUATS q=$(left)
  rm -f $res $res.pid $res.tmp
  (( lim > q-5 )) && lim=$((q-5))
  if (( lim < 10 )); then RC=6; REASON="out of time"; return; fi
  local args=(--goal $SQUATS --limit $lim --lang $LANGUAGE)
  [[ $SIL == 1 ]] && args+=(--silent)
  [[ -n $VOICE ]] && args+=(--voice $VOICE)
  [[ -n $UPRIGHT_FAKE_CAM ]] && args+=(--video $UPRIGHT_FAKE_CAM --real-time)
  # live camera window (you see yourself, the skeleton, the count and what to fix); never in the silent tests
  [[ ( -z $UPRIGHT_FAKE_CAM && $SIL != 1 ) || -n $UPRIGHT_PREVIEW ]] && args+=(--preview)
  [[ -n $UPRIGHT_SNAPSHOT_DIR ]] && args+=(--snapshot-dir $UPRIGHT_SNAPSHOT_DIR)
  [[ -n $LISTEN_OK ]] && { : > $D/heard.txt; args+=(--listen $D/heard.txt); }
  local opid used
  if [[ -x $APP/Contents/MacOS/UprightSquats && -z $UPRIGHT_NO_APP ]]; then
    used=app
    /usr/bin/open -n -W --env UPRIGHT_SILENT=$SIL --env UPRIGHT_T_PERMISSION=$T_PERMISSION \
      --env UPRIGHT_PYTHON=$PY --env UPRIGHT_SQUATS_PY=$R/squats.py --env UPRIGHT_CAMERA="${CAMERA:-}" \
      --stdout $D/squats.out --stderr $D/squats.err $APP --args $res $args &
  else
    used=python
    UPRIGHT_CAMERA="${CAMERA:-}" $PY $R/squats.py --result $res --first-frame 30 $args > $D/squats.out 2> $D/squats.err &
  fi
  opid=$!
  # talk to it ("can you see me?"): on-device speech recognition, only if you enabled it (scripts/voice_setup.sh)
  [[ -n $LISTEN_OK ]] && /usr/bin/open -n -g --stdout /dev/null --stderr $D/listen.err $LISTEN_APP \
    --args --out $D/heard.txt --pid $opid --lang $LISTEN_LANG
  local cap=$((SECONDS + T_PERMISSION + lim + 40))
  (( cap > END )) && cap=$END
  while [[ ! -s $res ]] && kill -0 $opid 2>/dev/null && (( SECONDS < cap )); do sleep 1; start_guard; done
  sleep 1
  if [[ ! -s $res ]]; then
    local lp=$(cat $res.pid 2>/dev/null)
    [[ -n $lp ]] && kill -TERM $lp 2>/dev/null
    kill -TERM $opid 2>/dev/null; sleep 2
    [[ -n $lp ]] && kill -KILL $lp 2>/dev/null
    kill -KILL $opid 2>/dev/null
    RC=3; REASON="no result ($used hung or did not start; $(tail -1 $D/squats.err 2>/dev/null))"
    return
  fi
  RC=$(plutil -extract code raw -o - $res 2>/dev/null)
  REASON=$(plutil -extract reason raw -o - $res 2>/dev/null)
  WITH_POSE=$(plutil -extract frames_with_pose raw -o - $res 2>/dev/null)
  FEEDBACK=$(plutil -extract feedback raw -o - $res 2>/dev/null)
  case "$RC" in 0|2|3|4|5) ;; *) REASON="unreadable result: $(head -c 200 $res)"; RC=3;; esac
  REASON="$REASON [$used]"
}

# plan B (the camera really cannot work): harder than the squats on purpose, so it is never the easy way
# out. The siren keeps going; every T_PLANB_EVERY seconds a new 8-digit code must be typed, PLANB_CODES
# times in a row (default: 10 codes = 10 minutes). A missed or wrong code restarts the count.
plan_b() {
  local need=${UPRIGHT_PLANB_CODES:-$PLAN_B_MINUTES} every=${UPRIGHT_T_PLANB_EVERY:-60} streak=0
  log "plan B: $need codes in a row, one every $every s"
  vol 100
  speak "$L_PLANB_SAY"
  while (( SECONDS < END )); do
    local slot=$((SECONDS+every)) c=$(rand 10000000 99999999) t=$every
    (( t > $(left) )) && t=$(left)
    (( t < 1 )) && break
    local txt=${L_PLANB_DLG/NNN/$((streak+1))}
    dialog "$txt$c" "$T_PLANB" $t $c > $D/planb.answer &
    local dp=$!
    while kill -0 $dp 2>/dev/null; do vol 100; siren; done   # siren while the dialog is open
    wait $dp 2>/dev/null
    local r=$(cat $D/planb.answer 2>/dev/null); rm -f $D/planb.answer
    if [[ $r == $c ]]; then
      streak=$((streak+1)); log "plan B: code $streak/$need ok"
      (( streak >= need )) && { log "plan B solved"; return 0; }
      while (( SECONDS < slot && SECONDS < END )); do vol 100; siren; done  # no skipping ahead
    else
      (( streak > 0 )) && speak "$L_PLANB_SAY"
      log "plan B: answer '$r' (right: $c), count restarts"; streak=0
    fi
  done
  return 1
}

# squat stage: 0 if done (or plan B solved), 1 if the total time ran out.
# Soft failures (covered/black camera, nobody in frame, permission prompt ignored) only retry with the
# siren. Hard failures (no camera device, permission denied, MediaPipe broken): 2 -> plan B.
# 4 attempts in which you were seen but not counted (the counter may not suit you) -> plan B too.
squat_stage() {
  local hard=0 seen=0 tries=0
  vol 80
  while (( SECONDS < END )); do
    tries=$((tries+1))
    run_camera
    log "squats attempt $tries: rc=$RC $REASON"
    case $RC in
      0) speak "$L_WELL_DONE"; return 0;;
      6) break;;   # the total cap is about to end: not a camera failure
      2) if (( ${WITH_POSE:-0} >= 20 )); then seen=$((seen+1)); log "seen but not enough squats (#$seen)"
         else log "nobody in front of the camera: retry (not a camera failure)"; fi;;
      4) if [[ $REASON == *denied* || $REASON == *restricted* ]]; then hard=$((hard+2)); log "camera permission denied: hard failure"
         else log "permission prompt not answered: retry"; fi;;
      5) log "camera covered / no image: retry (not a way out)"; speak "$L_COVERED";;
      *) hard=$((hard+1)); log "hard camera failure #$hard";;
    esac
    if (( hard >= 2 || seen >= 4 )); then
      log "plan B (hard camera failures=$hard, attempts seen=$seen, attempts=$tries)"
      [[ $RC == 4 ]] && speak "$L_DENIED_HINT"
      plan_b; return $?
    fi
    (( SECONDS >= END )) && break
    # what went wrong, concretely ("Most of the time I couldn't see your feet"), then the siren
    [[ $RC == 2 && -n $FEEDBACK ]] && speak "$FEEDBACK"
    speak "$L_RETRY"
    siren_for $T_SIREN
    vol 80
    speak "$L_AGAIN"
  done
  return 1
}

# "Still awake?": 0 if answered right
still_awake() {
  local wait_s=$T_AWAKE
  local max_wait=$(( $(left) - T_ANSWER - 5 ))
  if (( max_wait < 1 )); then log "no time left for 'still awake?': skipped"; return 0; fi
  (( wait_s > max_wait )) && wait_s=$max_wait
  log "waiting $wait_s s before 'still awake?'"
  local until_s=$((SECONDS+wait_s))
  while (( SECONDS < until_s )); do sleep 1; start_guard; done
  local c4=$(rand 1000 9999)
  vol 70
  speak "$L_AWAKE_SAY"
  local r=$(dialog "$L_AWAKE_DLG$c4" "$T_ALARM" $T_ANSWER $c4)
  [[ $r == $c4 ]] && return 0
  log "'still awake?' without the right answer ('$r')"
  return 1
}

CLEANED=0
cleanup() {
  (( CLEANED )) && return; CLEANED=1
  echo 1 > $D/ok
  local p
  for p in $(cat $D/dialogs 2>/dev/null); do
    [[ "$(ps -p $p -o comm= 2>/dev/null)" == *osascript* ]] && kill $p 2>/dev/null
  done
  p=$(cat $D/squats.json.pid 2>/dev/null)
  [[ -n $p && "$(ps -p $p -o comm= 2>/dev/null)" == *UprightSquats* ]] && kill -TERM $p 2>/dev/null
  restore_volume
  restore_output
  [[ -n $GUARD_PID ]] && kill $GUARD_PID 2>/dev/null
  rm -f $D/pid
}
trap cleanup EXIT
trap 'cleanup; exit 1' INT TERM HUP

# ---------------- stage 0 (launchd, before the first alarm): armed, shut down blocked, wait
if [[ -n $ARMED_UNTIL ]]; then
  start_guard
  [[ $SIL != 1 ]] && caffeinate -i -w $$ &>/dev/null &   # no idle sleep while armed
  log "armed: rings at $ARMED_UNTIL"
  T_RING=$(date -j -f "%F %H:%M:%S" "$TODAY $ARMED_UNTIL:00" +%s)
  [[ -n $UPRIGHT_T_ARMED ]] && T_RING=$(( $(date +%s) + UPRIGHT_T_ARMED ))
  while (( $(date +%s) < T_RING )); do sleep 2; start_guard; done   # wall clock: survives a sleeping Mac
  END=$((SECONDS+CAP))
fi

# voice input (talk to upright during the squats): only if its permissions were already given, so no
# permission prompt ever shows up at 7 a.m. Enable it once, awake: scripts/voice_setup.sh
LISTEN_APP=$R/build/UprightListen.app
LISTEN_LANG=en-US; [[ $LANGUAGE == es ]] && LISTEN_LANG=es-MX
LISTEN_OK=
if [[ $SIL != 1 && -z $UPRIGHT_FAKE_CAM && -x $LISTEN_APP/Contents/MacOS/UprightListen ]]; then
  /usr/bin/open -n -W --stdout $D/listen.status --stderr /dev/null $LISTEN_APP --args --status --lang $LISTEN_LANG 2>/dev/null
  if grep -q "mic=authorized speech=authorized ondevice=yes" $D/listen.status 2>/dev/null; then LISTEN_OK=1; fi
fi

# ---------------- stage 1: siren + 6-digit code
log "start (pid $$${UPRIGHT_LAUNCHD:+, launchd}; voice input $([[ -n $LISTEN_OK ]] && print on || print off))"
start_guard
# keep the Mac (and the screen) awake while the alarm runs, even if it was woken by pmset
[[ $SIL != 1 ]] && caffeinate -disu -w $$ &>/dev/null &
save_volume
force_speakers
CODE=$(rand 100000 999999)
echo 0 > $D/ok
( while [[ "$(cat $D/ok)" == 0 ]] && kill -0 $MAIN 2>/dev/null; do   # stops if upright dies (kill -9)
    R1=$(dialog "$L_WAKE_DLG$CODE" "$T_ALARM" 120 $CODE)
    [[ $R1 == $CODE ]] && echo 1 > $D/ok
  done ) &
going() { [[ "$(cat $D/ok)" == 0 ]] && (( SECONDS < END )); }  # checked between steps: stops as soon as the code is typed
while going; do
  vol 100
  siren
  going || break
  speak "$(time_said). $L_WAKE_SAY" 210
  going || break
  siren
done
if [[ "$(cat $D/ok)" != 1 ]]; then log "end: the code was not typed within the total time"; exit 0; fi
log "code ok"

# ---------------- stage 2: context + squats
vol 80
speak "$L_GOOD $(time_said) $(date_said). ${MORNING_NOTE:+$MORNING_NOTE }$L_SQUAT_INTRO"
speak "$L_SQUAT_HOWTO"
if ! squat_stage; then log "end: total time ran out during squats"; exit 0; fi

# ---------------- stage 3: still awake?
if ! still_awake; then
  siren_for 20
  vol 80
  speak "$L_SLEPT"
  if ! squat_stage; then log "end: total time ran out (repeat)"; exit 0; fi
fi

echo $TODAY > $D/done
log "done: alarm complete"
speak "$L_DONE"
exit 0

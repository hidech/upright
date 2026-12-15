#!/bin/zsh
# upright: a macOS alarm that only stops once you are up and moving.
#
# Stages (total cap: UPRIGHT_TOTAL seconds, default 1800):
#   1) siren + voice until you type the 6-digit code shown on screen
#   2) N squats in front of the camera (counted with MediaPipe Pose). If you fail: 60 s of siren and
#      retry. 2 camera failures or 4 attempts without success -> plan B: solve a sum on screen.
#   3) after UPRIGHT_T_AWAKE seconds: "Still awake?" (4-digit code, 60 s). No answer -> siren + voice
#      and the squat stage runs again once.
# When finished it writes today's date to $STATE/done, so the next scheduled alarms today stay silent.
#
# Config: ~/.config/upright/config (see config.example). Test hooks (nothing rings, no camera, no dialogs):
#   UPRIGHT_SILENT=1  UPRIGHT_STATE=<dir>  UPRIGHT_FAKE_CAM=<video>  UPRIGHT_FAKE_DIALOG=<answers file>
#   (answers file: one line per dialog: CODE | NONE | any other text)
emulate -L zsh
export PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
R=${0:A:h}                                         # repo (programs, sounds, app)
CONF=${UPRIGHT_CONFIG:-$HOME/.config/upright/config}
[[ -f $CONF ]] && source $CONF

NAME=${NAME:-}                                      # your name, said by the voice (empty = none)
LANGUAGE=${LANGUAGE:-en}                            # en | es
VOICE=${VOICE:-}                                    # macOS voice (say -v '?'); empty = system default
MORNING_NOTE=${MORNING_NOTE:-}                      # optional line after the time, e.g. "Standup at nine."
SQUATS=${SQUATS:-5}

D=${UPRIGHT_STATE:-$HOME/.local/state/upright}; mkdir -p $D   # state: done, pid, ok, log.txt
TODAY=$(date +%F)
[[ "$(cat $D/done 2>/dev/null)" == $TODAY ]] && exit 0
if [[ -f $D/pid ]] && kill -0 $(cat $D/pid) 2>/dev/null; then exit 0; fi
echo $$ > $D/pid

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
END=$((SECONDS+${UPRIGHT_TOTAL:-${1:-1800}}))
: > $D/dialogs

# ---------------------------------------------------------------- strings
if [[ $LANGUAGE == es ]]; then
  DAYS=(lunes martes miércoles jueves viernes sábado domingo)
  N=${NAME:+$NAME, }
  L_WAKE_DLG="DESPIERTA${NAME:+ ${(U)NAME}}\n\nEscribe este código para apagar:\n\n"
  L_WAKE_SAY="${N}párate ya y muévete. Abre la tapa y escribe el código."
  L_UP_SAY="${N}párate ya y muévete. Párate frente a la cámara."
  L_GOOD="Bien${NAME:+, $NAME}."
  L_SQUAT_INTRO="Ahora párate frente a la cámara y haz $SQUATS sentadillas."
  L_SQUAT_HOWTO="Deja la laptop mirando hacia ti y aléjate dos pasos, que se te vea de cuerpo entero. Si aparece un aviso de cámara, pulsa Permitir."
  L_WELL_DONE="Bien hecho."
  L_RETRY="No conté tus $SQUATS sentadillas. Vuelve la sirena un minuto y lo intentamos otra vez."
  L_AGAIN="Otra vez: frente a la cámara, de cuerpo entero, $SQUATS sentadillas."
  L_PLANB_SAY="No pude usar la cámara. Resuelve la suma de la pantalla."
  L_PLANB_DLG="No pude usar la cámara.\n\nResuelve esta suma:\n\n"
  L_AWAKE_SAY="¿Sigues despierto${NAME:+, $NAME}? Escribe el código de la pantalla."
  L_AWAKE_DLG="¿SIGUES DESPIERTO?\n\nEscribe este código:\n\n"
  L_SLEPT="Te volviste a dormir. Párate frente a la cámara y haz $SQUATS sentadillas."
  L_DONE="Listo${NAME:+, $NAME}. Buen día."
  T_ALARM="ALARMA"; T_PLANB="ALARMA - PLAN B"
  time_said() { local h=$(date +%-H) m=$(date +%-M)
    if (( m == 0 )); then print "Son las $h en punto"; elif (( m == 30 )); then print "Son las $h y media"; else print "Son las $h y $m"; fi; }
  date_said() { print "del ${DAYS[$(date +%u)]} $(date +%-d)"; }
else
  DAYS=(Monday Tuesday Wednesday Thursday Friday Saturday Sunday)
  N=${NAME:+$NAME, }
  L_WAKE_DLG="WAKE UP${NAME:+ ${(U)NAME}}\n\nType this code to stop the siren:\n\n"
  L_WAKE_SAY="${N}get up and move. Open the lid and type the code."
  L_UP_SAY="${N}get up and move. Stand in front of the camera."
  L_GOOD="Good${NAME:+, $NAME}."
  L_SQUAT_INTRO="Now stand in front of the camera and do $SQUATS squats."
  L_SQUAT_HOWTO="Point the laptop at you and step back two steps so your whole body is visible. If a camera prompt appears, click Allow."
  L_WELL_DONE="Well done."
  L_RETRY="I did not count $SQUATS squats. The siren comes back for a minute, then we try again."
  L_AGAIN="Again: in front of the camera, full body, $SQUATS squats."
  L_PLANB_SAY="I could not use the camera. Solve the sum on the screen."
  L_PLANB_DLG="I could not use the camera.\n\nSolve this sum:\n\n"
  L_AWAKE_SAY="Still awake${NAME:+, $NAME}? Type the code on the screen."
  L_AWAKE_DLG="STILL AWAKE?\n\nType this code:\n\n"
  L_SLEPT="You fell asleep again. Stand in front of the camera and do $SQUATS squats."
  L_DONE="All done${NAME:+, $NAME}. Have a good day."
  T_ALARM="ALARM"; T_PLANB="ALARM - PLAN B"
  time_said() { print "It is $(date +%-I:%M)" | sed 's/:00$/ o clock/'; }
  date_said() { print "on ${DAYS[$(date +%u)]} the $(date +%-d)"; }
fi
# pick the voice: config VOICE, else Paulina for Spanish, else the system default; only if installed
if [[ -z $VOICE && $LANGUAGE == es ]]; then VOICE=Paulina; fi
if [[ -n $VOICE ]] && ! say -v '?' 2>/dev/null | grep -q "^$VOICE "; then VOICE=; fi

# ---------------------------------------------------------------- helpers
log() { print -r -- "$(date '+%F %T') $*" >> $LOG; [[ $SIL == 1 ]] && print -r -- "[log] $*"; }
vol() {
  if [[ $SIL == 1 ]]; then print "[silent] volume $1"; return; fi
  osascript -e "set volume without output muted" -e "set volume output volume $1"
}
siren() {
  NSIR=$((NSIR+1))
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
  osascript -e "display dialog \"$1\" default answer \"\" with title \"$2\" buttons {\"OK\"} default button 1 giving up after $3" -e 'text returned of result' > $f 2>/dev/null &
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

# run the squat counter; sets RC (0 ok, 2 not enough squats, 3 camera, 4 permission) and REASON
run_camera() {
  local res=$D/squats.json lim=$T_SQUATS q=$(left)
  rm -f $res $res.pid $res.tmp
  (( lim > q-5 )) && lim=$((q-5))
  if (( lim < 10 )); then RC=3; REASON="out of time"; return; fi
  local args=(--goal $SQUATS --limit $lim --lang $LANGUAGE)
  [[ $SIL == 1 ]] && args+=(--silent)
  [[ -n $VOICE ]] && args+=(--voice $VOICE)
  [[ -n $UPRIGHT_FAKE_CAM ]] && args+=(--video $UPRIGHT_FAKE_CAM --real-time)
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
  local cap=$((SECONDS + T_PERMISSION + lim + 40))
  (( cap > END )) && cap=$END
  while [[ ! -s $res ]] && kill -0 $opid 2>/dev/null && (( SECONDS < cap )); do sleep 1; done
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
  case "$RC" in 0|2|3|4) ;; *) REASON="unreadable result: $(head -c 200 $res)"; RC=3;; esac
  REASON="$REASON [$used]"
}

# plan B: a sum on screen (so you are never stuck when the camera fails)
plan_b() {
  vol 70
  speak "$L_PLANB_SAY"
  while (( SECONDS < END )); do
    local a=$(rand 21 79) b=$(rand 21 79)
    local c=$((a+b)) t=$(( $(left) < 120 ? $(left) : 120 ))
    (( t < 1 )) && break
    local r=$(dialog "$L_PLANB_DLG$a + $b = ?" "$T_PLANB" $t $c)
    if [[ $r == $c ]]; then log "plan B solved ($a+$b)"; return 0; fi
    log "plan B: answer '$r' (right: $c)"
    vol 100; siren
  done
  return 1
}

# squat stage: 0 if done (or plan B solved), 1 if the total time ran out
squat_stage() {
  local cam_fails=0 tries=0
  vol 80
  while (( SECONDS < END )); do
    tries=$((tries+1))
    run_camera
    log "squats attempt $tries: rc=$RC $REASON"
    case $RC in
      0) speak "$L_WELL_DONE"; return 0;;
      2) if (( ${WITH_POSE:-0} < 20 )); then cam_fails=$((cam_fails+1)); log "the camera did not see you (camera failure #$cam_fails)"; fi;;
      4) cam_fails=$((cam_fails+1))
         [[ $REASON == *denied* || $REASON == *restricted* ]] && cam_fails=2;;
      *) cam_fails=$((cam_fails+1));;
    esac
    if (( cam_fails >= 2 || tries >= 4 )); then
      log "plan B (camera failures=$cam_fails, attempts=$tries)"
      plan_b; return $?
    fi
    (( SECONDS >= END )) && break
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
  sleep $wait_s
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
  vol ${RESTORE_VOLUME:-60}
  rm -f $D/pid
}
trap cleanup EXIT
trap 'cleanup; exit 1' INT TERM HUP

# ---------------- stage 1: siren + 6-digit code
log "start (pid $$)"
CODE=$(rand 100000 999999)
echo 0 > $D/ok
( while [[ "$(cat $D/ok)" == 0 ]]; do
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

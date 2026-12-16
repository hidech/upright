#!/bin/zsh
# End-to-end tests of upright.sh. SILENT: no sound, no volume change, no dialogs, no camera
# (a video file stands in for the camera). State goes to a temp dir; your real state is never touched.
emulate -L zsh
R=${0:A:h:h}
A=$R/upright.sh
V=$R/tests/videos
T=$(mktemp -d /tmp/upright-e2e.XXXXXX)
[[ -s $V/squat_frontal_raise.webm && -s $V/standing.mp4 && -s $V/black.mp4 && -s $V/empty.mp4 ]] || $R/tests/fetch_videos.sh >/dev/null
SQ=$V/squat_frontal_raise.webm
TODAY=$(date +%F)
fails=0
check() { # name, done expected (yes/no), pattern expected in log, [pattern that must NOT be in log]
  local d=$T/$1 h=no ok=1
  [[ "$(cat $d/done 2>/dev/null)" == $TODAY ]] && h=yes
  [[ $h == $2 ]] || ok=0
  [[ -f $d/pid ]] && ok=0
  if [[ -n $3 ]]; then grep -q -E "$3" $d/log.txt 2>/dev/null || ok=0; fi
  if [[ -n $4 ]]; then grep -q -E "$4" $d/log.txt 2>/dev/null && ok=0; fi
  if (( ok )); then print "OK    $1 (done=$h, $(cat $d/seconds) s)"; else print "FAIL  $1 (done=$h, $(cat $d/seconds) s)"; fails=$((fails+1)); sed 's/^/        /' $d/log.txt 2>/dev/null; fi
}
# env -i drops shell functions, so the timeout is a tiny perl script
cat > $T/with_timeout <<'PL'
#!/usr/bin/perl
$t=shift; $p=fork; if(!$p){setpgrp; exec @ARGV} $SIG{ALRM}=sub{kill -9,$p; exit 124}; alarm $t; waitpid $p,0; exit($?>>8)
PL
chmod +x $T/with_timeout
run() {
  local n=$1 ans=$2; shift 2
  local d=$T/$n; mkdir -p $d
  print -l ${(s:,:)ans} > $d/answers
  local t0=$SECONDS
  env -i HOME=$HOME PATH=/usr/bin:/bin:/usr/sbin:/sbin UPRIGHT_CONFIG=/dev/null UPRIGHT_SILENT=1 UPRIGHT_STATE=$d \
     UPRIGHT_FAKE_DIALOG=$d/answers UPRIGHT_T_SIREN=3 UPRIGHT_T_AWAKE=2 UPRIGHT_T_ANSWER=5 UPRIGHT_T_AFPLAY=1 \
     UPRIGHT_PLANB_CODES=2 UPRIGHT_T_PLANB_EVERY=3 "$@" \
     $T/with_timeout 400 /bin/zsh $A > $d/output.txt 2>&1
  print "$((SECONDS-t0))" > $d/seconds
}

# 1) happy path: code, 5 squats (real video, real time), answers "still awake?"
run happy "CODE,CODE" UPRIGHT_FAKE_CAM=$SQ UPRIGHT_T_SQUATS=60
check happy yes "attempt 1: rc=0" "guard"   # silent runs never start the shut-down guard
# 2) no camera at all (ffmpeg cannot open it) twice -> plan B: 2 codes in a row (shortened) -> done
run broken_camera "CODE,CODE,CODE,CODE" UPRIGHT_FAKE_CAM=/does/not/exist.mp4 UPRIGHT_T_SQUATS=20
check broken_camera yes "plan B solved"
grep -q "plan B (hard camera failures=2" $T/broken_camera/log.txt || { print "FAIL  broken_camera (not 2 hard failures)"; fails=$((fails+1)); }
# 3) stands but never squats: 4 attempts seen -> plan B; a wrong code restarts the count
run no_squats "CODE,123,CODE,CODE,CODE" UPRIGHT_FAKE_CAM=$V/standing.mp4 UPRIGHT_T_SQUATS=12
check no_squats yes "plan B \\(hard camera failures=0, attempts seen=4"
grep -q "count restarts" $T/no_squats/log.txt && grep -q "code 2/2 ok" $T/no_squats/log.txt \
  || { print "FAIL  no_squats (plan B did not restart after the wrong code)"; fails=$((fails+1)); }
# 4) does not answer "still awake?" -> siren and the squats repeat -> done
#    (Spanish, and a name with quotes and a backslash: it must not break anything)
cat > $T/conf_quotes <<'CF'
NAME='Ana "La\ O'\''Neil"'
LANGUAGE=es
CF
run fell_asleep "CODE,NONE" UPRIGHT_FAKE_CAM=$SQ UPRIGHT_T_SQUATS=60 UPRIGHT_CONFIG=$T/conf_quotes
check fell_asleep yes "without the right answer"
# 5) never types the code: total cap 15 s -> not done, pid removed
run never_code "NONE,NONE,NONE,NONE,NONE,NONE,NONE,NONE,NONE,NONE,NONE,NONE,NONE,NONE,NONE,NONE" UPRIGHT_TOTAL=15
check never_code no "code was not typed"
# 6) already done today -> exits at once, no log
d=$T/already_done; mkdir -p $d; print $TODAY > $d/done
env -i HOME=$HOME PATH=/usr/bin:/bin UPRIGHT_CONFIG=/dev/null UPRIGHT_SILENT=1 UPRIGHT_STATE=$d $T/with_timeout 10 /bin/zsh $A > $d/output.txt 2>&1
if [[ ! -f $d/log.txt && ! -f $d/pid ]]; then print "OK    already_done (exits without doing anything)"; else print "FAIL  already_done"; fails=$((fails+1)); fi
# 7) another instance alive (pid of a live upright.sh) -> exits at once, keeps the other pid
d=$T/other_alive; mkdir -p $d; /bin/zsh -c 'sleep 30; :' $T/upright.sh & SP=$!; print $SP > $d/pid
env -i HOME=$HOME PATH=/usr/bin:/bin UPRIGHT_CONFIG=/dev/null UPRIGHT_SILENT=1 UPRIGHT_STATE=$d $T/with_timeout 10 /bin/zsh $A > $d/output.txt 2>&1
if [[ ! -f $d/log.txt && "$(cat $d/pid)" == $SP ]]; then print "OK    other_alive (respects the pid)"; else print "FAIL  other_alive"; fails=$((fails+1)); fi
kill $SP 2>/dev/null
# 8) without the .app (python directly)
run no_app "CODE,CODE" UPRIGHT_FAKE_CAM=$SQ UPRIGHT_T_SQUATS=60 UPRIGHT_NO_APP=1
check no_app yes "attempt 1: rc=0.*\[python\]"
# 9) total time runs out during squats -> not done, ends on time
run cap_during_squats "CODE" UPRIGHT_FAKE_CAM=$V/standing.mp4 UPRIGHT_T_SQUATS=180 UPRIGHT_TOTAL=40
check cap_during_squats no "total time ran out during squats|plan B"
# 10) camera covered (black image) every time: retries with the siren, NEVER plan B, never done
run covered "CODE" UPRIGHT_FAKE_CAM=$V/black.mp4 UPRIGHT_T_SQUATS=60 UPRIGHT_TOTAL=50
check covered no "camera covered / no image: retry" "plan B"
# 11) nobody in front of the camera (empty room): retries, NEVER plan B
run nobody "CODE" UPRIGHT_FAKE_CAM=$V/empty.mp4 UPRIGHT_T_SQUATS=60 UPRIGHT_TOTAL=45
check nobody no "nobody in front of the camera: retry" "plan B"
# 12) stale pid: the pid file points to a live process that is NOT upright (pid reused after kill -9) -> it rings
d=$T/stale_pid; mkdir -p $d; sleep 30 & SP=$!; print $SP > $d/pid
print -l NONE NONE NONE NONE NONE NONE > $d/answers
env -i HOME=$HOME PATH=/usr/bin:/bin UPRIGHT_CONFIG=/dev/null UPRIGHT_SILENT=1 UPRIGHT_STATE=$d UPRIGHT_FAKE_DIALOG=$d/answers \
  UPRIGHT_TOTAL=4 UPRIGHT_T_AFPLAY=1 $T/with_timeout 20 /bin/zsh $A > $d/output.txt 2>&1
if grep -q "start (pid" $d/log.txt 2>/dev/null; then print "OK    stale_pid (a reused pid does not silence the alarm)"; else print "FAIL  stale_pid"; fails=$((fails+1)); fi
kill $SP 2>/dev/null
# 13) kill -9 during stage 1: the dialog loop must stop by itself (no orphan showing dialogs)
d=$T/killed; mkdir -p $d; repeat 60 print NONE >> $d/answers
env -i HOME=$HOME PATH=/usr/bin:/bin UPRIGHT_CONFIG=/dev/null UPRIGHT_SILENT=1 UPRIGHT_STATE=$d UPRIGHT_FAKE_DIALOG=$d/answers \
  UPRIGHT_T_AFPLAY=1 /bin/zsh $A > $d/output.txt 2>&1 &
sleep 4; kill -9 $(cat $d/pid) 2>/dev/null; sleep 3
n1=$(wc -l < $d/answers); sleep 4; n2=$(wc -l < $d/answers)
if (( n1 == n2 )); then print "OK    killed (no orphan dialog loop after kill -9)"; else print "FAIL  killed ($n1 -> $n2 answers consumed after the kill)"; fails=$((fails+1)); fi
# ---- launchd window (UPRIGHT_LAUNCHD=1: calendar, RunAtLoad at login / reboot / install)
cat > $T/conf_sched <<'CF'
DAYS="1 2 3 4 5 6 7"
TIMES="07:30 07:35 07:40"
GUARD_MINUTES=30
RING_UNTIL=12:00
CF
quiet() { # name, extra env...: launchd start that must do NOTHING (no log, no pid)
  local n=$1; shift; local d=$T/$n; mkdir -p $d
  env -i HOME=$HOME PATH=/usr/bin:/bin UPRIGHT_CONFIG=$T/conf_sched UPRIGHT_SILENT=1 UPRIGHT_STATE=$d UPRIGHT_LAUNCHD=1 "$@" \
    $T/with_timeout 10 /bin/zsh $A > $d/output.txt 2>&1
  if [[ ! -f $d/log.txt && ! -f $d/pid ]]; then print "OK    $n (silent: outside the window)"; else print "FAIL  $n"; fails=$((fails+1)); cat $d/log.txt 2>/dev/null; fi
}
# 14) loaded at night (login / install at 03:00): nothing
quiet window_night UPRIGHT_NOW=03:00
# 15) after RING_UNTIL: nothing
quiet window_late UPRIGHT_NOW=12:00
# 16) a day not in DAYS: nothing
print 'DAYS="1"\nTIMES="07:30"' > $T/conf_monday
d=$T/window_day; mkdir -p $d
env -i HOME=$HOME PATH=/usr/bin:/bin UPRIGHT_CONFIG=$T/conf_monday UPRIGHT_SILENT=1 UPRIGHT_STATE=$d UPRIGHT_LAUNCHD=1 \
  UPRIGHT_NOW=07:30 UPRIGHT_WEEKDAY=2 $T/with_timeout 10 /bin/zsh $A > $d/output.txt 2>&1
if [[ ! -f $d/log.txt ]]; then print "OK    window_day (silent on a day off)"; else print "FAIL  window_day"; fails=$((fails+1)); fi
# 17) shut down to escape, back on at 09:10, logs in -> RunAtLoad rings (not done today)
run login_after_shutdown "NONE,NONE,NONE,NONE" UPRIGHT_CONFIG=$T/conf_sched UPRIGHT_LAUNCHD=1 UPRIGHT_NOW=09:10 UPRIGHT_TOTAL=4
check login_after_shutdown no "start \(pid [0-9]+, launchd\)"
# 18) armed 20 min before: the guard runs, refuses a quit (the same Apple Event a Shut Down sends), then it
#     rings, and the guard is gone when the alarm ends. Silent, but this one does start the (invisible) guard.
G=$R/build/UprightGuard.app/Contents/MacOS/UprightGuard
if [[ -x $G ]]; then
  d=$T/armed; mkdir -p $d; print -l NONE NONE NONE NONE > $d/answers
  env -i HOME=$HOME PATH=/usr/bin:/bin UPRIGHT_CONFIG=$T/conf_sched UPRIGHT_SILENT=1 UPRIGHT_STATE=$d UPRIGHT_FAKE_DIALOG=$d/answers \
    UPRIGHT_LAUNCHD=1 UPRIGHT_NOW=07:10 UPRIGHT_T_ARMED=8 UPRIGHT_TOTAL=4 UPRIGHT_T_AFPLAY=1 UPRIGHT_GUARD_TEST=1 \
    $T/with_timeout 40 /bin/zsh $A > $d/output.txt 2>&1 &
  BG=$!
  for i in {1..20}; do grep -q "guard: on" $d/log.txt 2>/dev/null && break; sleep 0.5; done
  gp=$(pgrep -f "UprightGuard --pid $(cat $d/pid 2>/dev/null) ")
  # in the background with a deadline: with the lid closed osascript has been seen hanging on exit
  osascript -e 'tell application id "io.github.isjunrod.upright.guard" to quit' > $d/quit.txt 2>&1 &
  QP=$!; for i in {1..20}; do kill -0 $QP 2>/dev/null || break; sleep 0.5; done
  q=$(cat $d/quit.txt)
  wait $BG; sleep 3
  ok=1
  grep -q "armed: rings at 07:30" $d/log.txt || ok=0
  grep -q "guard: blocked a quit request" $d/log.txt || ok=0
  [[ $q == *-128* ]] || ok=0                      # "User canceled": the quit was refused
  grep -q "start (pid" $d/log.txt || ok=0
  [[ -n $gp ]] && kill -0 $gp 2>/dev/null && ok=0  # the guard never outlives the alarm
  [[ -f $d/pid ]] && ok=0
  if (( ok )); then print "OK    armed (guard blocks quit/shut down, then rings, then goes away)"
  else print "FAIL  armed (quit answer: $q)"; fails=$((fails+1)); sed 's/^/        /' $d/log.txt; fi
else
  print "SKIP  armed (no build/UprightGuard.app: run ./install.sh)"
fi
print "logs: $T"
print "fails: $fails"
exit $fails

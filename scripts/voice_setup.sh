#!/bin/zsh
# Turn on voice input (talk to upright during the squats: "can you see me?", "how many?").
# Run it once while you are awake: macOS asks "Upright Listen" for the microphone and for speech
# recognition. Click Allow twice. Recognition runs on this Mac only (it refuses to use the network).
# Until both are allowed, upright never asks at 7 a.m.: it just runs without voice input.
emulate -L zsh
R=${0:A:h:h}
CONF=${UPRIGHT_CONFIG:-$HOME/.config/upright/config}
[[ -f $CONF ]] && source $CONF
LANG_ID=en-US; [[ ${LANGUAGE:-en} == es ]] && LANG_ID=es-MX
A=$R/build/UprightListen.app
[[ -x $A/Contents/MacOS/UprightListen ]] || { print "Missing $A: run ./install.sh first"; exit 1; }
T=$(mktemp -d)
/usr/bin/open -n -W --stdout $T/out --stderr $T/err $A --args --request --lang $LANG_ID
cat $T/out
STATE=${UPRIGHT_STATE:-$HOME/.local/state/upright}; mkdir -p $STATE
if grep -q "mic=authorized speech=authorized ondevice=yes" $T/out; then
  print $LANG_ID > $STATE/voice.on
  print "Voice input is ON. During the squats, ask: \"can you see me?\" or \"how many?\""
else
  rm -f $STATE/voice.on
  print "Voice input is still OFF. Allow \"Upright Listen\" in System Settings > Privacy & Security >"
  print "Microphone and > Speech Recognition, then run this again. (ondevice=no: download the $LANG_ID"
  print "dictation language in System Settings > Keyboard > Dictation.)"
fi

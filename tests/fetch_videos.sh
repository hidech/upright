#!/usr/bin/env bash
# Test videos for the end-to-end test (not redistributed here; downloaded from Wikimedia Commons).
#   squat_frontal_raise.webm: "Squat and Frontal Raise", Taco fleur, CC BY-SA 4.0
#     https://commons.wikimedia.org/wiki/File:Squat_and_Frontal_Raise.webm
#   standing.mp4: one standing frame (t=1.4 s) held for 12 s (a person who stands but never squats)
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p videos
U=https://upload.wikimedia.org/wikipedia/commons/7/7f/Squat_and_Frontal_Raise.webm
[ -s videos/squat_frontal_raise.webm ] || curl -sSfL -A "upright-tests/0.1" -o videos/squat_frontal_raise.webm "$U"
if [ ! -s videos/standing.mp4 ]; then
  ffmpeg -nostdin -v error -y -ss 1.4 -i videos/squat_frontal_raise.webm -frames:v 1 videos/standing.png
  ffmpeg -nostdin -v error -y -loop 1 -framerate 25 -i videos/standing.png -t 12 -an -c:v libx264 -pix_fmt yuv420p \
    -vf "scale=trunc(iw/2)*2:trunc(ih/2)*2" videos/standing.mp4
  rm -f videos/standing.png
fi
ls -la videos

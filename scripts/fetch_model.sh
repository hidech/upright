#!/usr/bin/env bash
# Download the MediaPipe Pose Landmarker model (from Google; MediaPipe is Apache-2.0, see the model card for the model) to models/.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p models
U=https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_full/float16/latest/pose_landmarker_full.task
[ -s models/pose_landmarker_full.task ] || curl -sSfL -o models/pose_landmarker_full.task "$U"
ls -la models/pose_landmarker_full.task

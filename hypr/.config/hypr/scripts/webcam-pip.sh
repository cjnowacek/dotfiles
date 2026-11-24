#!/usr/bin/env bash
# webcam-pip — toggle a small always-on-top webcam window (mpv), replacing the
# "keep OBS open just to see the camera" habit.
#
# Placement is NOT done here: mpv's --ontop / --geometry / --no-border are
# ignored on Wayland. The window rule `webcam-pip` in hosts/desktop/host.lua
# matches the app-id below and floats, pins and parks it bottom-right on
# HDMI-A-1.
#
# The camera only does 1080p30 as MJPEG (YUYV tops out at 5 fps), hence the
# explicit input_format. V4L2 allows one reader: if OBS (or a browser call) has
# the camera, mpv fails with "Device or resource busy" and this says so.
#
# Usage:
#   webcam-pip              toggle /dev/video0
#   webcam-pip /dev/video2  toggle another camera
#   WEBCAM_PIP_SRC=<url>    play something else in the same window (testing)

APP_ID=webcam-pip
DEV=${1:-/dev/video0}
SRC=${WEBCAM_PIP_SRC:-av://v4l2:$DEV}

if pkill -f -- "^mpv .*--wayland-app-id=$APP_ID"; then
    exit 0
fi

opts=()
[[ -z ${WEBCAM_PIP_SRC:-} ]] &&
    opts+=(--demuxer-lavf-o=input_format=mjpeg,video_size=1920x1080,framerate=30)

log=$(mpv "$SRC" "${opts[@]}" \
    --profile=low-latency --untimed --no-audio --no-osc --no-cache \
    --wayland-app-id="$APP_ID" --title="Webcam" \
    --msg-level=all=error 2>&1)
rc=$?

# Toggling off kills mpv with SIGTERM, which is also a non-zero exit; only a
# death in the first seconds is a failure to open the camera.
if (( rc != 0 && SECONDS < 5 )); then
    holder=$(fuser "$DEV" 2>/dev/null | xargs -r ps -o comm= -p | sort -u | paste -sd, -)
    notify-send -u critical "webcam-pip" \
        "mpv could not open $DEV${holder:+ (in use by: $holder)}"$'\n'"${log##*$'\n'}"
fi
exit $rc

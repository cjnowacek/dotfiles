#!/usr/bin/env bash
# Screen-share picker for xdg-desktop-portal-hyprland (xdph.conf:
# screencopy:custom_picker_binary).
#
# Normally this just runs the stock picker. While `away-mode on`, nobody is
# at the desk to click it, so it answers by itself with one whole monitor.
# That is what lets Sunshine (Flatpak, portal capture only) start a stream
# unattended. Side effect: in away mode EVERY share request is granted.
#
# Answer format read by xdph: [SELECTION]<flags>/<type>:<name>
# flag r = allow a restore token.
flag="${XDG_STATE_HOME:-$HOME/.local/state}/away-mode"
output="HDMI-A-1" # right monitor; DP-1 is the left one

if [[ -e $flag ]]; then
  echo "[SELECTION]r/screen:$output"
  exit 0
fi
exec hyprland-share-picker "$@"

#!/usr/bin/env bash
# away-mode on|off|status|idle
#
# While away mode is on, the desktop never auto-suspends, so it stays
# reachable over Tailscale (SSH, Sunshine). The flag is a file, so it
# survives a Hyprland restart and a reboot.
#
# `idle` is what hypridle calls at its suspend timeout: it suspends unless
# away mode is on.
flag="${XDG_STATE_HOME:-$HOME/.local/state}/away-mode"

case "${1:-status}" in
  on)
    mkdir -p "$(dirname "$flag")" && date -Is >"$flag"
    notify-send "Away mode on" "Auto-suspend disabled. Run 'away-mode off' when home." 2>/dev/null
    echo "away mode on: auto-suspend disabled"
    ;;
  off)
    rm -f "$flag"
    notify-send "Away mode off" "Auto-suspend after 10 min idle is back." 2>/dev/null
    echo "away mode off: auto-suspend enabled"
    ;;
  status)
    if [[ -e $flag ]]; then echo "on (since $(cat "$flag"))"; else echo "off"; fi
    ;;
  idle)
    [[ -e $flag ]] && exit 0
    exec systemctl suspend
    ;;
  *)
    echo "usage: away-mode on|off|status" >&2
    exit 2
    ;;
esac

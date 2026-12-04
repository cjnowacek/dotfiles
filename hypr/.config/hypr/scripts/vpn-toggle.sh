#!/usr/bin/env bash
# vpn-toggle — bring the Proton VPN WireGuard tunnel up or down.
#
# The tunnel is plain wg-quick on /etc/wireguard/proton.conf (2026-12-04): the
# official Proton app needs NetworkManager and this machine runs
# systemd-networkd + iwd. wg-quick needs root, and a keybind cannot answer a
# password prompt, so this relies on a sudoers rule for exactly these two
# commands (/etc/sudoers.d/vpn-toggle):
#
#   seejay ALL=(root) NOPASSWD: /usr/bin/wg-quick up proton, /usr/bin/wg-quick down proton
#
# Usage:
#   vpn-toggle            toggle
#   vpn-toggle up|down    force a state
#   vpn-toggle status     report only
#
# "Up" is only reported after a WireGuard handshake: the interface comes up and
# takes the default route even when the key has expired, which looks like
# "internet is dead". In that case the tunnel is taken down again.
# Keybind: SUPER+SHIFT+V (hosts/desktop/host.lua).

set -uo pipefail

IFACE=${VPN_IFACE:-proton}

notify() {
    local urgency=$1; shift
    command -v notify-send >/dev/null && notify-send -u "$urgency" "VPN" "$*" || true
    pkill -RTMIN+8 -x waybar 2>/dev/null || true   # refresh the custom/vpn module
    echo "$*"
}

is_up() { ip link show "$IFACE" >/dev/null 2>&1; }

# Bytes received from the peer; >0 means a handshake completed. Readable
# without root, unlike `wg show`.
rx_bytes() { cat "/sys/class/net/$IFACE/statistics/rx_bytes" 2>/dev/null || echo 0; }

run() {
    local out
    if ! out=$(sudo -n /usr/bin/wg-quick "$1" "$IFACE" 2>&1); then
        if grep -q 'password is required' <<<"$out"; then
            notify critical "No sudoers rule for wg-quick: see the header of $(basename "$0")."
        else
            notify critical "wg-quick $1 failed: $(tail -n1 <<<"$out")"
        fi
        return 1
    fi
}

up() {
    run up || return 1
    for _ in {1..16}; do
        (( $(rx_bytes) > 0 )) && { notify normal "Connected ($IFACE)."; return 0; }
        sleep 0.5
    done
    run down
    notify critical "No handshake after 8 s (expired key or endpoint down). Tunnel taken down again."
    return 1
}

down() { run down && notify normal "Disconnected."; }

case "${1:-toggle}" in
    up)     is_up && notify low "Already connected." || up ;;
    down)   is_up && down || notify low "Already disconnected." ;;
    toggle) if is_up; then down; else up; fi ;;
    status) is_up && echo "up" || echo "down" ;;
    -h|--help) sed -n '2,21p' "$0" ;;
    *) echo "usage: $(basename "$0") [up|down|toggle|status]" >&2; exit 2 ;;
esac

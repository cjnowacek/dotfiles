#!/usr/bin/env bash
# bt-menu — the drop-down under waybar's bluetooth module, drawn with wofi.
#
# Lists the devices bluez knows (connected first, then paired, then ones seen
# in a scan). Picking a device toggles it: connected -> disconnect, paired ->
# connect, new -> pair + trust + connect. Two more rows scan for new devices
# and switch the radio on or off.
#
# Usage: bt-menu.sh          open the menu
#        bt-menu.sh scan     scan for 10 s first, then open the menu
set -uo pipefail

notify() { command -v notify-send >/dev/null && notify-send -u "${2:-low}" "Bluetooth" "$1" || true; }

# Anchored under the module (right side of the bar) instead of wofi's centre.
menu() {
    local lines=$1
    wofi --dmenu --insensitive --cache-file /dev/null --prompt "Bluetooth" \
        --location top_right --xoffset -340 --yoffset 6 \
        --width 380 --height $(( 84 + lines * 40 ))
}

powered() { bluetoothctl show | grep -q 'Powered: yes'; }

scan() {
    notify "Scanning for 10 s…"
    bluetoothctl --timeout 10 scan on >/dev/null 2>&1
}

if ! bluetoothctl show >/dev/null 2>&1; then
    notify "No controller (is bluetooth.service running?)" normal
    exit 1
fi

[[ ${1:-} == scan ]] && powered && scan

declare -A mac_of=()
connected=() paired=() seen=()

if powered; then
    while read -r _ mac _; do
        [[ $mac =~ ^([0-9A-F]{2}:){5}[0-9A-F]{2}$ ]] || continue
        info=$(bluetoothctl info "$mac")
        name=$(sed -n 's/^\tAlias: //p' <<<"$info")
        # A device that never sent a name shows its address with dashes: noise.
        [[ -z $name || $name == "${mac//:/-}" ]] && continue
        batt=$(sed -n 's/^\tBattery Percentage: .*(\([0-9]*\))/\1/p' <<<"$info")
        if grep -q 'Connected: yes' <<<"$info"; then
            line="●  $name${batt:+  $batt%}  — connected"
            connected+=("$line")
        elif grep -q 'Paired: yes' <<<"$info"; then
            line="○  $name"
            paired+=("$line")
        else
            line="+  $name  — new"
            seen+=("$line")
        fi
        mac_of[$line]=$mac
    done < <(bluetoothctl devices)
    rows=("${connected[@]}" "${paired[@]}" "${seen[@]}" "Scan for new devices" "Turn Bluetooth off")
else
    rows=("Turn Bluetooth on")
fi

choice=$(printf '%s\n' "${rows[@]}" | menu "${#rows[@]}") || exit 0
[[ -n $choice ]] || exit 0

case "$choice" in
"Scan for new devices") exec "$0" scan ;;
"Turn Bluetooth off")   bluetoothctl power off >/dev/null; exit 0 ;;
"Turn Bluetooth on")    bluetoothctl power on >/dev/null; exit 0 ;;
esac

mac=${mac_of[$choice]:-}
[[ -n $mac ]] || exit 0
name=$(bluetoothctl info "$mac" | sed -n 's/^\tAlias: //p')

case "$choice" in
"● "*)
    bluetoothctl disconnect "$mac" >/dev/null 2>&1
    notify "$name disconnected"
    ;;
"○ "*)
    notify "Connecting to $name…"
    if out=$(bluetoothctl connect "$mac" 2>&1); then
        notify "$name connected"
    else
        notify "$name: $(tail -n1 <<<"$out")" normal
    fi
    ;;
"+ "*)
    notify "Pairing with $name…"
    if out=$(bluetoothctl pair "$mac" 2>&1) && bluetoothctl trust "$mac" >/dev/null 2>&1 \
        && out=$(bluetoothctl connect "$mac" 2>&1); then
        notify "$name paired and connected"
    else
        notify "$name: $(tail -n1 <<<"$out")" normal
    fi
    ;;
esac

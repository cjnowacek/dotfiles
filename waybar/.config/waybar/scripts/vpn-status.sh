#!/usr/bin/env bash
# Waybar custom module: Proton VPN (wg-quick tunnel) status.
# Outputs JSON: {text, tooltip, class}. Toggled by hypr/scripts/vpn-toggle.sh,
# which pokes this module with SIGRTMIN+8 so the bar follows at once.
IFACE=${VPN_IFACE:-proton}
STATS=/sys/class/net/$IFACE/statistics
# Icons as JSON \u escapes (Nerd Font md-shield_lock U+F099D, md-shield_off
# U+F099E), which waybar decodes: a raw glyph is what editors strip.
ICON_UP='󰦝  VPN'
ICON_DOWN='󰦞  VPN off'

if [ -d "$STATS" ]; then
    rx=$(numfmt --to=iec <"$STATS/rx_bytes" 2>/dev/null)
    tx=$(numfmt --to=iec <"$STATS/tx_bytes" 2>/dev/null)
    if [ "$(cat "$STATS/rx_bytes" 2>/dev/null || echo 0)" -gt 0 ]; then
        printf '{"text":"%s","tooltip":"Proton VPN connected (%s)\\nReceived %s  •  Sent %s\\nClick: disconnect","class":"connected"}\n' "$ICON_UP" "$IFACE" "$rx" "$tx"
    else
        # Interface up but nothing has come back: no handshake (yet).
        printf '{"text":"%s","tooltip":"Tunnel %s is up but nothing received: no handshake\\nClick: disconnect","class":"stalled"}\n' "$ICON_UP" "$IFACE"
    fi
else
    printf '{"text":"%s","tooltip":"Proton VPN disconnected\\nClick: connect","class":"disconnected"}\n' "$ICON_DOWN"
fi

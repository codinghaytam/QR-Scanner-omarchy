#!/usr/bin/env bash
# Install Wi-Fi QR on Omarchy: script, app launcher entry, Super+Ctrl+W binding.
set -euo pipefail
cd "$(dirname "$0")"

command -v zbarcam >/dev/null || omarchy pkg add zbar
command -v omarchy-network-wifi >/dev/null || { echo "Omarchy 4 or newer is required" >&2; exit 1; }
command -v nmcli >/dev/null || { echo "NetworkManager (nmcli) is required" >&2; exit 1; }

install -Dm755 wifi-qr "$HOME/.local/bin/wifi-qr"
install -Dm644 wifi-qr.desktop "$HOME/.local/share/applications/wifi-qr.desktop"
sed -i "s|^Exec=.*|Exec=$HOME/.local/bin/wifi-qr|" "$HOME/.local/share/applications/wifi-qr.desktop"

bindings="$HOME/.config/hypr/bindings.lua"
if [[ -f $bindings ]] && ! grep -q "wifi-qr" "$bindings"; then
  cp "$bindings" "$bindings.bak.$(date +%s)"
  cat >> "$bindings" <<LUA

-- Join a Wi-Fi network by scanning its share QR code with the webcam.
o.bind("SUPER + CTRL + W", "Wi-Fi QR scan", { launch = "$HOME/.local/bin/wifi-qr" })
LUA
  hyprctl reload >/dev/null 2>&1 || true
fi

echo "Installed. Open \"Wi-Fi QR\" from the launcher or press Super + Ctrl + W."

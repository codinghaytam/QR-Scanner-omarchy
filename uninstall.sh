#!/usr/bin/env bash
set -euo pipefail
rm -f "$HOME/.local/bin/wifi-qr" "$HOME/.local/share/applications/wifi-qr.desktop"
bindings="$HOME/.config/hypr/bindings.lua"
if [[ -f $bindings ]]; then
  sed -i '/Join a Wi-Fi network by scanning its share QR code/d;/wifi-qr/d' "$bindings"
  hyprctl reload >/dev/null 2>&1 || true
fi
rm -f "$HOME/.local/share/applications/quick-switch.desktop"
omarchy plugin disable haytam.quick-switch >/dev/null 2>&1 || true
rm -rf "$HOME/.config/omarchy/plugins/haytam.quick-switch"
omarchy restart shell >/dev/null 2>&1 || true
echo "Removed Wi-Fi QR and Quick Switch."

#!/usr/bin/env bash
set -euo pipefail
rm -f "$HOME/.local/bin/wifi-qr" "$HOME/.local/share/applications/wifi-qr.desktop"
bindings="$HOME/.config/hypr/bindings.lua"
if [[ -f $bindings ]]; then
  sed -i '/Join a Wi-Fi network by scanning its share QR code/d;/wifi-qr/d' "$bindings"
  hyprctl reload >/dev/null 2>&1 || true
fi
for id in haytam.keyboard-layouts haytam.wifi-qr; do
  omarchy plugin disable "$id" >/dev/null 2>&1 || true
  rm -rf "$HOME/.config/omarchy/plugins/$id"
done
omarchy restart shell >/dev/null 2>&1 || true
echo "Removed the Keyboard Layouts and Wi-Fi QR plugins."

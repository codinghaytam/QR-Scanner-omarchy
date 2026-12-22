#!/usr/bin/env bash
set -euo pipefail
rm -f "$HOME/.local/bin/wifi-qr" "$HOME/.local/share/applications/wifi-qr.desktop"
rm -f "$HOME/.local/bin/omarchy-addons" "$HOME/.local/share/applications/omarchy-addons.desktop" \
  "$HOME/.local/share/icons/hicolor/scalable/apps/omarchy-addons.svg"
rm -rf "$HOME/.local/share/licenses/omarchy-addons" "$HOME/.local/state/omarchy-addons"
rm -f "$HOME/.local/state/omarchy/toggles/hypr/keep-keyboard-layout.lua"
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
echo "Removed Omarchy Add-ons and the Keyboard Layouts and Wi-Fi QR plugins."

#!/usr/bin/env bash
# Install on Omarchy: the Wi-Fi QR script, its launcher entry and Super+Ctrl+W
# binding, and the Keyboard Layouts and Wi-Fi QR plugins.
set -euo pipefail
cd "$(dirname "$0")"

command -v zbarcam >/dev/null || omarchy pkg add zbar
command -v omarchy-network-wifi >/dev/null || { echo "Omarchy 4 or newer is required" >&2; exit 1; }
/usr/bin/python3 -c "import yaml" 2>/dev/null || omarchy pkg add python-yaml
command -v nmcli >/dev/null || { echo "NetworkManager (nmcli) is required" >&2; exit 1; }

install -Dm755 plugins/wifi-qr/wifi-qr "$HOME/.local/bin/wifi-qr"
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

# The plugins. One that was installed before stays on or off the bar, as it was.
plugins="$HOME/.config/omarchy/plugins"
added=()
for name in keyboard-layouts wifi-qr; do
  [[ -d $plugins/haytam.$name ]] || added+=("haytam.$name")
  rm -rf "$plugins/haytam.$name"
  mkdir -p "$plugins/haytam.$name"
  cp -r "plugins/$name/." "$plugins/haytam.$name/"
done
# The shell keeps old plugin code until it restarts.
omarchy restart shell >/dev/null
for id in "${added[@]}"; do
  omarchy bar put "$id" --before omarchy.keyboard-layout
done

# Quick Switch was both plugins in one.
if [[ -d $plugins/haytam.quick-switch ]]; then
  omarchy plugin disable haytam.quick-switch >/dev/null || true
  rm -rf "$plugins/haytam.quick-switch" "$HOME/.local/share/applications/quick-switch.desktop"
fi

echo "Installed. Open \"Wi-Fi QR\" from the launcher or press Super + Ctrl + W."

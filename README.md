# Omarchy Add-ons

Plugins for the Omarchy bar:

- **Keyboard Layouts** switches, installs and reorders keyboard layouts.
- **Wi-Fi QR** joins or shares a Wi-Fi network with a QR code.

Each one works alone, so you can keep one on the bar and turn the other off.

## Install

```bash
git clone https://github.com/codinghaytam/QR-Scanner-omarchy.git
cd QR-Scanner-omarchy
./install.sh
```

This installs `zbar` and `python-yaml` if they're missing, puts both plugins on the bar, and binds the camera scan to **Super + Ctrl + W**. The Omarchy shell restarts once.

## Keyboard Layouts

The bar button shows the active layout. Click it to open the panel. Scroll on it or right-click it for the next layout.

- **Switch.** Click a layout, or press its number.
- **Install.** Search by name or format, such as "azerty", "dvorak" or "arabic", and click the result.
- **Reorder.** Omarchy shortcuts follow the first layout, and the arrow moves a layout up.

Linux allows four layouts at once. To switch from a hotkey, bind `omarchy-shell haytam.keyboard-layouts next` or `previous`.

## Wi-Fi QR

Join a network by showing your phone's "Share Wi-Fi" QR code to the webcam. Handy for networks where you never see the password, such as networks that give each device a generated one.

1. Press **Super + Ctrl + W**, or click the bar button and pick **Camera**.
2. On your phone, open Wi-Fi, tap the network, then tap **Share**.
3. Hold the QR code up to the camera.

The laptop connects through NetworkManager and saves the network with auto-connect on. If no code is seen within 90 seconds, the scan stops. The password is never printed, shown, or passed as a command argument.

If the code is on your screen, for example in a chat or a video call, pick **On screen**. It searches the whole screen first and asks you to select the code if it can't find one.

The panel also shows a QR code for the network you are on, reconnects to saved networks nearby, and turns Wi-Fi on and off. The code contains the Wi-Fi password, so only show it to people you want on the network. `omarchy-shell haytam.wifi-qr share` opens it from a hotkey.

From a terminal, run `wifi-qr`, `wifi-qr /dev/video1` for another camera, or `wifi-qr --screen`.

## Requirements

Omarchy 4 (Hyprland), NetworkManager, `zbar`, Python 3 with `python-yaml`, a webcam.

## Tests

```bash
python3 -m unittest discover tests
node tests/model.test.js
node tests/wifi-model.test.js
```

## Uninstall

```bash
./uninstall.sh
```

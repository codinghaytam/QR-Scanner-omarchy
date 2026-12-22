# Wi-Fi QR and Quick Switch for Omarchy

Two tools for the Omarchy desktop:

- **Wi-Fi QR** joins a Wi-Fi network from a QR code.
- **Quick Switch** is a bar widget that switches and installs keyboard layouts.

Join a Wi-Fi network by showing your phone's "Share Wi-Fi" QR code to the laptop webcam. Handy for networks where you never see the password, such as networks that give each device a generated one.

## Install

```bash
git clone https://github.com/codinghaytam/QR-Scanner-omarchy.git
cd QR-Scanner-omarchy
./install.sh
```

This installs `zbar` if it's missing, adds **Wi-Fi QR** to the app launcher and binds it to **Super + Ctrl + W**. It also puts Quick Switch on the bar, which restarts the Omarchy shell once.

## Wi-Fi QR

1. Press **Super + Ctrl + W** (or launch "Wi-Fi QR").
2. On your phone, open Wi-Fi, tap the network, then tap **Share**.
3. Hold the QR code up to the camera.

The webcam window closes once the code is read. The laptop connects through NetworkManager and saves the network with auto-connect on. Notifications show the result. The password is never printed, shown, or passed as a command argument.

If the code is on your screen, for example in a chat or a video call, run `wifi-qr --screen`. It searches the whole screen first and asks you to select the code if it can't find one.

Use another camera with `wifi-qr /dev/video1`. If no code is seen within 90 seconds, the scan stops.

## Quick Switch

The bar button shows the active layout. Click it, or launch "Quick Switch", to open the panel. Scroll on it or right-click it for the next layout.

- **Switch.** Click a layout, or press its number.
- **Install.** Search by name or format, such as "azerty", "dvorak" or "arabic", and click the result.
- **Reorder.** Omarchy shortcuts follow the first layout, and the arrow moves a layout up.

Linux allows four layouts at once.

The **Connect** page joins a network with Wi-Fi QR, from the camera or the screen. It also shows a QR code for the network you are on, reconnects to saved networks nearby, and turns Wi-Fi on and off. The code contains the Wi-Fi password, so only show it to people you want on the network.

The **Settings** page sets where the button sits on the bar, what it shows, what a left click does, which page opens first, and which camera to use. It can also hide the layout indicator that comes with Omarchy, which appears next to this one when you have two layouts.

To switch from a hotkey, bind `omarchy-shell haytam.quick-switch next` or `previous`. Use `share` to show the QR code.

## Requirements

Omarchy 4 (Hyprland), NetworkManager, `zbar`, Python 3 with `python-yaml`, a webcam.

## Tests

```bash
python3 -m unittest discover tests
node tests/model.test.js
```

## Uninstall

```bash
./uninstall.sh
```

# Wi-Fi QR for Omarchy

Join a Wi-Fi network by showing your phone's "Share Wi-Fi" QR code to the laptop webcam. Handy for networks where you never see the password, such as networks that give each device a generated one.

## Install

```bash
git clone https://github.com/codinghaytam/QR-Scanner-omarchy.git
cd QR-Scanner-omarchy
./install.sh
```

This installs `zbar` if it's missing, adds **Wi-Fi QR** to the app launcher and binds it to **Super + Ctrl + W**.

## Use

1. Press **Super + Ctrl + W** (or launch "Wi-Fi QR").
2. On your phone, open Wi-Fi, tap the network, then tap **Share**.
3. Hold the QR code up to the camera.

The webcam window closes once the code is read. The laptop connects through NetworkManager and saves the network with auto-connect on. Notifications show the result. The password is never printed, shown, or passed as a command argument.

If the code is on your screen, for example in a chat or a video call, run `wifi-qr --screen`. It searches the whole screen first and asks you to select the code if it can't find one.

Use another camera with `wifi-qr /dev/video1`. If no code is seen within 90 seconds, the scan stops.

## Requirements

Omarchy 4 (Hyprland), NetworkManager, `zbar`, Python 3, a webcam.

## Uninstall

```bash
./uninstall.sh
```

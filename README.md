# Omarchy Add-ons

A control center for the plugins of the Omarchy shell, so you don't have to edit `shell.json` by hand. Open **Omarchy Add-ons** from the app launcher (**Super + Space**).

- **Turn plugins on and off.** The app remembers the place and settings of a plugin you turn off, and puts them back when you turn it on.
- **Place them on the bar.** Pick a section, or move a plugin left or right.
- **Change their settings.** The app builds the form from the settings a plugin declares, so it works for any plugin.
- **Add, update and remove plugins.** Paste a git address or the path of a plugin folder.

It lists the plugins you installed and the bar widgets that come with Omarchy. Two plugins are included:

- **Keyboard Layouts** switches, installs and reorders keyboard layouts.
- **Wi-Fi QR** joins or shares a Wi-Fi network with a QR code.

Each one works alone, so you can keep one on the bar and turn the other off.

## Install

```bash
git clone https://github.com/codinghaytam/QR-Scanner-omarchy.git
cd QR-Scanner-omarchy
./install.sh
```

This installs what's missing (Qt 6, CMake, `zbar`, `python-yaml`), builds the app, puts both plugins on the bar, and binds the camera scan to **Super + Ctrl + W**. The Omarchy shell restarts once.

## The app

It looks and works like Omarchy's emoji picker: a small floating window where you type to search.

| Key | Action |
| --- | --- |
| Type | Search |
| ↑ ↓ | Select a plugin |
| Enter | Open its settings |
| Space | Turn it on or off |
| Shift + ← → | Move it along the bar |
| Delete | Remove the open plugin |
| Ctrl + N | Add a plugin |
| F5 | Read the plugins again |
| Esc | Clear the search, go back or close |
| F1 | Show the shortcuts |
| Ctrl + Q | Quit |

The app runs Omarchy's own plugin commands, and follows changes made from the terminal or in `shell.json` while it is open.

### Adding a plugin

A git repository needs its `manifest.json` at the top level. A folder is copied to `~/.config/omarchy/plugins`, so to update it, remove it and add the folder again. **Update** works for plugins added from git.

A plugin runs inside the Omarchy shell without a sandbox and can read your files. Only add plugins from people you trust. New plugins start turned off.

Removing a plugin that came from git deletes its folder. A copied folder is kept as a hidden backup in `~/.config/omarchy/plugins`.

## Keyboard Layouts

The bar button shows the active layout. Click it to open the panel. Scroll on it or right-click it for the next layout.

- **Switch.** Click a layout, or press its number.
- **Install.** Search by name or format, such as "azerty", "dvorak" or "arabic", and click the result.
- **Reorder.** Omarchy shortcuts follow the first layout, and the arrow moves a layout up.

Linux allows four layouts at once. To switch from a hotkey, bind `omarchy-shell haytam.keyboard-layouts next` or `previous`.

### The layout stays

Omarchy goes back to the first layout in your list when you log in, lock the screen or close the lid. The app keeps the one you are using. It works with every way of switching, and with the Keyboard Layouts button off the bar.

You type your password on the lock screen with that layout too. At login, the last layout moves to the front of Omarchy's list, so its shortcuts follow it. A non-Latin layout such as Arabic never goes first, because the shortcuts need Latin letters.

> [!NOTE]
> The screens that ask for a password before your session starts don't follow the app: the disk password screen after a restart, and the login screen after a logout. They use the system's layout, set by `XKBLAYOUT` in `/etc/vconsole.conf`. The app doesn't change that file. On Omarchy's login screen, Shift + Tab switches between that layout and US.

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
bin/test
python3 -m unittest discover tests
node tests/model.test.js
lua tests/keep_layout_test.lua
node tests/wifi-model.test.js
```

## Uninstall

```bash
./uninstall.sh
```

#!/usr/bin/python3
"""Backend for the Keyboard Layouts plugin.

  helper.py catalog                 Print every XKB layout as JSON.
  helper.py save ACTIVE KEY...      Install these layouts, in switching order, and
                                    stay on ACTIVE.
"""
import json
import os
from pathlib import Path
import subprocess
import sys

OMARCHY = Path(os.environ.get("OMARCHY_PATH") or "/usr/share/omarchy")
MAX_LAYOUTS = 4


class Failure(Exception):
    """A problem to show to the user."""


def run(args, **kwargs):
    return subprocess.run(args, text=True, capture_output=True, stdin=subprocess.DEVNULL, **kwargs)


def catalog():
    import yaml
    loader = getattr(yaml, "CSafeLoader", yaml.SafeLoader)
    data = yaml.load(run(["xkbcli", "list", "--load-exotic"], check=True).stdout, Loader=loader)
    found = {}
    for item in data["layouts"]:
        layout, variant = str(item["layout"]), str(item.get("variant") or "")
        if layout == "custom":
            continue
        found.setdefault(layout + (":" + variant if variant else ""), str(item["description"]))
    return found


def save(keys, active):
    # Omarchy's own code saves the list, reloads Hyprland, updates Fcitx, and
    # puts everything back if any step fails.
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(OMARCHY / "default/input-methods"))
    import typing_setup

    keys = list(dict.fromkeys(keys))
    known = catalog()
    current = typing_setup.keyboard_selection()
    unknown = [key for key in keys if key not in known and key not in current]
    if unknown:
        raise Failure(f"Unknown keyboard layout: {', '.join(unknown)}")
    layouts, _ = typing_setup.keyboard_values(keys)
    if len(layouts.split(",")) > MAX_LAYOUTS:
        raise Failure(f"Linux allows {MAX_LAYOUTS} layouts at once. Remove one first.")
    typing_setup.save_keyboard(keys)
    # A reload can return every keyboard to the first layout.
    now = typing_setup.keyboard_selection()
    index = now.index(active) if active in now else 0
    run(["hyprctl", "switchxkblayout", "all", str(index)])


def main(args):
    command, rest = (args[0] if args else ""), args[1:]
    if command == "catalog":
        print(json.dumps([{"key": key, "name": name} for key, name in catalog().items()]))
    elif command == "save" and len(rest) >= 2:
        save(rest[1:], rest[0])
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (Failure, RuntimeError, ValueError, OSError, subprocess.CalledProcessError) as problem:
        print(str(problem), file=sys.stderr)
        sys.exit(1)

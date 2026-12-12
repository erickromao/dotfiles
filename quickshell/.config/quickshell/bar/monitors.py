#!/usr/bin/env python3
"""Apply a full monitor layout to Hyprland (Lua config, 0.57+).

    monitors.py apply '<json>' [--persist]

<json> is a list of {name, disabled, mode, x, y, scale, transform, mirror}.
Every monitor is always sent together: a rule for only one output makes
Hyprland auto-place the outputs that have no rule, which scrambles the layout.

With --persist the same rules replace the lines between the
`-- >>> monitors` / `-- <<< monitors` markers in hyprland.lua (the single
source of truth), so the choice survives a reload/reboot. Nothing outside the
markers is touched; without them nothing is written.
Used by the bar's monitor panel (Displays.qml).
"""
import json
import os
import subprocess
import sys

# realpath: hyprland.lua is a stow symlink into ~/dotfiles — replace the
# target file, never the link
CONF = os.path.realpath(os.path.expanduser("~/.config/hypr/hyprland.lua"))
BEGIN = "-- >>> monitors"
END = "-- <<< monitors"


def persist(lua):
    with open(CONF) as f:
        lines = f.read().split("\n")
    try:
        b = next(i for i, l in enumerate(lines) if l.strip() == BEGIN)
        e = next(i for i, l in enumerate(lines) if i > b and l.strip() == END)
    except StopIteration:
        raise SystemExit(f"markers '{BEGIN}' / '{END}' not found in {CONF}")
    lines[b + 1:e] = lua.split("\n")
    tmp = CONF + ".monitors.tmp"
    with open(tmp, "w") as f:
        f.write("\n".join(lines))
    os.chmod(tmp, os.stat(CONF).st_mode & 0o7777)
    os.replace(tmp, CONF)


def lua_str(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def num(v):
    v = float(v)
    return str(int(v)) if v.is_integer() else f"{v:g}"


def rule(m):
    name = lua_str(m["name"])
    if m.get("disabled"):
        return f"hl.monitor({{ output = {name}, disabled = true }})"
    parts = [
        f"output = {name}",
        f"mode = {lua_str(m['mode'])}",
        f"position = \"{int(m['x'])}x{int(m['y'])}\"",
        f"scale = {num(m.get('scale', 1))}",
    ]
    if int(m.get("transform", 0)):
        parts.append(f"transform = {int(m['transform'])}")
    if m.get("mirror"):
        parts.append(f"mirror = {lua_str(m['mirror'])}")
    return "hl.monitor({ " + ", ".join(parts) + " })"


def main():
    if len(sys.argv) < 3 or sys.argv[1] != "apply":
        print(__doc__, file=sys.stderr)
        return 2
    mons = json.loads(sys.argv[2])
    if not any(not m.get("disabled") for m in mons):
        print("refusing to disable every monitor", file=sys.stderr)
        return 1
    # enabled outputs first: never leave Hyprland momentarily with none
    mons.sort(key=lambda m: bool(m.get("disabled")))
    lua = "\n".join(rule(m) for m in mons)

    # apply first: hyprland.lua is auto-reloaded on write, and the reload
    # re-runs the same rules anyway
    r = subprocess.run(["hyprctl", "eval", lua], capture_output=True, text=True)
    out = (r.stdout + r.stderr).strip()
    if r.returncode != 0 or (out and out != "ok"):
        print(out or "hyprctl failed", file=sys.stderr)
        return 1
    if "--persist" in sys.argv[3:]:
        persist(lua)
    return 0


if __name__ == "__main__":
    sys.exit(main())

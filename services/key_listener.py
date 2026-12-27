#!/usr/bin/env python3
# key_listener.py — passive global keystroke observer (user request
# 2026-12-27, evdev spec deliverable B).
#
# Lives in services/ so the flake package ships it (srcRegexes
# "^services(/.*)?$") and the launcher's data-dir symlink picks it up;
# KeyListener.qml runs it as:
#   ["python3", Quickshell.shellDir + "/services/key_listener.py"]
# against the system python3, which bundles evdev via
# python3.withPackages (flake home/packages.nix — deliverable A already
# applied on the target machine; no system config change needed).
#
# Reads raw kernel events from /dev/input/event* (user must be in the
# "input" group; no root/sudo at runtime) and prints unbuffered NDJSON
# lines to stdout. Strictly passive observation — never grabs, blocks, or
# remaps devices (spec §6 out-of-scope).
import json
import os
import selectors
import signal
import sys
import time
import evdev
from evdev import InputDevice, ecodes

MOD_MAP = {
    ecodes.KEY_LEFTCTRL: "ctrl",
    ecodes.KEY_RIGHTCTRL: "ctrl",
    ecodes.KEY_LEFTSHIFT: "shift",
    ecodes.KEY_RIGHTSHIFT: "shift",
    ecodes.KEY_LEFTALT: "alt",
    ecodes.KEY_RIGHTALT: "alt",
    ecodes.KEY_LEFTMETA: "meta",
    ecodes.KEY_RIGHTMETA: "meta",
}

STATE_MAP = {
    0: "up",
    1: "down",
    2: "repeat",
}

running = True


def handle_signal(_signum, _frame):
    global running
    running = False


def discover_keyboards():
    """Return all accessible input devices that behave like keyboards."""
    keyboards = []
    for path in evdev.list_devices():
        try:
            dev = InputDevice(path)
            caps = dev.capabilities()
            if ecodes.EV_KEY in caps and ecodes.KEY_A in caps[ecodes.EV_KEY]:
                keyboards.append(dev)
            else:
                dev.close()
        except OSError as exc:
            print(f"Skipping {path}: {exc}", file=sys.stderr, flush=True)
    return keyboards


def normalize_keycode(code):
    """Ensure keycode is always a single string even when evdev returns a list."""
    raw = ecodes.KEY.get(code, f"KEY_{code}")
    return raw[0] if isinstance(raw, list) else raw


def main():
    signal.signal(signal.SIGINT, handle_signal)
    signal.signal(signal.SIGTERM, handle_signal)

    selector = selectors.DefaultSelector()
    keyboards = discover_keyboards()

    if not keyboards:
        print("No accessible keyboards found. Check 'input' group membership.", file=sys.stderr, flush=True)
        sys.exit(1)

    for dev in keyboards:
        selector.register(dev, selectors.EVENT_READ)
        print(f"Listening on: {dev.name} ({dev.path})", file=sys.stderr, flush=True)

    active_mod_keys = set()

    # Orphan guard (spec checklist: no orphaned daemons): if Quickshell dies
    # without tearing this process down (e.g. SIGKILL), the stdout pipe closes
    # but a BrokenPipeError only surfaces on the next key event — which may
    # never come. Polling the parent pid exits within one select timeout.
    parent_pid = os.getppid()

    def current_mods():
        state = {"ctrl": False, "shift": False, "alt": False, "meta": False}
        for k in active_mod_keys:
            state[MOD_MAP[k]] = True
        return state

    try:
        while running:
            if os.getppid() != parent_pid:
                break
            events = selector.select(timeout=0.5)
            for key, _mask in events:
                dev = key.fileobj
                try:
                    for event in dev.read():
                        if event.type != ecodes.EV_KEY:
                            continue

                        key_state = STATE_MAP.get(event.value)
                        if key_state is None:
                            continue

                        if event.code in MOD_MAP:
                            if key_state in ("down", "repeat"):
                                active_mod_keys.add(event.code)
                            elif key_state == "up":
                                active_mod_keys.discard(event.code)

                        payload = {
                            "key": normalize_keycode(event.code),
                            "state": key_state,
                            "device": dev.name,
                            "mods": current_mods(),
                            "ts": round(time.time(), 3),
                        }
                        print(json.dumps(payload, separators=(",", ":")), flush=True)
                except OSError as exc:
                    print(f"Device disconnected ({dev.path}): {exc}", file=sys.stderr, flush=True)
                    selector.unregister(dev)
                    try:
                        dev.close()
                    except OSError:
                        pass
                    if not selector.get_map():
                        print("All keyboards disconnected; exiting.", file=sys.stderr, flush=True)
                        return
    except BrokenPipeError:
        pass
    finally:
        for key in list(selector.get_map().values()):
            try:
                key.fileobj.close()
            except OSError:
                pass
        selector.close()


if __name__ == "__main__":
    main()

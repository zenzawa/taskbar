#!/usr/bin/env bash
# Packaged launcher for the KDE-style Quickshell taskbar. Template rendered by
# the flake at build time (@PNAME@ / @PAYLOAD@ / @QUICKSHELL@ placeholders).
# Mirrors run.sh's environment handling (spec §4) against store paths.
set -euo pipefail

# KDE-only: refuse to start under another desktop session (Hyprland etc.),
# whatever mechanism tried to launch it. Plasma sets XDG_CURRENT_DESKTOP=KDE,
# Hyprland sets "hyprland"; an unset value means a manual/dev launch — allow.
if [[ -n "${XDG_CURRENT_DESKTOP:-}" && "${XDG_CURRENT_DESKTOP}" != *KDE* ]]; then
    exit 0
fi

# The store payload is read-only; user-mutable config/state live in an XDG
# data dir (PinStore writes state.json, Config live-reloads config.json).
# Symlinks to the versioned resources are refreshed on every launch so
# upgrades never dangle; the seed config is copied once and never overwritten.
data="${XDG_DATA_HOME:-$HOME/.local/share}/@PNAME@"
payload="@PAYLOAD@"
mkdir -p "$data"
for entry in shell.qml ui core services assets; do
    ln -sfn "$payload/$entry" "$data/$entry"
done
[ -e "$data/config.json" ] || cp "$payload/config.json" "$data/config.json"

# KDE QML module paths (spec §4): prefer the rebuild-stable system profile,
# fall back to a /nix/store scan for modules missing from it. Same idiom as
# run.sh (-print -quit + || true keeps set -e/pipefail safe).
sw_qml=/run/current-system/sw/lib/qt-6/qml
tm_qml=""
if [[ -d "$sw_qml/org/kde/taskmanager" ]]; then
    tm_qml="$sw_qml"
fi
if [[ -z "$tm_qml" ]]; then
    tm_qml=$(find /nix/store -maxdepth 5 -type d -path '*-plasma-workspace-*/lib/qt-6/qml' -print -quit 2>/dev/null || true)
fi
pw_qml=""
if [[ -d "$sw_qml/org/kde/pipewire" ]]; then
    pw_qml="$sw_qml"
fi
if [[ -z "$pw_qml" ]]; then
    pw_qml=$(find /nix/store -maxdepth 5 -type d -path '*-kpipewire-*/lib/qt-6/qml' -print -quit 2>/dev/null || true)
fi
if [[ -n "$tm_qml" || -n "$pw_qml" ]]; then
    if [[ -z "$tm_qml" || -z "$pw_qml" || "$tm_qml" == "$pw_qml" ]]; then
        export QML_IMPORT_PATH="${tm_qml:-$pw_qml}${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
    else
        export QML_IMPORT_PATH="${tm_qml}:${pw_qml}${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
    fi
fi

export QT_QPA_PLATFORMTHEME=kde
# Spec §7.18: force the Qt accessibility bridge on (harmless without an AT).
export QT_ACCESSIBILITY=1

exec @QUICKSHELL@/bin/quickshell -p "$data" "$@"

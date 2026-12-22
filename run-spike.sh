#!/usr/bin/env bash
# Phase 0 spike runner. Discovers the KDE QML module paths dynamically
# (NixOS store paths change between rebuilds) and runs quickshell against
# this directory. Does NOT modify any profile or system configuration;
# uses an ephemeral `nix shell` environment for quickshell.
set -euo pipefail
cd "$(dirname "$0")"

# --- Locate QML import dirs for org.kde.taskmanager and org.kde.pipewire ---
tm_qml=$(find /nix/store -maxdepth 5 -type d -path '*-plasma-workspace-*/lib/qt-6/qml' 2>/dev/null | head -1)
pw_qml=$(find /nix/store -maxdepth 5 -type d -path '*-kpipewire-*/lib/qt-6/qml' 2>/dev/null | head -1)

if [[ -z "$tm_qml" || -z "$pw_qml" ]]; then
    echo "ERROR: could not locate plasma-workspace/kpipewire QML dirs in /nix/store" >&2
    echo "plasma-workspace qml: '${tm_qml}'  kpipewire qml: '${pw_qml}'" >&2
    exit 1
fi

export QML_IMPORT_PATH="${tm_qml}:${pw_qml}${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
export QT_QPA_PLATFORMTHEME=kde   # spec §4: KDE icon theme/fonts resolution

echo "QML_IMPORT_PATH=$QML_IMPORT_PATH"
exec nix shell nixpkgs#quickshell -c qs -p "$PWD" --log-times "$@"
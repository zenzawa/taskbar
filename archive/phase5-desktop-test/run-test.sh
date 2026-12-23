#!/usr/bin/env bash
# Phase 5 verification harness runner (see shell.qml header).
# Mirrors the QML env that the main run.sh sets.
set -euo pipefail
cd "$(dirname "$0")"

tm_qml=$(find /nix/store -maxdepth 5 -type d -path '*-plasma-workspace-*/lib/qt-6/qml' 2>/dev/null | head -1)
pw_qml=$(find /nix/store -maxdepth 5 -type d -path '*-kpipewire-*/lib/qt-6/qml' 2>/dev/null | head -1)

if [[ -z "$tm_qml" || -z "$pw_qml" ]]; then
    echo "WARN: could not locate plasma-workspace/kpipewire QML dirs" >&2
else
    export QML_IMPORT_PATH="${tm_qml}:${pw_qml}${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
fi

export QT_QPA_PLATFORMTHEME=kde
exec qs -p "$PWD" --log-times
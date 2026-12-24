#!/usr/bin/env bash
# Development runner for the KDE-style taskbar.
# - Discovers the KDE QML module paths dynamically (NixOS store paths change
#   between rebuilds) and exports QML_IMPORT_PATH so org.kde.taskmanager and
#   org.kde.pipewire resolve (spec §4).
# - Sets QT_QPA_PLATFORMTHEME=kde so Qt resolves the user's KDE icon theme and
#   fonts (spec §4).
# - Prefers the system-installed quickshell; falls back to an ephemeral
#   `nix shell nixpkgs#quickshell`. Makes no profile/system changes.
set -euo pipefail
cd "$(dirname "$0")"

tm_qml=$(find /nix/store -maxdepth 5 -type d -path '*-plasma-workspace-*/lib/qt-6/qml' 2>/dev/null | head -1)
pw_qml=$(find /nix/store -maxdepth 5 -type d -path '*-kpipewire-*/lib/qt-6/qml' 2>/dev/null | head -1)

if [[ -z "$tm_qml" || -z "$pw_qml" ]]; then
    echo "WARN: could not locate plasma-workspace/kpipewire QML dirs in /nix/store" >&2
    echo "      (Phase 1 does not need them; later phases will)" >&2
else
    export QML_IMPORT_PATH="${tm_qml}:${pw_qml}${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
fi

export QT_QPA_PLATFORMTHEME=kde

# Spec §7.18: force the Qt accessibility bridge on so Orca (or any AT) sees
# the bar's Accessible tree immediately, without waiting for an AT to
# register first. Harmless when no assistive tool is running.
export QT_ACCESSIBILITY=1

if command -v qs >/dev/null 2>&1; then
    QS_CMD=(qs)
else
    QS_CMD=(nix shell nixpkgs#quickshell -c qs)
fi

echo "QML_IMPORT_PATH=${QML_IMPORT_PATH:-<unset>}"
exec "${QS_CMD[@]}" -p "$PWD" --log-times "$@"

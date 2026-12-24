#!/usr/bin/env bash
# Development runner for the KDE-style taskbar.
# - Resolves the KDE QML module paths from the rebuild-stable system profile
#   dir (/run/current-system/sw/lib/qt-6/qml), falling back to a dynamic
#   /nix/store scan for modules missing from the profile, and exports
#   QML_IMPORT_PATH so org.kde.taskmanager and org.kde.pipewire resolve (spec §4).
# - Sets QT_QPA_PLATFORMTHEME=kde so Qt resolves the user's KDE icon theme and
#   fonts (spec §4).
# - Prefers the system-installed quickshell; falls back to an ephemeral
#   `nix shell nixpkgs#quickshell`. Makes no profile/system changes.
set -euo pipefail
cd "$(dirname "$0")"

# Prefer the system profile (stable across rebuilds); scan /nix/store only for
# modules not propagated into it (dormant as of 2026-12-24 — kpipewire was
# added to the system; both KDE module dirs now resolve under sw). Discovered
# store paths are exported per launch and never pinned in the repo.
sw_qml=/run/current-system/sw/lib/qt-6/qml

tm_qml=""
if [[ -d "$sw_qml/org/kde/taskmanager" ]]; then
    tm_qml="$sw_qml"
fi
if [[ -z "$tm_qml" ]]; then
    # -print -quit + || true: a full /nix/store scan exits 1 on unreadable dirs
    # (stderr suppressed hides why), and piping to head adds SIGPIPE risk — under
    # set -e + pipefail either silently kills the script (hit on 2026-12-24 resume).
    tm_qml=$(find /nix/store -maxdepth 5 -type d -path '*-plasma-workspace-*/lib/qt-6/qml' -print -quit 2>/dev/null || true)
fi

pw_qml=""
if [[ -d "$sw_qml/org/kde/pipewire" ]]; then
    pw_qml="$sw_qml"
fi
if [[ -z "$pw_qml" ]]; then
    pw_qml=$(find /nix/store -maxdepth 5 -type d -path '*-kpipewire-*/lib/qt-6/qml' -print -quit 2>/dev/null || true)
fi

if [[ -z "$tm_qml" || -z "$pw_qml" ]]; then
    echo "WARN: could not locate plasma-workspace/kpipewire QML dirs (system profile or /nix/store scan)" >&2
else
    if [[ "$tm_qml" == "$pw_qml" ]]; then
        # Same dir for both (normal case: both under the system profile) — list once.
        export QML_IMPORT_PATH="${tm_qml}${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
    else
        export QML_IMPORT_PATH="${tm_qml}:${pw_qml}${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
    fi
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

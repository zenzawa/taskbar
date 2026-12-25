#!/usr/bin/env bash
# install.sh — KWin authorisation setup for the KDE-style taskbar (spec §8).
#
# Idempotent: resolves the quickshell binary, writes a .desktop file granting
# org_kde_plasma_window_management + the screencast interface, rebuilds the
# service cache, and prints next steps. Safe to re-run at any time — in
# particular after nixos-rebuild, when hashed store paths change.
#
# Usage:
#   ./install.sh              install / refresh authorisation
#   ./install.sh --uninstall  remove the desktop file written by this script
set -euo pipefail

DESKTOP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
DESKTOP_FILE="$DESKTOP_DIR/org.quickshell.kde-taskbar.desktop"
INTERFACES="org_kde_plasma_window_management,zkde_screencast_unstable_v1"

if [[ "${1:-}" == "--uninstall" ]]; then
    if [[ -f "$DESKTOP_FILE" ]]; then
        rm -f "$DESKTOP_FILE"
        echo "Removed $DESKTOP_FILE"
    else
        echo "Nothing to remove: $DESKTOP_FILE does not exist"
    fi
    if command -v kbuildsycoca6 >/dev/null 2>&1; then
        kbuildsycoca6
        echo "Ran kbuildsycoca6 (service cache updated)."
    fi
    echo "Done. Restart the taskbar (or log out/in) if it is running."
    exit 0
fi

# Spec §8 step 1: resolve the real binary. `qs` is often a symlink/wrapper;
# KWin matches clients via /proc/<pid>/exe, which on NixOS resolves through
# the wrapper into the same store closure as the profile path below.
QS_CMD="$(command -v qs || command -v quickshell)" || {
    echo "ERROR: no 'qs'/'quickshell' binary on PATH — install Quickshell first." >&2
    exit 1
}
RESOLVED="$(readlink -f "$QS_CMD")"

# Prefer the rebuild-stable system profile path (NixOS): it survives rebuilds
# and resolves into the same store closure as the running process's exe.
# Fall back to the fully-resolved binary on other distros.
if [[ -x /run/current-system/sw/bin/qs ]]; then
    EXEC_PATH=/run/current-system/sw/bin/qs
else
    EXEC_PATH="$RESOLVED"
fi

mkdir -p "$DESKTOP_DIR"
cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=Quickshell KDE Taskbar
Comment=KWin authorisation for the Quickshell KDE-style taskbar
NoDisplay=true
Exec=$EXEC_PATH
X-KDE-Wayland-Interfaces=$INTERFACES
EOF

echo "Wrote $DESKTOP_FILE"
echo "  Exec       = $EXEC_PATH"
echo "  Resolved   = $RESOLVED"
echo "  Interfaces = $INTERFACES"
echo "Constraints honoured (spec §8): absolute Exec path, no %u, no arguments."

if command -v kbuildsycoca6 >/dev/null 2>&1; then
    kbuildsycoca6
    echo "Ran kbuildsycoca6 (service cache rebuilt)."
else
    echo "WARN: kbuildsycoca6 not found — run it manually, then restart Quickshell." >&2
fi

cat <<'EOF'

Next steps:
  1. ./doctor.sh                         verify prerequisites + authorisation
  2. Start the bar:                      <taskbar dir>/run.sh
  3. Autostart, uninstall, Meta shortcut: see README.md

Security note (spec §8): this authorises EVERY quickshell process run from
this binary to list windows and screencast them. Acceptable for a personal
setup; the README documents an optional dedicated-binary hardening.

Note: command-shortcut components (e.g. the Meta start-menu shortcut) are
registered by KWin only at startup — after adding a new .desktop shortcut,
log out/in once, or bind it via System Settings → Keyboard → Shortcut Keys
(live, no logout needed).
EOF

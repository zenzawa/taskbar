#!/usr/bin/env bash
# doctor.sh — prerequisite + authorisation checker (spec §4 and §8).
# Prints a PASS/FAIL/WARN/INFO table; exits 1 if any check FAILs.
# Safe to run at any time; makes no changes.
set -uo pipefail

PASS=0; FAIL=0; WARN=0
ok()   { printf '[PASS] %s\n' "$1"; PASS=$((PASS+1)); }
bad()  { printf '[FAIL] %s\n' "$1"; FAIL=$((FAIL+1)); }
warn() { printf '[WARN] %s\n' "$1"; WARN=$((WARN+1)); }
info() { printf '[INFO] %s\n' "$1"; }
section() { printf '\n== %s ==\n' "$1"; }

# ---------------------------------------------------------------- session --
section "Session / desktop (spec §4)"
if [[ "${XDG_SESSION_TYPE:-}" == "wayland" ]]; then
    ok "Wayland session (XDG_SESSION_TYPE=wayland)"
else
    warn "XDG_SESSION_TYPE=${XDG_SESSION_TYPE:-<unset>} — not a Wayland session?"
fi

KWIN_PIDS=$(pgrep -f kwin_wayland 2>/dev/null || true)
if [[ -n "$KWIN_PIDS" ]]; then
    ok "kwin_wayland running (pids: $(echo $KWIN_PIDS | tr '\n' ' '))"
else
    bad "no kwin_wayland process found — KWin is the compositor this taskbar needs"
fi

if [[ -f "$HOME/.config/kdeglobals" ]]; then
    ok "kdeglobals present (live colour-scheme/font source for core/Theme.qml)"
else
    warn "~/.config/kdeglobals missing — Theme.qml falls back to defaults"
fi

# ------------------------------------------------------- quickshell binary --
section "Quickshell binary + QML modules (spec §4)"
QS_CMD="$(command -v qs || command -v quickshell 2>/dev/null)" || QS_CMD=""
if [[ -n "$QS_CMD" ]]; then
    ok "quickshell binary: $(readlink -f "$QS_CMD")"
else
    bad "no 'qs'/'quickshell' on PATH — install Quickshell (same Qt as plasma-workspace)"
fi

# KDE QML modules: system profile first, /nix/store scan as fallback
# (run.sh's discovery logic; -print -quit + || true per the set -e/pipefail lesson).
sw_qml=/run/current-system/sw/lib/qt-6/qml
for mod in taskmanager pipewire; do
    if [[ -d "$sw_qml/org/kde/$mod" ]]; then
        ok "org.kde.$mod QML module under system profile"
    else
        found=$(find /nix/store -maxdepth 5 -type d -path "*-plasma-workspace-*/lib/qt-6/qml/org/kde/$mod" -print -quit 2>/dev/null || true)
        if [[ -z "$found" && "$mod" == pipewire ]]; then
            found=$(find /nix/store -maxdepth 5 -type d -path "*-kpipewire-*/lib/qt-6/qml/org/kde/$mod" -print -quit 2>/dev/null || true)
        fi
        if [[ -n "$found" ]]; then
            info "org.kde.$mod found only in /nix/store ($found) — run.sh exports QML_IMPORT_PATH for it"
        else
            bad "org.kde.$mod QML module not found (system profile or /nix/store scan)"
        fi
    fi
done

# ------------------------------------------------------------ authorisation --
section "KWin authorisation (spec §8)"
DESKTOP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
GRANT_FILES=()
for d in "$DESKTOP_DIR" /usr/share/applications; do
    [[ -d "$d" ]] || continue
    for f in "$d"/*.desktop; do
        [[ -f "$f" ]] || continue
        if grep -q '^X-KDE-Wayland-Interfaces=' "$f" 2>/dev/null; then
            GRANT_FILES+=("$f")
        fi
    done
done

REQUIRED_IFACES=(org_kde_plasma_window_management zkde_screencast_unstable_v1)
AUTHORISED=0
for f in "${GRANT_FILES[@]:-}"; do
    [[ -n "$f" ]] || continue
    ifaces=$(grep '^X-KDE-Wayland-Interfaces=' "$f" | head -1 | cut -d= -f2-)
    missing=()
    for iface in "${REQUIRED_IFACES[@]}"; do
        [[ ",$ifaces," == *",$iface,"* ]] || missing+=("$iface")
    done
    if [[ ${#missing[@]} -gt 0 ]]; then
        warn "$f grants X-KDE-Wayland-Interfaces but lacks: ${missing[*]}"
        continue
    fi
    exec_line=$(grep '^Exec=' "$f" | head -1 | cut -d= -f2-)
    if [[ "$exec_line" != /* ]]; then
        bad "$f: Exec=$exec_line is not an absolute path (spec §8)"
        continue
    fi
    if [[ "$exec_line" == *%u* || "$exec_line" == *%U* || "$exec_line" == *%f* || "$exec_line" == *%F* ]]; then
        bad "$f: Exec contains a field code (%u/%f…) — KWin won't match the process (spec §8)"
        continue
    fi
    ok "$f authorises: $ifaces (Exec=$exec_line)"
    AUTHORISED=1
done
if [[ $AUTHORISED -eq 0 ]]; then
    bad "no desktop file grants the required KWin interfaces — run ./install.sh"
fi

# Compare the authorised Exec target with the running bar's real executable.
BAR_PID=$(pgrep -f "quickshell.*-p" 2>/dev/null | head -1 || true)
if [[ -n "$BAR_PID" ]]; then
    BAR_EXE=$(readlink -f "/proc/$BAR_PID/exe" 2>/dev/null || true)
    info "running bar: pid $BAR_PID, exe ${BAR_EXE:-<unreadable>}"
    for f in "${GRANT_FILES[@]:-}"; do
        [[ -n "$f" ]] || continue
        grep -q '^X-KDE-Wayland-Interfaces=' "$f" 2>/dev/null || continue
        exec_target=$(readlink -f "$(grep '^Exec=' "$f" | head -1 | cut -d= -f2-)" 2>/dev/null || true)
        [[ -n "$exec_target" ]] || { warn "$f: Exec target no longer exists (system updated?) — re-run ./install.sh"; continue; }
        if [[ "$exec_target" == "$BAR_EXE" ]]; then
            ok "$f Exec resolves to the running bar's executable"
        else
            # NixOS wrapper indirection: qs/quickshell are wrappers whose exe
            # resolves to .quickshell-wrapped inside the same store closure.
            c1=$(dirname "$(dirname "$exec_target")")
            c2=$(dirname "$(dirname "${BAR_EXE:-/}")")
            if [[ -n "$BAR_EXE" && "$c1" == "$c2" ]]; then
                info "$f Exec and the bar exe share store closure $c1 (NixOS wrapper indirection — expected)"
            else
                warn "$f Exec ($exec_target) != bar exe (${BAR_EXE:-?}) — re-run ./install.sh after system updates"
            fi
        fi
    done
else
    info "no quickshell bar process running — skipping exe comparison (start run.sh to check)"
fi

# Service-cache freshness vs the authorising desktop files.
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}"
newest_cache=$(find "$CACHE_DIR" -maxdepth 1 -name 'ksycoca6*' -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -1 | cut -d' ' -f2-)
if [[ -n "${GRANT_FILES[*]:-}" && -n "$newest_cache" ]]; then
    newest_desktop=$(stat -c '%Y %n' "${GRANT_FILES[@]}" 2>/dev/null | sort -nr | head -1 | cut -d' ' -f2-)
    if [[ -n "$newest_desktop" && "$newest_desktop" -nt "$newest_cache" ]]; then
        warn "service cache older than authorising desktop file(s) — run kbuildsycoca6"
    else
        ok "service cache at least as new as the desktop files"
    fi
else
    info "cannot compare sycoca freshness (no desktop files or no cache found)"
fi

# --------------------------------------------------------- running bar env --
section "Running bar environment (spec §4)"
if [[ -n "$BAR_PID" ]]; then
    # cat first: a failed input redirect on `< file` prints to the shell's
    # stderr before a later `2>/dev/null` applies (non-dumpable KWin pids).
    BAR_ENV=$(cat "/proc/$BAR_PID/environ" 2>/dev/null | tr '\0' '\n' || true)
    if grep -q '^QT_QPA_PLATFORMTHEME=kde$' <<<"$BAR_ENV"; then
        ok "bar has QT_QPA_PLATFORMTHEME=kde (KDE icon theme/fonts resolve)"
    else
        warn "bar lacks QT_QPA_PLATFORMTHEME=kde — icons may fall back to hicolor/Adwaita (run.sh sets it)"
    fi
    if grep -q '^QML_IMPORT_PATH=' <<<"$BAR_ENV" || grep -q '^NIXPKGS_QT6_QML_IMPORT_PATH=' <<<"$BAR_ENV"; then
        ok "bar has a QML import path configured (run.sh discovery)"
    else
        warn "bar has no QML_IMPORT_PATH — org.kde.* modules may not resolve outside the system profile"
    fi
else
    info "bar not running — environment checks skipped"
fi

# ---------------------------------------------------------------- security --
section "Security (spec §8 / Phase-0 caveat)"
BYPASS_FOUND=""
for p in $KWIN_PIDS; do
    if cat "/proc/$p/environ" 2>/dev/null | tr '\0' '\n' | grep -q '^KWIN_WAYLAND_NO_PERMISSION_CHECKS='; then
        BYPASS_FOUND="$BYPASS_FOUND $p"
    fi
done
if [[ -n "$BAR_PID" ]] && cat "/proc/$BAR_PID/environ" 2>/dev/null | tr '\0' '\n' | grep -q '^KWIN_WAYLAND_NO_PERMISSION_CHECKS='; then
    BYPASS_FOUND="$BYPASS_FOUND $BAR_PID(bar)"
fi
if [[ -n "$BYPASS_FOUND" ]]; then
    bad "KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 active in:$BYPASS_FOUND — ALL KWin permission checks are disabled; authorisation cannot be verified until this is removed (persistence mechanism unidentified — see archive/phase0-report.md)"
else
    ok "no debug permission bypass in KWin or bar environments"
fi

# --------------------------------------------------------------- autostart --
section "Autostart (optional — README)"
AUTOSTART_HITS=$(grep -ril 'quickshell\|taskbar' "$HOME/.config/autostart" 2>/dev/null || true)
if [[ -n "$AUTOSTART_HITS" ]]; then
    info "autostart entry found: $(echo $AUTOSTART_HITS | tr '\n' ' ')"
else
    info "no ~/.config/autostart entry (optional — see README 'Autostart')"
fi
if systemctl --user list-unit-files 2>/dev/null | grep -Eiq 'quickshell|taskbar'; then
    info "systemd user unit(s) found: $(systemctl --user list-unit-files 2>/dev/null | grep -Ei 'quickshell|taskbar' | awk '{print $1}' | tr '\n' ' ')"
else
    info "no systemd user unit for the taskbar (optional — see README 'Autostart')"
fi

# ----------------------------------------------------------------- summary --
printf '\n== Summary ==\nPASS=%d  FAIL=%d  WARN=%d\n' "$PASS" "$FAIL" "$WARN"
if [[ $FAIL -gt 0 ]]; then
    echo "Fix the FAIL items above, then re-run ./doctor.sh."
    exit 1
fi
echo "No hard failures. WARN items are advisory."
exit 0

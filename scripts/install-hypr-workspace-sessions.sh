#!/usr/bin/env bash
#=============================================================================
# install-hypr-workspace-sessions.sh
#
# Install (or remove) the per-machine restore of the Hyprland desktop across a
# poweroff: which apps were open on which workspace, and the clean close that
# lets Chrome save its windows before the machine goes down.
#
# `hypr-workspace-sessions` (in local-bin) does the work: a snapshot every
# minute while the graphical session is up, a restore once per boot that puts
# every app back on its own workspace, and a best-effort close at shutdown. All
# of it runs HERE, with its own state under ~/.local/state/hypr-workspace-sessions,
# so a machine that is off cannot break another one.
#
# This script only writes the three systemd user units and enables the timer.
# The helper itself comes from the dotfiles checkout (`dot link local-bin` puts
# it in ~/.local/bin); this script refuses to run without it, because a copy in
# ~/.local/bin where a stow symlink belongs is drift.
#
# Usage:
#   scripts/install-hypr-workspace-sessions.sh            # dry run: print the plan
#   scripts/install-hypr-workspace-sessions.sh --apply    # write, enable, first snapshot
#   scripts/install-hypr-workspace-sessions.sh --uninstall --apply
#   scripts/install-hypr-workspace-sessions.sh --help
#
# Afterwards:
#   hypr-workspace-sessions status            # what is remembered, and this boot
#   hypr-workspace-sessions restore --dry-run # which apps it would relaunch
#   systemctl --user disable --now hypr-workspace-sessions.service \
#     hypr-workspace-sessions-snapshot.timer                                  # opt out
#=============================================================================
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="dry-run"
ACTION="install"
UNIT_DIR="$HOME/.config/systemd/user"
SERVICE="$UNIT_DIR/hypr-workspace-sessions.service"
SNAP_SERVICE="$UNIT_DIR/hypr-workspace-sessions-snapshot.service"
TIMER="$UNIT_DIR/hypr-workspace-sessions-snapshot.timer"
HELPER="$HOME/.local/bin/hypr-workspace-sessions"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply)      MODE="apply"; shift ;;
    --dry-run)    MODE="dry-run"; shift ;;
    --uninstall)  ACTION="uninstall"; shift ;;
    --help|-h)    awk 'NR>=3 && /^#=====/{exit} NR>=3' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)            echo "Unknown flag: $1" >&2; exit 1 ;;
  esac
done

info() { printf '  %s\n' "$*"; }
rule() { printf '\n── %s ──\n' "$*"; }
die()  { echo "error: $*" >&2; exit 1; }

# ── prerequisites ────────────────────────────────────────────────────────────
rule "checks"

[[ "$(uname -s)" == "Linux" ]] || die "this installs systemd user units; $(uname -s) needs launchd (see ~/dotfiles/launchd/)"
command -v systemctl >/dev/null 2>&1 || die "systemctl not found"
systemctl --user show-environment >/dev/null 2>&1 || die "no systemd user manager for this login"
info "systemd user manager: ok"

command -v python3 >/dev/null 2>&1 || die "python3 not found (the helper is python3)"
info "python3: $(command -v python3) $(python3 -V 2>&1)"

command -v hyprctl >/dev/null 2>&1 || die "hyprctl not found: this undoes itself on a machine without Hyprland"
info "hyprctl: $(command -v hyprctl)"

if [[ -L "$HELPER" && -x "$HELPER" ]]; then
  info "helper: $HELPER -> $(readlink -f "$HELPER")"
elif [[ -f "$REPO/local-bin/.local/bin/hypr-workspace-sessions" ]]; then
  die "helper not linked from local-bin: run 'dot link local-bin' first (a copy there would fight stow)"
else
  die "helper missing: $HELPER (expected from local-bin in $REPO)"
fi

# ── uninstall ────────────────────────────────────────────────────────────────
if [[ "$ACTION" == "uninstall" ]]; then
  rule "uninstall"
  for f in "$TIMER" "$SNAP_SERVICE" "$SERVICE"; do
    if [[ -e "$f" ]]; then
      info "remove $f"
      [[ "$MODE" == "apply" ]] && rm -f "$f"
    fi
  done
  if [[ "$MODE" == "apply" ]]; then
    systemctl --user disable --now hypr-workspace-sessions.service \
      hypr-workspace-sessions-snapshot.timer >/dev/null 2>&1
    systemctl --user daemon-reload
    info "units disabled; the snapshot in ~/.local/state/hypr-workspace-sessions is left in place"
  else
    info "would disable hypr-workspace-sessions.service and hypr-workspace-sessions-snapshot.timer"
  fi
  [[ "$MODE" == "apply" ]] && info "done" || info "dry run: nothing was written"
  exit 0
fi

# ── install ──────────────────────────────────────────────────────────────────
rule "units"
info "service:      $SERVICE   (restore at login, close at shutdown)"
info "snapshot:     $SNAP_SERVICE   (one snapshot)"
info "timer:        $TIMER   (every minute)"

service_body() {
  cat <<'UNIT'
[Unit]
Description=Restore Hyprland workspace apps on login and close windows cleanly before shutdown
Documentation=file:%h/.local/bin/hypr-workspace-sessions
PartOf=graphical-session.target
After=graphical-session.target

[Service]
Type=oneshot
RemainAfterExit=yes
TimeoutStartSec=75
TimeoutStopSec=15
Environment=PATH=%h/.local/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=%h/.local/bin/hypr-workspace-sessions boot
ExecStop=%h/.local/bin/hypr-workspace-sessions shutdown

[Install]
WantedBy=graphical-session.target
UNIT
}

snapshot_body() {
  cat <<'UNIT'
[Unit]
Description=Snapshot open Hyprland workspace applications
Documentation=file:%h/.local/bin/hypr-workspace-sessions

[Service]
Type=oneshot
Environment=PATH=%h/.local/bin:/usr/local/bin:/usr/bin:/bin
ExecStart=%h/.local/bin/hypr-workspace-sessions snapshot
Nice=10
UNIT
}

timer_body() {
  cat <<'UNIT'
[Unit]
Description=Keep Hyprland workspace app snapshot updated (every 60 s)
Documentation=file:%h/.local/bin/hypr-workspace-sessions

[Timer]
OnBootSec=90s
OnCalendar=*-*-* *:*:00
AccuracySec=5s
Unit=hypr-workspace-sessions-snapshot.service

[Install]
WantedBy=timers.target
UNIT
}

if [[ "$MODE" == "apply" ]]; then
  mkdir -p "$UNIT_DIR"
  service_body > "$SERVICE"
  snapshot_body > "$SNAP_SERVICE"
  timer_body > "$TIMER"
  systemctl --user daemon-reload
  systemctl --user enable --now hypr-workspace-sessions.service \
    hypr-workspace-sessions-snapshot.timer >/dev/null
  info "written and enabled"
else
  info "(dry run: bodies are the ones already in place on a configured machine)"
fi

rule "state"
if [[ "$MODE" == "apply" ]]; then
  "$HELPER" snapshot-now
  "$HELPER" status | head -3
  info "verify with: $HELPER restore --dry-run   (lists what it would relaunch, touching nothing)"
else
  info "would take a first snapshot and enable the timer"
  info "dry run: nothing was written"
fi

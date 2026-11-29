#!/usr/bin/env bash
#=============================================================================
# ensure-agent-clipboard.sh
#
# Make "select and copy" work inside a TUI multiplexer (hc / herdr) running in
# foot, on every machine, without repeating the diagnosis.
#
# The chain has three links and any one of them can be the broken one:
#
#   1. the multiplexer or the agent writes the selection to the clipboard with
#      OSC 52 — a terminal has no other channel to the Wayland clipboard;
#   2. foot accepts that OSC 52 write. It ships with `osc52` disabled, so the
#      UI reports "copied" and the clipboard stays empty. foot also ignores
#      OSC 52 from a window that does not have focus, which is why the failure
#      looks random rather than constant;
#   3. pi emits OSC 52 as well, instead of only calling wl-copy from its own
#      environment, because the pane it runs in may be on another machine.
#      PI_CLIPBOARD_OSC52=1 tells it to; the value has to reach pi even when hc
#      starts it directly, without a shell in between, so it goes into the
#      systemd user environment (environment.d) and not only into .bashrc.
#
# This script only fixes what can be fixed from the machine's side, idempotently:
# it enables OSC 52 copy in foot's own config, writes the environment.d file,
# imports the variable into the running systemd user manager, and asks foot to
# re-read its config.
#
# Usage:
#   scripts/ensure-agent-clipboard.sh             # apply
#   scripts/ensure-agent-clipboard.sh --dry-run   # show what would change
#   scripts/ensure-agent-clipboard.sh --check     # exit 1 when something is missing
#=============================================================================
set -uo pipefail

MODE="apply"
for arg in "$@"; do
  case "$arg" in
    --dry-run) MODE="dry-run" ;;
    --check)   MODE="check" ;;
    --help|-h) awk 'NR>=3 && /^#=====/{exit} NR>=3' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown flag: $arg" >&2; exit 1 ;;
  esac
done

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
FOOT_INI="$CONFIG_DIR/foot/foot.ini"
ENV_DIR="$CONFIG_DIR/environment.d"
ENV_FILE="$ENV_DIR/90-agent-clipboard.conf"
WANTED="copy-enabled"

info() { printf '  %s\n' "$*"; }
say()  { [[ "$MODE" == "dry-run" ]] && printf '  [dry-run] %s\n' "$*" || info "$*"; }

missing=0

#--------------------------------------------------------------------------
# 1. foot: allow OSC 52 copies. It must sit inside [main]; appending at the
#    end of the file would drop it into whatever section comes last.
#--------------------------------------------------------------------------
if command -v foot >/dev/null 2>&1; then
  current="$(grep -E '^[[:space:]]*osc52[[:space:]]*=' "$FOOT_INI" 2>/dev/null | tail -1 | sed 's/.*=[[:space:]]*//')"
  if [[ "$current" == "enabled" || "$current" == "copy-enabled" ]]; then
    info "foot: osc52 already $current"
  else
    missing=$((missing + 1))
    [[ "$MODE" == "check" ]] && echo "foot: osc52 is '${current:-unset}', want $WANTED"
    say "foot: set osc52=$WANTED in $FOOT_INI"
    if [[ "$MODE" == "apply" ]]; then
      mkdir -p "$(dirname "$FOOT_INI")"
      if [[ ! -f "$FOOT_INI" ]]; then
        printf '[main]\nosc52=%s\n' "$WANTED" >"$FOOT_INI"
      elif grep -q '^\[main\]' "$FOOT_INI"; then
        # Replace an existing osc52 line, or insert it right after [main].
        if grep -q -E '^[[:space:]]*osc52[[:space:]]*=' "$FOOT_INI"; then
          sed -i "s|^[[:space:]]*osc52[[:space:]]*=.*|osc52=$WANTED|" "$FOOT_INI"
        else
          sed -i "/^\[main\]/a osc52=$WANTED" "$FOOT_INI"
        fi
      else
        sed -i "1i [main]\nosc52=$WANTED" "$FOOT_INI"
      fi
      info "foot: osc52=$WANTED written"
    fi
  fi

  # foot ignores OSC 52 from an unfocused window, so the practical test is a
  # selection made in the focused pane; nothing to do here beyond the config,
  # but a reload is needed for the running terminal to see it.
  if [[ "$MODE" == "apply" ]] && pgrep -x foot >/dev/null 2>&1; then
    pkill -USR1 -x foot && info "foot: config reloaded (SIGUSR1)"
  fi
else
  info "foot: not installed, nothing to do"
fi

#--------------------------------------------------------------------------
# 1b. kitty: the other terminal these machines run. Its `clipboard_control`
#     gates OSC 52; `write-clipboard` in the list is what a multiplexer needs.
#     kitty's own default already allows it, but a stricter config (or an
#     Omarchy theme shipping one) would silently drop the copy.
#--------------------------------------------------------------------------
KITTY_INI="$CONFIG_DIR/kitty/kitty.conf"
if command -v kitty >/dev/null 2>&1; then
  control="$(grep -E '^[[:space:]]*clipboard_control[[:space:]]' "$KITTY_INI" 2>/dev/null | tail -1 | sed 's/.*clipboard_control[[:space:]]*//')"
  if [[ -z "$control" ]]; then
    info "kitty: no clipboard_control set, kitty's default already allows writing"
  elif [[ "$control" == *write-clipboard* ]]; then
    info "kitty: clipboard_control already allows writes"
  else
    missing=$((missing + 1))
    [[ "$MODE" == "check" ]] && echo "kitty: clipboard_control lacks write-clipboard ([$control])"
    say "kitty: add write-clipboard to clipboard_control in $KITTY_INI"
    if [[ "$MODE" == "apply" ]]; then
      sed -i "s|^[[:space:]]*clipboard_control[[:space:]].*|clipboard_control write-clipboard write-primary read-clipboard read-primary|" "$KITTY_INI"
      info "kitty: clipboard_control rewritten"
    fi
  fi
  if [[ "$MODE" == "apply" ]] && pgrep -x kitty >/dev/null 2>&1; then
    pkill -USR1 -x kitty && info "kitty: config reloaded (SIGUSR1)"
  fi
fi

#--------------------------------------------------------------------------
# 2. pi: tell it to emit OSC 52 too, through the systemd user environment so
#    the value is there even when hc starts pi without a shell.
#--------------------------------------------------------------------------
want_line="PI_CLIPBOARD_OSC52=1"
if [[ -f "$ENV_FILE" ]] && grep -qx "$want_line" "$ENV_FILE"; then
  info "pi: $want_line already in $ENV_FILE"
else
  missing=$((missing + 1))
  [[ "$MODE" == "check" ]] && echo "pi: $want_line missing from $ENV_FILE"
  say "pi: write $ENV_FILE"
  if [[ "$MODE" == "apply" ]]; then
    mkdir -p "$ENV_DIR"
    printf '# Written by scripts/ensure-agent-clipboard.sh.\n# pi copies through OSC 52 as well as wl-copy: the pane may belong to another\n# machine, where local clipboard writes would land on the wrong desktop.\n%s\n' "$want_line" >"$ENV_FILE"
    info "pi: $ENV_FILE written"
  fi
fi

if command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
  if [[ "$(systemctl --user show-environment 2>/dev/null | grep -c "^$want_line$")" == "1" ]]; then
    info "systemd: $want_line already exported"
  else
    missing=$((missing + 1))
    say "systemd: export $want_line for this session"
    [[ "$MODE" == "apply" ]] && systemctl --user set-environment PI_CLIPBOARD_OSC52=1 2>/dev/null && info "systemd: exported"
  fi
fi

if [[ "$MODE" == "check" ]]; then
  exit $(( missing > 0 ? 1 : 0 ))
fi
[[ "$MODE" == "dry-run" ]] && info "dry run: nothing was changed"
exit 0

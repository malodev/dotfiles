#=============================================================================
# Bash Configuration
#=============================================================================

# Prevent recursive sourcing, e.g. ~/.bashrc -> ~/.bashrc_local -> ~/.bashrc.
if [[ -n "${DOTFILES_BASHRC_LOADING:-}" ]]; then
    if [[ -n "${DOTFILES_BASHRC_DEBUG:-}" || -f "$HOME/.bashrc_debug" ]]; then
        printf '[bashrc:%s] recursive source detected: returning early\n' "$(date +%H:%M:%S 2>/dev/null || echo '?')" >&2
    fi
    return
fi
DOTFILES_BASHRC_LOADING=1

# Cache hostname once per session (used by starship prompt — avoids forking
# hostname binary on every prompt render, critical on constrained machines)
export DOTFILES_HOSTNAME="${DOTFILES_HOSTNAME:-$(hostname 2>/dev/null || cat /etc/hostname 2>/dev/null || echo unknown)}"

#=============================================================================
# OMARCHY ENVIRONMENT (Arch desktop; no-op elsewhere)
#=============================================================================
# When this file is linked as ~/.bashrc it replaces Omarchy's own file, which
# sourced its environment first and returns early on non-interactive shells.
# Keep that bootstrap here, guarded, or PATH loses OMARCHY_PATH and its bins.
if [[ -r /usr/share/omarchy/default/bash/env-bootstrap ]]; then
    source /usr/share/omarchy/default/bash/env-bootstrap
fi

#=============================================================================
# PI CLIPBOARD FORWARDING (herdr)
#=============================================================================
# Inside a multiplexer pane, pi has no SSH_* variables, so it cannot tell the
# session may belong to another machine and would copy to this machine's
# clipboard (wl-copy) only. PI_CLIPBOARD_OSC52=1 makes pi also emit OSC 52, which
# the multiplexer forwards to the client that is attached — the one the user
# pastes from. The old TUI marked its panes with HERDR_ENV; herdr-core marks them
# with HC_TERMINAL_ID / HC_TERMINAL_SOCKET, so both are checked. The same value
# also comes from environment.d (scripts/ensure-agent-clipboard.sh) for the
# launches that never read a shell rc; this line is what covers a pane whose
# shell predates that file.
if [[ -z "${PI_CLIPBOARD_OSC52:-}" ]]; then
    if [[ -n "${HERDR_ENV:-}" || -n "${HC_TERMINAL_ID:-}" || -n "${HC_TERMINAL_SOCKET:-}" ]]; then
        export PI_CLIPBOARD_OSC52=1
    fi
fi

#=============================================================================
# GRAPHICAL SESSION ENV FOR SSH-SPAWNED SHELLS
#=============================================================================
# The herdr server is started over SSH, so its environment has no
# WAYLAND_DISPLAY/DISPLAY (sshd does not forward them). Everything spawned in
# its panes inherits that, and clipboard tools then fail with
#   "Failed to connect to a Wayland server ... falling back to wayland-0"
# which breaks pi's Ctrl+V image paste (wl-paste) and wl-copy. Hyprland exposes
# the socket as wayland-1, not wayland-0, so point at whatever socket exists.
if [[ -z "${WAYLAND_DISPLAY:-}" && -n "${XDG_RUNTIME_DIR:-}" ]]; then
    for _dotfiles_wl_socket in "$XDG_RUNTIME_DIR"/wayland-[0-9]*; do
        [[ -S "$_dotfiles_wl_socket" ]] || continue
        export WAYLAND_DISPLAY="${_dotfiles_wl_socket##*/}"
        break
    done
    unset _dotfiles_wl_socket
fi
if [[ -z "${DISPLAY:-}" && -S /tmp/.X11-unix/X0 ]]; then
    export DISPLAY=:0
fi

#=============================================================================
# DEBUGGING BASH STARTUP / SSH LOGIN HANGS
#=============================================================================
# This file has opt-in checkpoints around common hang points (starship, zoxide,
# fzf, deno, virtualenvwrapper, and machine-local overrides). Debug output
# is written to stderr and is disabled by default so normal shells, SSH, scp, and
# sftp stay quiet.
#
# One-shot debug for a local interactive shell:
#   DOTFILES_BASHRC_DEBUG=1 bash -i
#
# One-shot debug for SSH/login startup:
#   ssh -tt HOST 'DOTFILES_BASHRC_DEBUG=1 bash -il'
#
# Persistent debug on a machine until removed:
#   touch ~/.bashrc_debug
#   # reproduce the slow/hung login, then disable it with:
#   rm ~/.bashrc_debug
#
# Agents/humans: when debugging hangs, look for the last printed checkpoint:
#   [bashrc:HH:MM:SS] <section>: before ...
# The line after that is the command/source likely hanging. Do not leave
# ~/.bashrc_debug enabled permanently on shared/remote machines.
_dotfiles_bashrc_debug_enabled=0
if [[ -n "${DOTFILES_BASHRC_DEBUG:-}" || -f "$HOME/.bashrc_debug" ]]; then
    _dotfiles_bashrc_debug_enabled=1
fi
_dotfiles_bashrc_debug() {
    [[ "${_dotfiles_bashrc_debug_enabled:-0}" == 1 ]] || return 0
    printf '[bashrc:%s] %s\n' "$(date +%H:%M:%S 2>/dev/null || echo '?')" "$*" >&2
}
_dotfiles_bashrc_debug "start flags=$- term=${TERM:-unset} ssh=${SSH_CONNECTION:+yes}"

# Keep non-interactive SSH/scp/sftp/remote-command sessions quiet and fast.
# Bash can read ~/.bashrc for remote commands; anything prompt/keybinding-related
# below this point should only run for interactive shells.
case $- in
    *i*) _dotfiles_bashrc_debug "interactive shell: continuing" ;;
    *)
        _dotfiles_bashrc_debug "non-interactive shell: returning early"
        unset DOTFILES_BASHRC_LOADING _dotfiles_bashrc_debug_enabled
        unset -f _dotfiles_bashrc_debug
        return
        ;;
esac

# Better history
export HISTCONTROL=ignoredups:erasedups
export HISTSIZE=
export HISTFILESIZE=
export HISTFILE=$HOME/.bash_eternal_history
# Persist history after every command without rereading the whole history file.
# `history -c; history -r` on every prompt can make SSH login appear to hang
# when ~/.bash_eternal_history is large.
_dotfiles_history_prompt='history -a; history -n'
if [[ "${PROMPT_COMMAND:-}" != *"$_dotfiles_history_prompt"* ]]; then
    if [[ -n "${PROMPT_COMMAND:-}" ]]; then
        PROMPT_COMMAND="$_dotfiles_history_prompt; $PROMPT_COMMAND"
    else
        PROMPT_COMMAND="$_dotfiles_history_prompt"
    fi
fi
unset _dotfiles_history_prompt
_dotfiles_bashrc_debug "history: configured"

# Append to history file, don't overwrite
shopt -s histappend

# Check window size and update LINES/COLUMNS after each command
shopt -s checkwinsize

# Autocorrect typos in path names
shopt -s cdspell
_dotfiles_bashrc_debug "shell options: configured"

#=============================================================================
# PATH
#=============================================================================
# Add user bin directories to PATH if they exist
[[ -d "$HOME/.local/bin" ]] && export PATH="$HOME/.local/bin:$PATH"
[[ -d "$HOME/bin" ]] && export PATH="$HOME/bin:$PATH"
# mise shims (tool/runtime manager — node, go, deno, uv, …)
[[ -d "$HOME/.local/share/mise/shims" ]] && export PATH="$HOME/.local/share/mise/shims:$PATH"

# Homebrew
if [[ -d "/opt/homebrew/bin" ]]; then
    export PATH="/opt/homebrew/bin:$PATH"
elif [[ -d "/usr/local/bin" ]]; then
    export PATH="/usr/local/bin:$PATH"
fi

# Linux Homebrew
if [[ -d "/home/linuxbrew/.linuxbrew/bin" ]]; then
    export PATH="/home/linuxbrew/.linuxbrew/bin:$PATH"
fi

# Miniconda (optional)
[[ -d "$HOME/miniconda3/bin" ]] && export PATH="$HOME/miniconda3/bin:$PATH"
[[ -d "/opt/miniconda/bin" ]] && export PATH="$PATH:/opt/miniconda/bin"
_dotfiles_bashrc_debug "path: configured fzf=$(command -v fzf 2>/dev/null || echo missing) starship=$(command -v starship 2>/dev/null || echo missing)"

#=============================================================================
# ALIASES
#=============================================================================
# Source bash_aliases if it exists
if [[ -f "$HOME/.bash_aliases" ]]; then
    _dotfiles_bashrc_debug "aliases: source $HOME/.bash_aliases"
    . "$HOME/.bash_aliases"
    _dotfiles_bashrc_debug "aliases: done"
fi

# Use gdircolors if available (macOS coreutils)
if command -v gdircolors >/dev/null 2>&1; then
    alias dircolors='gdircolors'
fi

# Enable color support of ls
if [ "$TERM" != "dumb" ]; then
    if command -v dircolors >/dev/null 2>&1; then
        eval "$(dircolors -b)"
        alias ls='ls --color=auto'
    fi
fi

#=============================================================================
# PROMPT - Configurable: "starship" (default) or "parrot" (10.0.3.13 style)
#=============================================================================
# To switch persistently:
#   dot prompt parrot     (writes "parrot" to ~/.config/dotfiles-bash-prompt)
#   dot prompt starship   (writes "starship" to ~/.config/dotfiles-bash-prompt)
# Or per-session:
#   export DOTFILES_BASH_PROMPT=parrot
#=============================================================================

_dotfiles_resolve_bash_prompt_style() {
    if [[ -n "${DOTFILES_BASH_PROMPT:-}" ]]; then
        echo "$DOTFILES_BASH_PROMPT"
    elif [[ -f "$HOME/.config/dotfiles-bash-prompt" ]]; then
        head -n 1 "$HOME/.config/dotfiles-bash-prompt" | tr -d '[:space:]'
    else
        echo "starship"
    fi
}

_dotfiles_init_starship_prompt() {
    # Auto-detect constrained machines and use a lightweight prompt config.
    if [[ ! -f "${STARSHIP_CONFIG:-}" ]]; then
        _use_minimal=0
        [[ -f "$HOME/.config/dotfiles-lightweight.enabled" ]] && _use_minimal=1
        [[ -d /web/htdocs ]] && _use_minimal=1
        _mem_kb=$(awk '/MemTotal/{print $2}' /proc/meminfo 2>/dev/null || echo 0)
        [[ "$_mem_kb" -gt 0 && "$_mem_kb" -lt 2000000 ]] && _use_minimal=1
        _cpu_count=$(nproc 2>/dev/null || echo 0)
        [[ "$_cpu_count" -gt 0 && "$_cpu_count" -le 2 ]] && _use_minimal=1

        if [[ $_use_minimal -eq 1 ]]; then
            _minimal_config="$HOME/.config/starship-minimal.toml"
            if [[ -f "$_minimal_config" ]]; then
                export STARSHIP_CONFIG="$_minimal_config"
            fi
        fi
        unset _use_minimal _mem_kb _cpu_count _minimal_config
    fi
    eval "$(starship init bash)"
}

_dotfiles_init_parrot_prompt() {
    local parrot_file="$HOME/.bashrc.d/parrot-prompt.sh"
    if [[ ! -f "$parrot_file" && -f "$HOME/dotfiles/bash/.bashrc.d/parrot-prompt.sh" ]]; then
        parrot_file="$HOME/dotfiles/bash/.bashrc.d/parrot-prompt.sh"
    elif [[ ! -f "$parrot_file" && -f "$HOME/.dotfiles/bash/.bashrc.d/parrot-prompt.sh" ]]; then
        parrot_file="$HOME/.dotfiles/bash/.bashrc.d/parrot-prompt.sh"
    fi
    if [[ -f "$parrot_file" ]]; then
        # Remove starship from PROMPT_COMMAND if switching live in the same shell
        PROMPT_COMMAND="${PROMPT_COMMAND//starship_precmd;/}"
        PROMPT_COMMAND="${PROMPT_COMMAND//starship_precmd/}"
        # shellcheck disable=SC1090
        source "$parrot_file"
        parrot_prompt yes
        return 0
    fi
    return 1
}

bash_prompt_parrot() {
    mkdir -p "$HOME/.config"
    echo "parrot" > "$HOME/.config/dotfiles-bash-prompt"
    export DOTFILES_BASH_PROMPT="parrot"
    _dotfiles_init_parrot_prompt
}

bash_prompt_starship() {
    mkdir -p "$HOME/.config"
    echo "starship" > "$HOME/.config/dotfiles-bash-prompt"
    export DOTFILES_BASH_PROMPT="starship"
    _dotfiles_init_starship_prompt
}

_dotfiles_prompt_style="$(_dotfiles_resolve_bash_prompt_style)"
_dotfiles_bashrc_debug "prompt: style=$_dotfiles_prompt_style"

if [[ "$_dotfiles_prompt_style" == "parrot" ]] && _dotfiles_init_parrot_prompt; then
    _dotfiles_bashrc_debug "prompt: parrot prompt initialized"
elif command -v starship >/dev/null 2>&1; then
    _dotfiles_bashrc_debug "prompt: starship found $(command -v starship)"
    _dotfiles_bashrc_debug "prompt: before starship init"
    _dotfiles_init_starship_prompt
    _dotfiles_bashrc_debug "prompt: after starship init"
elif [[ -x "$HOME/.local/bin/starship" ]]; then
    export PATH="$HOME/.local/bin:$PATH"
    _dotfiles_bashrc_debug "prompt: before local starship init"
    _dotfiles_init_starship_prompt
    _dotfiles_bashrc_debug "prompt: after local starship init"
elif _dotfiles_init_parrot_prompt; then
    _dotfiles_bashrc_debug "prompt: starship absent, fell back to parrot prompt"
else
    _dotfiles_bashrc_debug "prompt: using simple fallback prompt"
    if [ -z "${debian_chroot:-}" ] && [ -r /etc/debian_chroot ]; then
        debian_chroot=$(cat /etc/debian_chroot)
    fi
    PS1='${debian_chroot:+($debian_chroot)}\[\033[01;32m\]\u@\h\[\033[00m\]:\[\033[01;34m\]\w\[\033[00m\]\$ '
fi
unset _dotfiles_prompt_style
_dotfiles_bashrc_debug "prompt: configured"

#=============================================================================
# ZOXIDE - smarter cd command
#=============================================================================
# https://github.com/ajeetdsouza/zoxide
_dotfiles_bashrc_debug "zoxide: checking"
if command -v zoxide >/dev/null 2>&1; then
    _dotfiles_bashrc_debug "zoxide: before init"
    eval "$(zoxide init bash)"
    _dotfiles_bashrc_debug "zoxide: after init"
fi

#=============================================================================
# VIRTUAL ENVIRONMENT
#=============================================================================
# virtualenvwrapper settings
[[ -d "$HOME/.virtualenvs" ]] && export WORKON_HOME="$HOME/.virtualenvs"
if [[ -f "$HOME/bin/virtualenvwrapper_bashrc" ]]; then
    _dotfiles_bashrc_debug "virtualenvwrapper: before source"
    source "$HOME/bin/virtualenvwrapper_bashrc"
    _dotfiles_bashrc_debug "virtualenvwrapper: after source"
fi

#=============================================================================
# FZF
#=============================================================================
_dotfiles_bashrc_debug "fzf: checking"
if command -v fzf >/dev/null 2>&1; then
  _dotfiles_bashrc_debug "fzf: found $(command -v fzf) version=$(fzf --version 2>/dev/null | head -n 1 || echo unknown)"
  if fzf --help 2>/dev/null | grep -q -- '--bash'; then
    _dotfiles_bashrc_debug "fzf: before fzf --bash"
    eval "$(fzf --bash)" 2>/dev/null
    _dotfiles_bashrc_debug "fzf: after fzf --bash"
  else
    _dotfiles_bashrc_debug "fzf: --bash not supported, skipping"
  fi
fi

#=============================================================================
# MACHINE-SPECIFIC OVERRIDES
#=============================================================================
# These files exist in $HOME (not in repo) for per-machine configuration
for _dotfiles_local_bashrc in \
    "$HOME/.bashrc_macair" \
    "$HOME/.bashrc_ubu_oracle" \
    "$HOME/.bash_macair" \
    "$HOME/.bashrc_malo" \
    "$HOME/.bashrc_local"; do
    if [[ -f "$_dotfiles_local_bashrc" ]]; then
        _dotfiles_bashrc_debug "local: before source $_dotfiles_local_bashrc"
        . "$_dotfiles_local_bashrc"
        _dotfiles_bashrc_debug "local: after source $_dotfiles_local_bashrc"
    fi
done
unset _dotfiles_local_bashrc

_dotfiles_bashrc_debug "done"
unset DOTFILES_BASHRC_LOADING
unset -f _dotfiles_bashrc_debug
unset _dotfiles_bashrc_debug_enabled

# >>> END MANAGED CONFIG <<<

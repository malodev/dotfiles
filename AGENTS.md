# AGENTS.md — Agent-Managed Cross-OS Dotfiles

This repository is an **Agent-Managed Cross-OS Dotfiles** system supporting four primary environments from a single source of truth:
1. **macOS Workstation** (`Brewfile` + `mise` + GNU Stow + AeroSpace + SketchyBar)
2. **Linux Desktop / Omarchy** (`pacman`/`apt` + `mise` + GNU Stow + Hyprland / i3)
3. **Headless Linux / Rootless SSH** (`mise` userspace + GNU Stow, zero `sudo` required)
4. **Native Windows Workstation** (Windows Terminal + PowerShell 7 / Nushell + `mise` + Zero-Admin Directory Junctions + `$env:XDG_CONFIG_HOME = "$HOME\.config"`)

---

## 1. Quick Commands (`dot` CLI & Scripts)

Whenever working in this repository, start by inspecting the environment rather than guessing:

```bash
# 0. The `dot` CLI wraps everything below (bootstrap links it to ~/.local/bin/dot)
dot doctor [--json]   # platform, toolchain, links, drift
dot bootstrap [--full]  # Stage 0 seed
dot link              # stow packages + agent skills + overrides
dot overrides         # extract inline edits into untracked *_local files
dot validate          # installer + environment test suites
dot status            # git status of the checkout
dot prompt [parrot|starship|status]   # Bash prompt switcher
dot nvim [lite|malo|status]           # Neovim profile switcher
dot agent "<request>" # launch pi/claude here with `dot doctor --json` injected

# 1. Inspect OS, toolchain, symlinks, and config drift (human or JSON for agents)
./scripts/doctor.sh
./scripts/doctor.sh --json

# 2. Stage 0 minimal userspace bootstrap (mise + portable CLI + pi + links)
./bootstrap.sh --dry-run
./bootstrap.sh          # essentials: nvim-lite, essential pi packages
./bootstrap.sh --full   # + nvim-malo, zig, the optional pi extension set

# 3. System layer, unattended (never prompts; exits non-zero if a step failed)
./install.sh --yes --minimal

# 4. Validate installer, manifest, and isolated sandbox/container environments
./scripts/validate-install.sh
./scripts/test-environments.sh

# 4. Seed per-machine config and link agent skills
./scripts/init-pi-settings.sh [--full] [--force] [--diff]
./scripts/init-herdr-config.sh
./scripts/link-pi-agent-entries.sh --list [--full]

# 5. Extract inline edits into untracked *_local override files
./scripts/extract-local-overrides.sh
```

On **Native Windows (PowerShell in Windows Terminal)**:
```powershell
.\scripts\windows\doctor.ps1 -Json
.\bootstrap.ps1 -DryRun
.\scripts\windows\link-windows.ps1 -DryRun
```

---

## 2. Repository Architecture

- **Stage 0 Bootstrap (`bootstrap.sh`, `bootstrap.ps1`):**
  Solves the "chicken-and-egg" problem on a bare machine. Installs `mise` in userspace without requiring `sudo`/Admin, installs the portable baseline (`node`, `neovim`, `starship`, `zoxide`, `ripgrep`, `fd`, `fzf`, `jq`, `lazygit`), installs `@earendil-works/pi-coding-agent` together with `@earendil-works/pi-tui`, links the core configs (`nvim-lite` as `~/.config/nvim`, `starship.toml`, the pi/herdr templates, agent skills) and exposes the `dot` CLI.
  `--full` adds `zig`, points `~/.config/nvim` at `nvim-malo`, and enables the optional pi extension set (`pi/.pi/agent/settings-full.json.template` + `OPTIONAL_EXTENSIONS` in the linker).
- **Modular Unix Installer (`install.sh` + `scripts/install/*.sh`):**
  Declarative group and package installer driven by [`scripts/install/manifest.sh`](file:///Users/mauro/dotfiles/scripts/install/manifest.sh). See [`INSTALLER_ARCHITECTURE.md`](file:///Users/mauro/dotfiles/INSTALLER_ARCHITECTURE.md) for module responsibilities.
- **Native Windows Subsystem (`windows/` + `scripts/windows/*.ps1`):**
  Forces `$env:XDG_CONFIG_HOME = "$HOME\.config"` so Neovim, Starship, Lazygit, Bat, and Yazi use the same `~/.config` structure on Windows as on Unix, and uses zero-Admin **Directory Junctions** (`mklink /J`) to link `nvim-lite` / `nvim-malo` (plus `%LOCALAPPDATA%\nvim`), `nushell`, and the agent skills. `scripts/windows/ensure-execution-policy.ps1` sets the CurrentUser execution policy to `RemoteSigned` so the profile can load. Where a Group Policy enforces the policy nothing local outranks it (not `-Scope Process`, not `-ExecutionPolicy Bypass`), so the helper instead installs the policy-proof launchers (`windows/dotfiles-shell.cmd`, `windows/bootstrap-dotfiles.cmd`) and points the PowerShell profiles in Windows Terminal at them: an inline command is not a script file, so the execution policy does not govern it and the same configuration loads. `Invoke-DotfileScript` in `bootstrap.ps1` / `link-windows.ps1` does the same for the helper scripts, which is why both read `$env:DOTFILES_REPO`, and those helpers `return` instead of `exit` because an `exit` inside an evaluated block ends the caller too. `bootstrap.ps1 -EnableSsh` (or `scripts/windows/enable-ssh-server.ps1` on its own) turns on the built-in OpenSSH server: optional feature, automatic `sshd`, firewall rule, PowerShell as the SSH default shell and an optional authorised key. It needs Administrator rights once (it asks through UAC) and, where the account has none, points at Tailscale SSH instead. Every `.ps1` stays pure 7-bit ASCII: Windows PowerShell 5.1 reads BOM-less UTF-8 as Windows-1252, where `✓` ends in a byte that it takes for a closing quote and swallows the next line.
- **Cross-Harness Agent Ecosystem (`pi/.pi/agent/` + `scripts/link-pi-agent-entries.sh`):**
  Manages skills across `~/.agents/skills`, `~/.claude/skills`, and `~/.pi/agent/skills` without pruning OS-owned or host-local entries (`LOCAL_ONLY_ENTRIES`), and only ever replaces links it owns or that dangle — real files and live foreign links are left alone. The `dotfiles-maintainer` skill is linked for every harness. Herdr's pi integration file is **not** vendored: Herdr writes and overwrites `<extensions>/herdr-agent-state.ts` itself (`herdr integration install pi`, which `bootstrap.*` runs where Herdr exists), so it is a `LOCAL_ONLY_ENTRIES` entry and a plain `dot link` must never unlink it — doing so silently stops each agent's `pane.report_agent` reports and leaves Herdr showing every agent as idle. `herdr-subagent-state.ts` is ours and is linked by default.
- **Per-Machine Config Templates (`*.json.template`, `*.toml.template`):**
  `settings`, `keybindings`, `models`, `mcp` (native pi MCP, live file `~/.pi/agent/mcp.json`) and `herdr` ship as tracked templates; `scripts/init-pi-settings.sh` and `scripts/init-herdr-config.sh` seed the live, untracked files on first run and never overwrite an existing one. `--force` skips the host-endpoint files (`models`, `mcp`) unless `--force-host` is passed.
- **Sentinel-Based Local Overrides (`scripts/extract-local-overrides.sh`):**
  Managed shell and git files end with `# >>> END MANAGED CONFIG <<<` and source untracked `*_local` files (`~/.zshrc_local`, `~/.gitconfig_local`, etc.). Hyprland is not one of them: since Omarchy 4 its config is Lua, and machine overrides arrive through the `hypr.hyprland_local` module loaded by `require_optional()`.
- **Optional software ([`CATALOGUE.md`](CATALOGUE.md)):**
  The offer, not a dependency list: software worth installing on some machines, each entry saying
  what it gives you, what it requires, when to install it and when not, and how to verify, update
  and remove it. Nothing in it is installed by `bootstrap.sh`, `install.sh` or `dot link`. An agent
  reads the entry, checks the machine, asks (or reads the recorded decision), installs, verifies,
  and records the decision in `~/Work/AGENTS.md`; the entry itself never carries a machine's
  path, key or choice.
- **Adoption ([`ADOPTION.md`](file:///Users/mauro/dotfiles/ADOPTION.md)):**
  What belongs in the repository and what stays on the machine: the criterion (*if the value would be wrong on another machine, it does not belong here*), the three categories with their precedents, the signals that identify host-specific values, and the `dot adopt` process with the clean-room check that verifies the split.
- **Deployment Scenarios ([`DEPLOYMENT.md`](file:///Users/mauro/dotfiles/DEPLOYMENT.md)):**
  The three axes of any deployment (who drives, how the repository gets there, privilege and scope), the ten scenarios with exact commands — driver agent over SSH, terminal on the target, share or mount, locked-down targets, CI, WSL, fleet, repair, handover, offline — plus what to verify afterwards and the roadmap (`dot deploy`, host profiles).

---

## 3. Safety & Verification Rules for Agents

1. **Read [`pi/.pi/agent/AGENTS.md`](file:///Users/mauro/dotfiles/pi/.pi/agent/AGENTS.md):** Never run `rm -rf` or destructive commands without explicit user confirmation.
2. **Preflight with `--dry-run`:** Always run `--dry-run` (or `-DryRun` on PowerShell) before applying stow, bootstrap, or override migrations.
3. **Run the Test Suite:** Any change to `install.sh`, `bootstrap.*`, `scripts/install/*`, `scripts/doctor.sh`, `scripts/windows/*`, `nvim-lite`, or `nvim-malo` must pass:
   - `./scripts/validate-install.sh`
   - `./scripts/test-environments.sh`

4. **Expect another agent in the same repository.** `git fetch` before every push and rebase rather
   than force, keep commits small and single-purpose, and never rewrite a file another session
   touched in its last few commits without fetching first. Do not `git add` what you did not
   create or change on purpose: someone else's `*_local`, plan or scratch directory stays out.

5. **Clean room:** `./scripts/check-clean-room.sh` (also in the suite); exceptions go in
   `scripts/clean-room-allow.txt` with a reason.

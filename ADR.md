# Architecture Decision Records (ADR)

Simple journal-style decisions for this dotfiles repository.

## 2025-08-25

- **Brewfile host-specific includes**: Added `hosts/` directory with automatic hostname-based includes to `.Brewfile` for machine-specific package management
- **Package management separation**: Moved CLI tools (`mas`, `syncthing`) from Homebrew to Devbox, keeping Homebrew Cask for GUI applications only
- **Makefile brew operations**: Added comprehensive `make brew/*` targets for daily Homebrew Bundle operations with improved verbose output
- **Service management policy**: Defined clear separation of responsibility for background services:
  - `brew services` → For system-wide, always-on daemons (e.g., tailscaled, syncthing, shared Postgres/Redis, GUI agents). Managed via brew services and integrated with LaunchAgents/Daemons.
  - `devbox services` → For project-scoped or version-pinned dependencies (e.g., Postgres/Redis/Minio for development). Started/stopped alongside project environments for reproducibility.
  - Rule of thumb: system-wide → brew, project-specific → devbox.
- **Setup Tooling**: Use `Makefile` and `bootstrap.sh` for initial setup. This minimizes dependencies, requiring only standard tools like `git` and `make`, and avoids needing to install specialized dotfiles managers (e.g., Stow, chezmoi).
- **`.zshrc` Compatibility**: Maintain `.zshrc` for system compatibility, as Zsh is the default shell on macOS. This ensures tools that rely on Zsh for initialization (e.g., Docker, Devbox) function correctly, even if Zsh is not the primary interactive shell.
- **Layout Principle (Home Directory Mirror)**: The repository's root is structured to be a direct mirror of the user's home directory (`~/`). This principle dictates the location of all dotfiles.
    - **Rationale**: This simplifies deployment to a simple copy or symlink operation.
    - **Examples**: As a result, files like `.vimrc`, `.gvimrc`, and `.ansible.cfg` are placed in the root of the repository, corresponding to their intended location in `~/` and ensuring automatic discovery by their respective applications.

## 2025-08-29

- **AI Tools Configuration Strategy**: Established configuration management for AI development tools (Claude Code, Gemini CLI) with dynamic environment awareness:
  - **Approach**: Use EXCLUSIONS/CANDIDATES deployment control rather than complex .gitignore patterns for granular file-level deployment
  - **Claude Code**: `.claude/` directory excluded from deployment, but `.claude/CLAUDE.md` individually symlinked to provide environment context while allowing AI tool to manage its own cache/state files
  - **Gemini CLI**: File-level management of `.gemini/settings.json` via PARTIAL_LINKS (parent `.gemini/` excluded to protect credentials)
  - **Dynamic Package Reference**: Both tools reference Devbox global configuration (`~/.local/share/devbox/global/default/devbox.json`) and use commands like `devbox global list` to discover available development tools
  - **Rationale**: This hybrid approach allows AI tools to understand the development environment context while maintaining clean separation between configuration (git-managed) and runtime data (user-specific)

## 2025-XX-XX

- **Deployment Configuration Strategy**: Maintained UNIX-style deployment configuration pattern while eliminating hardcoded values

  **Context**: The repository used CANDIDATES (whitelist) and EXCLUSIONS (blacklist) files for deployment configuration, following classic UNIX patterns similar to rsync and tar. However, PARTIAL_LINKS (nested paths requiring selective symlinking) was hardcoded in the Makefile, creating inconsistency.

  **Initial Proposal**: Replace CANDIDATES/EXCLUSIONS/Makefile logic with a single declarative `deploy.conf` file using INI-style sections ([deploy], [partial], [special]).

  **Actual Decision**: Maintain CANDIDATES/EXCLUSIONS pattern, externalize PARTIAL_LINKS to separate file

  **Rationale for Decision**:
  - **UNIX Philosophy Preservation**: CANDIDATES/EXCLUSIONS follows standard whitelist/blacklist conventions used by rsync, tar, and other UNIX tools
  - **Appropriate Complexity**: The Makefile deployment logic (using `grep`, `tr`, `foreach`, `filter-out`, `wildcard`) is standard text processing expected from Makefile users, not genuinely "complex"
  - **Minimal Real Issue**: Only genuine problem was PARTIAL_LINKS hardcoded in Makefile rather than externalized like other configuration
  - **Consistency Over Simplification**: Three separate configuration files (CANDIDATES, EXCLUSIONS, PARTIAL_LINKS) maintain clear separation of concerns

  **Changes Implemented**:
  - Created `PARTIAL_LINKS` file with same format as CANDIDATES/EXCLUSIONS
  - Updated Makefile to load PARTIAL_LINKS from external file instead of hardcoding
  - Added clear comments documenting deployment configuration flow
  - Current PARTIAL_LINKS: `.local/share/devbox/global/default` (parent `.local` auto-excluded)

  **Configuration Structure**:
  ```
  CANDIDATES      → Whitelist of deployment targets (patterns like .??*, explicit paths)
  EXCLUSIONS      → Blacklist of files to skip (.git, .DS_Store, etc.)
  PARTIAL_LINKS   → Nested paths to symlink individually (parents auto-excluded)
  ```

  **Impact**:
  - Eliminated hardcoded configuration from Makefile
  - Maintained consistency (all deployment config in external files)
  - Preserved UNIX conventions and learning patterns
  - No additional learning curve (same format across all config files)
  - Easy extension (add lines to appropriate file)

  **Alternative Considered**: Consolidating to single `deploy.conf` with INI sections was considered but rejected to maintain UNIX simplicity and avoid introducing new configuration formats.

## 2026-01-02

- **Shell Configuration Cleanup**: Eliminated duplicate settings across shell configuration files while preserving multi-shell support

  **Context**: The repository tracked 7 shell configuration files (`.profile`, `.shellrc`, `.bash_profile`, `.bashrc`, `.zprofile`, `.zshenv`, `.zshrc`) with significant duplication. Settings like Homebrew/Devbox initialization, LANG, EDITOR, and LM Studio PATH were redundantly defined in 3-4 different files, causing maintenance burden and slower shell startup.

  **Initial Proposal**: Delete 6 "legacy" files and keep only minimal `.zshrc` for system compatibility, assuming Fish is the sole interactive shell.

  **Actual Decision**: Remove duplicate settings, NOT files - maintain all 7 shell configuration files

  **Rationale for Decision Change**:
  - **Multi-shell reality**: The environment requires support for three shells with distinct roles:
    - **Zsh**: Login shell (default for SSH connections, security consideration)
    - **Fish**: Interactive shell (launched by iTerm for daily use)
    - **Bash**: Internal shell (used by development tools like Claude Code, script execution)
  - **Cannot consolidate further**: Bash and Zsh require separate configuration files due to incompatible syntax (e.g., `shopt` vs `setopt`, `bind` vs `bindkey`)
  - **Minimum viable set**: 5 files are technically required (`.profile`, `.bash_profile`, `.bashrc`, `.zprofile`, `.zshrc`); `.shellrc` and `.zshenv` provide useful modularization

  **Changes Implemented**:
  - **Duplicate Removal** (8 locations, ~46 lines):
    - `.zshrc`: Removed 6 duplicates (LANG, EDITOR, terminal colors, Homebrew init, Devbox init, LM Studio PATH)
    - `.bashrc`: Removed 1 duplicate (LM Studio PATH)
    - `.bash_profile`: Removed 1 duplicate (LM Studio PATH)
    - All removed settings were already centralized in `.profile` or `.shellrc`
  - **Load Order Optimization**:
    - `.bashrc`: Removed redundant `.profile` sourcing (already loaded by `.bash_profile` during login)
    - `.zshrc`: Removed redundant `.profile` sourcing (already loaded by `.zprofile` during login)

  **Final Configuration Structure** (clear separation of concerns):
  ```
  .profile        → Environment variables (LANG, EDITOR, Homebrew, Devbox, PATH)
                    Sourced by: .bash_profile, .zprofile

  .shellrc        → Common interactive settings (aliases, terminal colors)
                    Sourced by: .bashrc, .zshrc

  .bash_profile   → Bash login shell (sources .profile, conditionally sources .bashrc)
  .bashrc         → Bash interactive shell (Bash-specific: history, keybindings)

  .zprofile       → Zsh login shell (sources .profile)
  .zshenv         → Zsh environment (early init, currently loads .zsh.d/zshenv.*)
  .zshrc          → Zsh interactive shell (Zsh-specific: setopt, compinit, fzf, Docker)
  ```

  **Impact**:
  - Improved shell startup speed (eliminated 8 duplicate initializations)
  - Reduced maintenance burden (single source of truth for common settings)
  - Preserved cross-shell compatibility (Bash/Zsh/Fish all supported)
  - Clearer mental model (each file has a specific, documented purpose)

  **Testing**: Verified Zsh and Bash functionality after changes - all environment variables (LANG, EDITOR), tools (Homebrew, Devbox), and PATH modifications work correctly in both shells.

## 2026-03-11

- **Host-Specific Configuration Management**: Established strategy for managing machine-specific dotfiles while maintaining separation from Brewfile management

  **Context**: The tailscale-monitor LaunchAgent is only needed on iMac-2020 (remote access monitoring), not on MacBook devices. This raised the question of how to properly manage host-specific dotfiles configuration, particularly for files in `~/Library/LaunchAgents/`.

  **Existing Brewfile Strategy**: Already had well-functioning Brewfile host management:
  - Common packages: `.Brewfile` (all hosts)
  - Host-specific packages: `hosts/{hostname}.Brewfile`
  - Automatic inclusion via Ruby code in `.Brewfile`:
    ```ruby
    host = `hostname`.strip.split(".").first
    hostfile = File.expand_path("hosts/#{host}.Brewfile", __dir__)
    instance_eval(File.read(hostfile), hostfile) if File.exist?(hostfile)
    ```

  **Options Considered**:

  **Option A - Separation Model (分離型)**:
  ```
  hosts/
    iMac-2020.Brewfile              # Packages (flat, auto-included by .Brewfile)
    iMac-2020/
      Library/LaunchAgents/...      # Dotfiles (nested, CANDIDATES_HOST)
  ```

  **Option B - Complete Integration (完全統合型)**:
  ```
  hosts/
    iMac-2020/
      .Brewfile                     # Packages (nested, requires .Brewfile path update)
      Library/LaunchAgents/...      # Dotfiles (nested, CANDIDATES_HOST)
  ```

  **Actual Decision**: Option A (Separation Model)

  **Rationale**:
  - **Minimal change**: Existing `.Brewfile` include logic works perfectly, no modification needed
  - **Clear separation of concerns**: Brewfile (packages) vs dotfiles (configuration) have different purposes
  - **Current simplicity**: Only one host-specific dotfile (tailscale-monitor.plist) at present
  - **Lower risk**: No changes to working Brewfile include mechanism
  - **Brewfile discoverability**: `ls hosts/*.Brewfile` is simpler than `ls hosts/*/.Brewfile`
  - **Future migration path**: Can move to Option B later if host-specific dotfiles significantly increase

  **Implementation**:
  - Structure:
    ```
    hosts/iMac-2020.Brewfile              # Existing, unchanged
    hosts/iMac-2020/CANDIDATES_HOST       # New: host-specific deployment targets
    hosts/iMac-2020/Library/LaunchAgents/
      local.tailscale-monitor.plist       # Moved from home/Library/LaunchAgents/
    ```

  - Makefile additions:
    - New `deploy-host-overlay` target in `home/Makefile`
    - Reads `hosts/{hostname}/CANDIDATES_HOST`
    - Symlinks files from `hosts/{hostname}/` to `$HOME`
    - Runs after `deploy-base` and `deploy-partial-links`

  - Deployment flow:
    1. Base deployment: `home/` → `$HOME` (via CANDIDATES/EXCLUSIONS)
    2. Partial links: selective nested paths (via PARTIAL_LINKS)
    3. Host overlay: host-specific additions (via CANDIDATES_HOST)

  **Impact**:
  - iMac-2020: Gets tailscale-monitor.plist via host overlay
  - MacBookAir2020/2025: No host-specific dotfiles, unaffected
  - Brewfile management: Unchanged, continues to work as before
  - Future extensibility: Easy to add more host-specific dotfiles as needed

  **Alternative Considered**: Option B (complete integration) was rejected primarily due to unnecessary complexity for current needs, but remains viable if host-specific configuration grows significantly in the future.

## 2026-11-25

- **Gemini CLI → Antigravity CLI (agy) Migration**: Replaced Gemini CLI with Antigravity CLI as the research agent in both global settings and the Claude Code Orchestra.
  - **Reason**: Google shut down Gemini CLI on 2026-06-18; Antigravity CLI (`agy`) is the official successor.
  - **Package**: `gemini-cli` → `antigravity-cli` in Devbox global (CLI → Devbox policy; `brew install --cask antigravity` is the desktop app, not the CLI).
  - **Settings**: `~/.gemini/` is no longer symlinked. agy rewrites `~/.gemini/config/mcp_config.json` and `~/.gemini/antigravity-cli/settings.json` atomically (verified for `mcp_config.json`: a symlink is replaced by a real file). MCP servers are applied with `make agy-mcp` (`agy mcp add` is add-or-update) instead.
  - **Orchestra**: `gemini -p` → `agy -p`; `--include-directories` → `--add-dir`; stdin file input replaced by file paths in the prompt. Workspace skills moved from `.gemini/skills/` to `.agents/skills/`. `GEMINI.md` is still read by agy and is kept.
  - **Logs**: CLI log tool name is `agy`; checkpointing still reads legacy `gemini` entries.

- **herdr (agent multiplexer)**: Added herdr via Devbox for running multiple AI agents in one terminal.
  - Config: `.config/herdr` via PARTIAL_LINKS
  - Claude Code: release-matched skill (`herdr --skill`) at `.claude/skills/herdr` via PARTIAL_LINKS; state hook installed with `herdr integration install claude` into the managed `.claude/hooks` and `settings.json`

## 2026-11-26

- **Remove Claude Code Orchestra**: Uninstalled the project-level multi-agent framework (based on claude-code-orchestra) from this repository.
  - Removed `.claude/{agents,docs,hooks,rules,skills,settings.json}`, `.codex/`, `.gemini/`, `.agents/`, the Orchestra section of `AGENTS.md`, README acknowledgments, the LICENSE MIT note, `.gitignore` overrides for `.codex/.gemini/.agents`, and the `cinit` fish abbr.
  - Kept `.claude/CLAUDE.md` (link to `AGENTS.md`) and the local-only `.claude/settings.local.json`.
  - Reason: the delegation hooks kept nudging every task toward Codex/agy, its Codex invocation (`gpt-5.2-codex`, `--full-auto`) no longer worked, and the template rules targeted Python projects rather than dotfiles.
  - Global settings (`home/.claude/`), devbox packages (codex, antigravity-cli) and `make agy-mcp` are unaffected.

## 2026-11-29

- **herdr-core (hc) launch templates for the Chief method**: Added Chief/Worker role templates at `home/.config/herdr-core/templates/` (`chief`, `architect-claude`, `developer-codex`, `tester-claude`, `reviewer-claude`, `reviewer-codex`), deployed via PARTIAL_LINKS (`.config/herdr-core/templates`). The parent `~/.config/herdr-core/` stays a real directory for machine-local core config.
  - Role instructions live in the template bodies (hc sends body + task as the first message); no separate `roles/` dir or generator. Home-mirror layout kept instead of a new `~/dotfiles/herdr/` tree.
  - Template `command` is run as an `sh -c` line: quoting works (`--allowedTools "Bash(hc send:*)"`), `~`/`$HOME` expand, JSON arrays do not. `hc templates` reads them through the symlink without a restart.
  - Template launches are preferred over `hc run claude "<task>"`: they report `first_message.sent/started`, and a plain argv task is not tracked as a launch task, so a startup `idle` can end `hc wait --children all` early (observed with Codex).
  - Codex must run with `--no-daemon` (per `hc --skill`). In `-s workspace-write`, `hc send` fails: the sandbox blocks the core socket (it needs `sandbox_workspace_write.network_access=true`). `--add-dir` on the core state dir is worse: hc then tries to start a second core. So Codex templates run without network and report as their final answer; Chief reads it with `hc read` after OSC 7501 `done`.
  - **Role definitions split out (2026-11-29, later)**: Agent-neutral role bodies live in `home/.config/herdr-core/roles/{chief,architect,developer,tester,reviewer}.md` (PARTIAL_LINKS `.config/herdr-core/roles`). hc templates have no include mechanism (frontmatter keys seen: `name`, `description`, `command`, `submit`, `paste_gap_ms`), so each `<role>-<agent>` template is a thin wrapper: its body tells the agent to read the role file first and prefix reports with `[role: <role>]`, plus the agent-specific report method. Names keep the agent suffix because roles will be reassigned across agents.
  - Claude Code checks both the symlink and its target before reading outside the working directory, so Claude templates allow `Read(~/.config/herdr-core/roles/**)` and `Read(/$(realpath ~/.config/herdr-core/roles)/**)`. `--add-dir` was avoided because with `acceptEdits` it would also auto-approve edits to the role files. Codex sandboxes (workspace-write and read-only) read the role files without extra flags.
  - Legacy `herdr` 0.9.5 integration (`.config/herdr`, `.claude/skills/herdr`, `herdr-agent-state.sh` hook) is left as is: the hook exits early without `HERDR_ENV=1`, which herdr-core terminals do not set.
  - **Antigravity CLI worker (`developer-agy`)**: agy 1.5.13 passed the hc acceptance tests (OSC 7501 as `app: antigravity`, `hc send` with sender tags, done/blocked detection, parallel mixed team, minimal Chief run). `--mode accept-edits` still prompts for every shell command, so the template passes session-only allow rules via `agy --settings '{"permissions":{"allow":[...]}}'` (`command(python3)`, `command(hc send)`, `read_file(...)` for the role dir and its realpath) instead of persisting them to `~/.gemini/antigravity-cli/settings.json`. `--settings` is documented only in `agy --help`. First launch in a new folder blocks on "Trust this folder?" (saved to `trustedWorkspaces`); that stays a human decision.
- **Chief from the Herdr App (Phase 3)**: The Chief is started like any other agent, from the tab bar's + menu, inside an ordinary space. No `keys.json` change (any edit makes it user-owned and stops new default shortcuts from arriving).
  - `home/bin/hc-chief`: runs the `chief` hc template interactively in the current terminal. It reads the template's `command:` and body (the body becomes the first prompt, after `--`), so the template stays the single source of truth for both `hc run chief` and the menu.
  - `home/.config/herdr-app/programs.json` (PARTIAL_LINKS): `chief` entry with `run: ["hc-chief"]`, so the + menu (`knownAgents()`) lists "Chief". `run` is argv, not a shell line, hence the wrapper.
  - `home/.profile`: `~/bin` is now prepended to PATH for zsh/bash login shells too (fish already had it). Herdr App checks and launches menu agents through the login shell (zsh here); without it `hc-chief` was reported as not installed and hidden from the menu.
  - Dropped: a "New Chief space" palette mod (first a custom folder dialog, then a direct `space.new` entry plus the system folder picker). Herdr is best treated as a multi-purpose terminal: make a space as usual (Cmd+N) and add the Chief tab from the + menu. A dedicated "space with a Chief" command added little.
  - Model selection stays with the default model (switch with `/model`), by decision.

## 2026-11-30

- **Devbox `--init-hook` dropped from `.profile` (2026-11-30)**: `devbox global shellenv --init-hook` only adds `. .devbox/gen/scripts/.hooks.sh`, which ran the nodejs plugin's `setup-corepack.mjs` (a no-op: `DEVBOX_COREPACK_ENABLED` is set in no shell) and the global `init_hook` `echo 'Welcome to devbox!' > /dev/null` (the `devbox init` template, unchanged since the 2025-04-15 Nix→Devbox move). Fish had already dropped the flag (`bd7c181`, devbox issue #2480: fish sources the POSIX hook script and fails), so zsh/bash now match fish, and the no-op `init_hook` is removed from the global `devbox.json`. To use Corepack or a real init hook later, re-add `--init-hook` in `.profile` (zsh/bash only) or set the needed variables directly.
- **Phase 4 prep: worktrees, handoff, Node tests (2026-11-30)**: `roles/chief.md` gains a Git Worktree procedure (one branch and worktree per parallel Worker under `~/.herdr/worktrees/<repo>/<branch>`, the Herdr App default; testers get a worktree without the implementation; Workers never commit because Codex's sandbox cannot write the main `.git` from a worktree, so the Chief reviews diffs, commits and merges; TDD merge order) and a `docs/HANDOFF.md` record/resume procedure. Templates allow Node tests: `tester-claude` adds `Bash(node --test:*)`, `developer-agy` adds `command(node)`. `roles/tester.md`: JavaScript tests use `node:test` without extra packages.
- **Intel Macs: AI CLIs from Homebrew (2026-11-30)**: Nixpkgs 26.11 dropped x86_64-darwin, so `devbox global install` fails on the Intel iMac-2020 and devbox packages there are frozen at their installed versions (issue #6). The AI agent CLIs, which must stay current, now come from Homebrew casks on that host (`hosts/iMac-2020.Brewfile`: `claude-code`, `codex`, `antigravity-cli`; all ship x86_64 builds, Homebrew marks Intel as Tier 3). `.profile` and `config.fish` put `/usr/local/bin` ahead of the devbox profile when `HOMEBREW_PREFIX` is `/usr/local` (Intel Homebrew), so the casks win; Apple Silicon hosts are unchanged. The longer-term choice (pin Nixpkgs per host, move more tools to Homebrew, or retire Intel hosts) is tracked in #6.
- **`~/.local/bin` on PATH (2026-11-30)**: herdr-core installs `hc` to `~/.local/bin`, which no login profile put on PATH; it only worked on the MacBook because terminals inherited the Herdr App's environment. On a machine added with `hc machine add`, terminals get PATH from the login profile only, so Chief/Workers there could not run `hc send`/`hc run`. `.profile` and `config.fish` now prepend `~/.local/bin` when it exists.
- **Herdr Workers: fewer permission stops, Chief waits for instructions (2026-11-30)**: In the Phase 5 away test (iMac-2020), work survived the MacBook sleeping but Workers stopped five times on permission prompts for read-only commands (`git status`, `git diff --stat`, a compound `cat; ls; echo`), `node -e`, and a heredoc write. `tester-claude` now allows `node -e`, read-only git (`status`/`diff`/`log`/`show`) and `ls`; `reviewer-claude` allows those git commands, `ls` and `node --test`; `developer-agy` allows the same git commands and `ls` (session-only rules). Claude templates tell Workers to run one command at a time without `;`, `&&`, `|`, `$(...)`, heredocs or redirects, and to write files with Edit/Write. `roles/chief.md`: the Chief does only requested work (a resumed Chief reports status and waits instead of starting the HANDOFF's next step), delegates implementation and tests even when they are a few lines (it edits only the SPEC, `docs/HANDOFF.md` and merge conflicts), and tells the human which Worker is stuck on which command.
- **GitHub Copilot CLI (2026-11-30)**: Added because the user has a Copilot licence; it is installed to be available, not yet wired into Herdr templates. Apple Silicon: devbox global `github-copilot-cli` (nixpkgs 1.0.114). Intel iMac-2020: `cask "copilot-cli"` in `hosts/iMac-2020.Brewfile`, like the other AI CLIs (dotfiles#6). herdr-core recognises it as agent `copilot` (OSC state reported), and it asks for folder trust on first run like the others.
- **reviewer-copilot (2026-11-30)**: Copilot CLI joins as a reviewer with MAI Code 2 (Microsoft; a model family no other Worker uses; cheap, $0.50/$2.50 per 1M tokens), capped at 300 AI credits per launch. Copilot's allow rules split only the first word for unknown commands: `shell(node --test)` and `shell(hc send)` do not match, while `shell(node)` and `shell(hc)` allow every node/hc command, and `--deny-tool 'shell(hc ls)'` does not block `hc ls`. So the template allows no shell rules (Copilot runs read-only commands like `git status` without asking), denies `write`, and reports as its final answer like `reviewer-codex`. Copilot drops hc's first message at startup (4 of 4 launches, `first_message.started: false`); `roles/chief.md` tells the Chief to wait and resend the template body plus the task. Smoke test on a seeded bug: found both bugs and the missing tests, 0.74 AI credits.
- **Chief commit messages without Worker names (2026-11-30)**: Chiefs had been appending Worker and template names to commit subjects, e.g. `fix: ... (by si-dev6/developer-agy)`. That is not a rule anywhere; the Chief added it on its own. `roles/chief.md` now says commit messages name no Worker, template or AI; who did what is recorded in `docs/HANDOFF.md`. Claude Code's own `Co-Authored-By` trailer is out of scope here and is left as it is.

## 2026-12-07

- **hc-chief resumes the previous Chief session (2026-12-07)**: `hc-chief` (the Herdr App + menu "Chief") now continues the folder's previous Chief conversation instead of starting fresh. SPEC: `docs/specs/hc-chief-resume.md`; tests: `tests/hc-chief_test.py` (28, `python3 tests/hc-chief_test.py`).
  - Not `claude --continue`: it opens the folder's most recent conversation, which may be a plain claude or a Worker session. Instead `hc-chief` picks the ID itself (`--session-id`, from `uuidgen`) and records it per physical folder (`pwd -P`) in `${XDG_STATE_HOME:-~/.local/state}/hc-chief/sessions/<cksum>-<len>` (line 1 ID, line 2 folder). Next launch uses `--resume <id>` if `~/.claude/projects/*/<id>.jsonl` still exists, otherwise starts new and overwrites the record.
  - On resume the first prompt is a short instruction (re-read `roles/chief.md`, check state per the resume procedure, report and wait), not the template body; `HC_CHIEF_RESUME_PROMPT` overrides it.
  - `hc-chief --new` and a second menu entry "Chief (new)" start a new conversation. `hc run chief` (template launch) still always starts new.
  - Out of scope: two Chiefs in the same folder at once would resume the same session.
- **Herdr terminals open in fish (2026-12-07)**: The macOS login shell stays `/bin/zsh` (fish lives in the devbox Nix profile and is not in `/etc/shells`; a broken devbox would break logins, and Claude Code's Bash tool keeps using `$SHELL`). Only Herdr terminals switch: `home/.config/herdr-core/config.toml` (new PARTIAL_LINKS entry) sets `shell = ["/bin/zsh", "-lc", "command -v fish >/dev/null && exec fish -l; exec zsh -l"]`, so a missing fish falls back to zsh instead of `spawn_failed`. Agent-menu launches (login shell) and `hc run` commands (`sh -c`) are unaffected; it applies to new terminals only.
- **Herdr theme `solarized-light-hc` (2026-12-07)**: Vim looked unreadable in Herdr although `.vimrc` was unchanged. Its `colorscheme solarized` (2011 altercation version, 16-colour mode) uses the terminal's ANSI palette and asks the terminal for its background; the iTerm profile was Solarized Light, while Herdr showed graphite (dark), so vim got a foreign palette and `background=dark`. Added `home/.config/herdr-app/themes/solarized-light-hc.json` (PARTIAL_LINKS; `themes/` stays a real directory): Solarized Light on the stock `#fdf6e3`, darkened for the owner's eyes (body text 6:1, emphasized 7:1, comments 3.8:1, accents 4:1 WCAG, hues within 0.4°; a first 7 / 8 / 4.5 version felt slightly too strong). SPEC: `docs/specs/herdr-solarized-light-hc.md`. Selected with `herdr-app do app.theme --name solarized-light-hc`, stored by the app in `layouts/.state/main.json` as the light half (`dark` stays graphite), so it is per-machine app state, not managed here.
- **iTerm2 profile "Solarized Light HC" (2026-12-07)**: Same colours as the Herdr theme, as a Dynamic Profile `apps/iterm2/profiles/05-solarized-light-hc.json` (parent `Default`, so font etc. are inherited; `Use Bright Bold` off). The `tmux` profile now inherits it. `Default` itself is left alone: its GUID also exists as a regular profile in the iTerm plist, which holds the real settings. Colours are a straight conversion of `themes/solarized-light-hc.json`; change both together. Parents must live in files with smaller numeric prefixes (00 → 05 → 10). Making it the default profile is a manual step in iTerm (Settings → Profiles → Other Actions → Set as Default).

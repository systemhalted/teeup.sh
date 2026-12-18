# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

### Fixed
- **`teeup update` stops waiting on a broken Homebrew.** If `brew update` fails, teeup skips the package upgrade on this run and tries it again on the next update. Before, a failed Homebrew Ruby download could make the update seem frozen.
- **Terminal replies in prompts.** teeup removes characters such as `[?2026` that `gum` reads from a terminal reply. A name or email address that still contains them is refused, and the wizard asks again.
- **Missing commands for apps installed outside Homebrew.** Install and doctor now explain how to add a missing command such as VS Code's `code` when teeup uses an existing app.
- **WezTerm reports broken local overrides.** If `local.lua` raises an error or returns a value other than a table, WezTerm uses teeup's defaults and reports the error in a notification, the debug overlay and `teeup doctor wezterm`. `teeup update` replaces `~/.config/wezterm/wezterm.lua` if you did not edit it. If you edited it, `teeup doctor wezterm` tells you which block to copy.

## [0.4.0-beta] - 2026-11-03

User tools such as ripgrep, Neovim and Starship now come from mise at the versions of the release, and a version you choose with `mise use -g` wins. The installer works on a network that re-signs HTTPS.

### Added
- **The installer works on a network that re-signs HTTPS.** When `git clone` fails with a certificate error, the installer makes a temporary bundle from Apple's public roots and the certificates an administrator trusts in the System keychain, and clones again. When no certificate is trusted, it stops and shows the `security add-trusted-cert` command. The manual shows how to download the installer on such a network.
- **Raycast.** `teeup install raycast` installs the Raycast launcher from its Homebrew cask, and the menu offers it under Apps. MacPorts has no port of it, so teeup shows the download page there.
- **Editor settings.** Two answers select the editor that the shell puts in `EDITOR`, `VISUAL`, and `SUDO_EDITOR`. `TEEUP_EDITOR` is for a local session, for example `emacsclient -c` or `zed --wait`. `TEEUP_TERMINAL_EDITOR` is for SSH, and for a local session when `TEEUP_EDITOR` has no value. The wizard asks for both after the Emacs flavor, and the machine file can pin them. `teeup config set` accepts both, and shows a warning when the editor is not a command on `PATH`.
- **`mise_tools` capability field.** `<tool>:<command>` pairs, linted by `teeup commands --check`, removed by `teeup remove` and `teeup uninstall`, and checked by `teeup doctor`, which also names the old Homebrew or MacPorts copy of each tool with the command that removes it.
- **A migration for existing Macs.** It installs and links the pinned tools and keeps the package-manager copies.

### Changed
- **Your global mise choice wins.** Run `mise use -g <tool>@<version>`, then run `teeup update` or `teeup configure <capability>` to update teeup's link. teeup keeps the release version installed. Run `mise unuse -g <tool>`, then run `teeup update` to return the link to it. Doctor reports a linked choice as healthy.
- **`teeup config edit` says which editor it opens.** Before the editor starts, teeup prints the command and the variable that chose it, for example `(from VISUAL; set VISUAL= to use EDITOR)`, so an exported `VISUAL` no longer hides that `EDITOR` was ignored. The help text and the manual name `VISUAL=` too.
- **The installer starts a new zsh login shell when `./bootstrap` succeeds,** so the `teeup` command works in the same terminal. The last line of `./bootstrap`, run by hand, says to run `exec zsh -l`.
- **`teeup version` shows the commit.** On a release, it prints the version only. After a release, it also prints the number of commits after the release, the branch and the commit, for example `0.3.0-beta+6 (main, 3c4b7b4)`. `teeup status` shows the same text.
- **git follows the shell's editor.** `teeup configure git` no longer writes `core.editor` or `sequence.editor`, so `git commit` and `git rebase -i` use `VISUAL`, then `EDITOR`. Before, git used `emacsclient -t` or `vim`, whatever the editor answers said. To give git its own editor, set `core.editor` in `~/.config/git/local`.
- **User tools come from mise, at the versions of the release (#112).** ripgrep, fd, fzf, bat, eza, zoxide, yq, tealdeer, dust, delta, git-lfs, lazygit, Starship, Neovim, tmux, Herdr and the Ollama command install through mise at the versions in `share/teeup/tools.lock`, and `~/.local/bin/<command>` links to teeup's own link in `~/.local/state/teeup/tools`, which points at the binary, so a call starts no mise process. teeup treats a file in `~/.local/bin` as its own only when it is a link into that directory. `~/.config/mise/conf.d/teeup.toml` records the same versions, so `mise prune` keeps them. A release changes the lock; `teeup update` installs and links the new versions and leaves the old ones for `mise prune`. What teeup itself needs (mise, git, gh, gum, jq, the zsh layer), tools mise has no package for, btop, Colima and every cask stay with Homebrew or MacPorts.
- **`teeup update` upgrades Homebrew or MacPorts packages only when it moves teeup.** Formulae cannot be pinned, so an update that stays on the same commit leaves their versions where they are.
- **mise installs earlier.** It now comes right after `teeup-runtime` in the core tier, before zsh, Starship, cli-tools and git. Starship, cli-tools and git install their tools through it.
- **Ollama without its app.** When the `ollama-app` cask cannot install (macOS 13, MacPorts), the `ollama` command still comes from mise, and teeup says to start the server with `ollama serve`. The formula fallback is gone.

### Fixed
- **Edited CA bundles are detected.** The CA-bundle check records a checksum with its freshness marker, so `teeup doctor` compares the bundle with the keychains after its certificates are edited or removed. Markers created by earlier versions also trigger a full comparison.
- **An interrupted informational write no longer stops bootstrap.** Dry-run state previews and progress, success, or warning lines retry a failed terminal write once and continue if it still cannot be printed.
- **Empty or broken app bundles no longer count as installed.** An app bundle must contain `Contents/Info.plist` or an entry in `Contents/MacOS` before teeup skips its cask install or accepts it in doctor.
- **Package manager changes through `teeup config edit`.** After the package-manager capability is installed, editing `TEEUP_PACKAGE_MANAGER` now refuses the change and restores the previous answers file, matching `teeup config set`.
- **The lazy shims stay last on PATH.** An installer line in `~/.zshrc` or `local.zsh` that appends to PATH put its directories after teeup's shims, so `teeup doctor` warned. Before each prompt, the shell now moves the shims back to the end and drops duplicate PATH entries.
- **`teeup doctor` checks every capability it is given.** `teeup doctor git starship` checked only `git` and ignored the rest without a message. Now it checks each one, and an unknown name stops the run before any check.
- **One cask whose app is gone no longer fails every cask upgrade.** `teeup update` leaves such a cask out of `brew upgrade --cask`, and says how to put it back or remove it. When the upgrade still fails, it names only the casks that are still out of date, not every cask. `teeup remove --packages` uninstalls such a cask with `--force`, so the capability no longer stays marked as installed.
- **A cask whose app macOS removed is reinstalled.** When Homebrew lists a cask but its app is gone from /Applications (Gatekeeper's Move to Trash, or App Management undoing the terminal's change), `teeup install` reinstalls the cask instead of saying "Already installed". `teeup doctor` names that cause. If the app is still missing after the reinstall, teeup says which macOS setting to check.
- **Ctrl-C stops the whole run.** Homebrew catches Ctrl-C and exits 1, so `teeup update` reported "Homebrew could not refresh its index." and carried on. `teeup` and `./bootstrap` now stop after the current command, with exit status 130, and run no later step.
- **`EDITOR` and `VISUAL` stuck at `vim`.** `~/.zshenv` reads the shell layer before macOS adds `/usr/local/bin` to `PATH`, so the shell did not find `emacsclient` there and selected `vim`. The layer now adds `/usr/local/bin` itself. It also records the editor that it selected, and a later pass selects again when the value did not change.
- **`./bootstrap` and the installer stop early, naming the folder and a command to inspect or fix it, when a folder teeup writes to is not writable.** On a MacBook Air, `./bootstrap` died part way through the wizard with a bare `mkdir: ... Permission denied`.


## [0.3.0-beta] - 2026-10-07

teeup installs with one line, and `teeup update` now follows releases instead of `main`. Every existing installation tracked `main`, so it keeps its checkout, moves forward with the next release, and shows a notice about `teeup update --main`.

### Added
- **One-line installer.** `curl -fsSL https://teeup.systemhalted.in/install.sh | bash` installs the Xcode Command Line Tools if they are missing, clones teeup at its newest release, and runs `./bootstrap`. Options after `bash -s --` go to bootstrap. The installer is published with the manual on every release tag.

### Changed
- **`teeup update` follows releases.** It moves the checkout to the newest release tag on `main` instead of pulling `main`, and never moves it backwards. A checkout already ahead of the newest release stays where it is. `teeup update --main` follows `main` instead, `teeup update --release` switches back, and the choice is saved as `TEEUP_UPDATE_CHANNEL`. A checkout on `main` with no saved choice gets a one-line notice.

### Fixed
- **FAQ on package upgrades.** The FAQ said that `teeup update` upgrades every Homebrew package. It upgrades only the packages that teeup capabilities use, as it has since 0.2.0-beta.

### Development
- **Release checks.** `tests/lib/channel.sh` runs the release rule against real git repositories, and `tests/install.sh` runs the installer against a fixture repository with the Command Line Tools mocked. CI lints `install.sh`.
- **A flaky docs test.** The checks of the manual's `teeup remove` counts no longer pipe `printf` into `grep -q`, which failed with a broken pipe under `pipefail` on CI.

## [0.2.1-beta] - 2026-10-07

teeup now installs its own `gh` and accepts a command already on `PATH` only when it runs. The manual is rewritten in ASD-STE100 Simplified Technical English.

### Changed
- **WezTerm workspace picker.** Leader s now lists the workspaces configured in `local.lua`, then every other open workspace. Choosing a configured workspace that is not open yet opens it in its `cwd`. Before, the picker listed only the workspaces that were already open.
- **Manual in Simplified Technical English.** Every page of the manual follows the ASD-STE100 writing rules: approved words, short sentences, instructions in the imperative, one topic per paragraph. A review against the code also corrected several statements, for example that `teeup update <capability>` runs a capability's update script instead of the package upgrade, and that macOS defaults also restart SystemUIServer.
- **Homebrew or mise.** The Runtimes page explains which tools teeup installs with mise (language runtimes and the AI CLIs) and which with Homebrew or MacPorts (everything else).

### Fixed
- **Existing command checks.** Package installs and doctor now accept a command already on `PATH` only when its version probe exits successfully before a short timeout. Broken mise shims are reported with the repair command instead of standing in for a Homebrew or MacPorts package.
- **Doctor fix for a missing package behind a broken command.** When a package is missing and a broken command such as a stale mise shim shadows it, doctor's fix installs the package and then clears the broken copy, so the next doctor run passes.
- **GitHub CLI ownership.** The `github` capability now installs `gh` through Homebrew or MacPorts even when another `gh` is on `PATH`. Doctor reports a missing package and warns when mise shadows the package-manager copy; a migration repairs existing installations without changing mise configuration.

### Development
- **STE check.** `tests/docs.sh` fails when a manual sentence has more than 25 words or a paragraph has more than six sentences. A code span counts as one word.
- **Homebrew-or-mise rule for contributors.** CONTRIBUTING step 6 gives the same rule to capability authors and documents `package_commands`.

## [0.2.0-beta] - 2026-09-30

`teeup update` now upgrades only what teeup installed, leaving other Homebrew packages and casks under your control.

### Added
- **Identity routing.** Machine files can set `TEEUP_PERSONAL_SSH_HOST`, `TEEUP_WORK_SSH_HOST`, and `TEEUP_PERSONAL_GH_ACCOUNT`, so each identity can use its own SSH Host block and GitHub account.
- **Lazy terminals.** Ghostty, Alacritty, and iTerm2 are available as lazy capabilities. teeup installs them on first use but does not manage their themes or fonts.
- **Manual coverage.** The manual now has a complete AeroSpace page, a Starship overview, a Lazygit guide, and a reference for every shell alias teeup defines.
- **Custom Emacs themes.** The manual shows how an existing Emacs configuration can load teeup's theme and font and follow later changes.

### Changed
- **Scoped updates.** `teeup update` names the Homebrew formulae, casks, or MacPorts ports used by installed teeup capabilities instead of upgrading everything managed by the package manager. A package counts even if you installed it before teeup; failed upgrades remain warnings so the rest of the update can continue.
- **Fewer apps at bootstrap.** Zed, Obsidian, and Firefox Developer Edition are now lazy capabilities that install when launched or first used. Emacs is the only daily capability.
- **Existing applications.** If every app supplied by a Homebrew cask is already installed in `/Applications` or `~/Applications`, teeup uses it instead of asking Homebrew to install the cask, and `teeup doctor` accepts it.
- **macOS guard.** Mutating `teeup` commands now refuse to run outside macOS. `version`, `help`, `list`, `has`, `commands`, and `teeup dev` remain available.
- **Safer bootstrap prompts.** Bootstrap no longer refreshes sudo in the background, and rejected wizard answers are not shown again as defaults or repeated in email validation errors.
- **Safer uninstall choice.** Before the package question, `teeup uninstall` warns that its list comes from capability metadata and can include software you installed yourself.
- **Updated manual and logo.** The manual now leads uninstall instructions with its three questions, explains prompt problems and their fixes, and uses the current “Your Mac, ready to code.” logo.

### Fixed
- **GitHub upload safety.** `teeup configure github` checks a key through that identity's configured SSH alias and refuses the upload when the key belongs to another account or ownership cannot be verified. It also handles a named personal GitHub account without leaving `gh` switched to it.
- **User-owned SSH config.** When an SSH Host block is missing from a config teeup does not own, `teeup doctor` prints the block to add instead of suggesting a reset.
- **CA bundle checks.** A successful unchanged rebuild now records when it checked the keychains, and `teeup doctor` compares certificate content when a keychain is newer. Device-management software can rewrite a keychain without causing a false stale-bundle report.
- **Prompt cancellation.** Ctrl-C in a gum prompt now stops the run with status 130 instead of being treated as an empty or negative answer.
- **WezTerm appearance.** New workspace windows ask macOS for the current appearance before choosing a palette, so dark mode no longer opens with the light theme.
- **Shell key bindings.** zsh now uses Emacs key bindings even when `$EDITOR` or `$VISUAL` contains `vi`; `bindkey -v` in `~/.config/zsh/local.zsh` still overrides it.
- **Starship stash status.** The stash symbol is escaped correctly, and a migration repairs teeup's original config while preserving edited values.

### Development
- Tests now run inside a throwaway [shellenv](https://github.com/systemhalted/shellenv) home, and `tests/bash32.sh` runs them under macOS's bash 3.2. CI also covers macOS 26 on Apple silicon, and the shell suites avoid `grep -q` pipelines that could fail with SIGPIPE.
- Contributor guidance now requires sandboxed test entry points and forbids running teeup against a real home or changing global git settings.

## [0.1.0-beta] - 2026-09-28

teeup.sh has been rebuilt from scratch as a macOS-only, Omarchy-style distribution that replaces the old installer. See the [manual](https://teeup.systemhalted.in) and [CONTRIBUTING.md](CONTRIBUTING.md) to learn how to use it or how it works.

### Added
- **Company certificates.** Builds a certificate bundle from your macOS System keychain so command-line tools trust a network proxy that re-signs HTTPS.
- **`bootstrap` and the wizard.** A setup script that asks for your name, email, package manager, theme, whether to install the daily set, and the Emacs flavor, and handles the first installation. Run it with `./bootstrap`.
- **Tiers.** Capabilities are organized into core, daily, and lazy tiers.
- **Homebrew or MacPorts.** You can choose your package manager during bootstrap, and teeup will use it to install native packages.
- **Machine files.** Write environment variables and overrides in `~/.config/teeup/machines/<hostname>.conf` or the checkout's `machines/<hostname>.conf`.
- **`teeup install`, `configure`, and `remove`.** Add or take away individual capabilities like `colima` or `obsidian` at any time, or re-run a configuration to apply changes.
- **`teeup update` and `reset`.** Pull the checkout, upgrade packages and mise, run migrations, and configure the core and daily tiers with `update`. Put a capability's shipped configuration back with `reset`.
- **`teeup doctor`, `status`, and `list`.** Check your system health, see your active configuration, and list the capabilities available on your machine.
- **`teeup menu` and `config`.** Open a keyboard-driven list in the terminal to run teeup commands with `menu`, and get, set or edit the answers file with `config`.
- **`teeup theme` and `launch`.** Change your system's colorscheme, and launch GUI applications from the terminal.
- **`teeup secret` and `dev`.** Store and read secrets in the macOS Keychain with `secret`, and run the local development toolkit with `dev`.
- **zsh and Starship.** The default shell environment is now zsh configured with the Starship prompt.
- **git and ssh identity.** Version control with your identity, and an ed25519 SSH key. teeup asks once before uploading the key to GitHub, and commit signing follows your answer. It never deletes an SSH key.
- **WezTerm.** A terminal emulator with multiplexing built in.
- **Emacs.** A daemonized setup with a starter config, plus Doom and Spacemacs flavors. If Homebrew's terminal-only emacs formula is installed, teeup offers to swap it for the Emacs app.
- **Zed, Neovim, VS Code and Cursor.** Text editors and IDEs.
- **Firefox Developer Edition and Obsidian.** Applications for browsing and note-taking.
- **AeroSpace and tmux.** Tiling window management for macOS and terminal multiplexing.
- **Colima, Ollama and Herdr.** Virtualization for Docker, local LLMs, and the agent multiplexer that lives in your terminal.
- **mise runtimes.** Python, Node, Java, Ruby, Rust and Go are managed by mise through `teeup install dev-env <lang>`.
- **AI command-line tools.** Claude Code, Codex, Gemini CLI, GitHub Copilot CLI, and OpenCode are available as lazy capabilities.
- **Themes.** Choose between `catppuccin`, `tokyo-night`, `gruvbox`, and `everforest` in both light and dark variants.
- **Terminal.app and Doom theming.** Your theme choice applies to new Terminal.app windows and Doom Emacs.
- **`theme set --reload`.** Re-render the current theme.
- **Fonts.** A selection of developer fonts for your terminal and editor.
- **`teeup migrate legacy`.** Retire the old teeup and chezmoi wiring on this Mac.
- **`teeup uninstall`.** Take teeup off a Mac. It asks what to remove: teeup itself, the packages and apps it installed, and its git and ssh config.
- **Agent skill.** An agent skill for Claude Code, Codex, and Gemini CLI to understand and interact with the teeup ecosystem.

### Changed
- **macOS only.** The installer no longer supports Linux; the old Linux paths have been removed.
- **One `teeup` command.** Flags are gone; you now interact with your system through a single CLI with subcommands.
- **Shipped configs are copied once.** Configuration files are placed in your `~/.config` or home directory once and are then yours to edit.
- **mise replaces other managers.** Runtimes come through mise instead of pyenv, rbenv, or SDKMAN.
- **zsh and Starship replace Oh My Zsh and Powerlevel10k.** teeup ships its own layered zsh configuration instead of a framework.
See [docs/legacy-parity.md](docs/legacy-parity.md) for the full mapping of legacy features to the new architecture.

### Removed
- **The old installer.** The entire legacy installation script has been deleted.
- **Linux support.** The legacy installer's Linux paths are gone; on Linux, keep using a chezmoi-managed dotfiles repository.

---

## Before the redesign (the legacy installer, removed in 0.1.0-beta)

### [Unreleased]

#### Added
- **chezmoi and GNU Stow overlays.** `--dotfiles` now recognises a chezmoi source
  directory (`dot_*`, `.chezmoi.toml.tmpl`) or a Stow package tree and hands
  `$HOME` to that tool (`chezmoi init --source DIR --apply`, `stow -d DIR -t ~`)
  after installing it if needed. teeup writes nothing into rc files a manager
  owns, so `chezmoi diff` stays clean after a teeup run. The flat layout and the
  managed-block fallback are unchanged. `--dotfiles-manager` (or
  `DOTFILES_MANAGER`) forces a choice; `STOW_PACKAGES` and `CHEZMOI_INIT_ARGS`
  tune the hand-off. The wizard shows the detected manager.
- **pacman support for Arch and derivatives (including Omarchy).**
  `PACKAGE_MANAGER=auto` now resolves to `pacman` from `ID=arch` in
  `/etc/os-release`, or falls back to it when the binary is present;
  `PACKAGE_MANAGER=pacman` selects it explicitly, and the wizard offers it as a
  fourth Linux choice. Debian and Fedora `-dev`/`-devel` package names are
  mapped onto Arch's undecorated libraries, and the Ruby and pyenv build-dep
  lists gained Arch arms.

  Two Arch-specific behaviours are worth knowing: database refreshes run
  `pacman -Syu` rather than a bare `-Sy`, because refreshing without upgrading
  and then installing creates an unsupported partial-upgrade state — so this
  step upgrades the system, unlike `apt-get update`. And packages outside the
  official repositories fall back to an AUR helper (`yay` or `paru`) when one is
  installed, warning and skipping rather than failing when none is.

#### Changed
- **Unified shared shell file → `~/.teeup.common`.** The overlapping
  `shellrc.common` (aliases) and `teeupshrc` (tool init) are merged into a single
  cross-shell file, `teeup.common`, in **both** delivery modes — the dotfiles
  template and the managed-fallback (no-payload) generator. The neutral template's
  per-shell rc files now source `~/.teeup.common`.
- **Prompt tools are opt-in.** Powerlevel10k (zsh) and Starship (bash) are no
  longer installed by default. The default is the shell's plain prompt.
- **Leaner neutral template.** `gitconfig`, `gitconfig.local.example`, and
  `tmux.conf` are no longer shipped in `templates/dotfiles/`. teeup links these (and
  legacy `shellrc.common`/`teeupshrc`) only if a personal overlay actually provides
  them; shell-specific files are still segregated to the target login shell.

#### Added
- `--prompt none|powerlevel10k|starship` (and the `PROMPT` env var, default `none`)
  to choose a prompt tool explicitly. Surfaced in the wizard as a dedicated
  "Which prompt theme?" step, decoupled from the zsh plain/Oh My Zsh choice.
- **Rust LSP tooling.** The `rust` module now runs `rustup component add
  rust-analyzer clippy rustfmt`, so editors (e.g. Emacs rustic/eglot) get a
  working LSP server out of the box. `rust-analyzer` is not in rustup's default
  profile, so it previously had to be added by hand; clippy/rustfmt are listed
  explicitly to stay correct if the default profile changes. The step is
  idempotent, so existing rustup installs pick the components up on rerun.

#### Migration
- An older `~/.teeupshrc` is migrated automatically: a regular file (managed
  fallback) is moved to `~/.teeup.common` and the source line in your `~/.bashrc`/
  `~/.zshrc` is re-pointed (idempotent on re-runs). Stale teeup-owned **symlinks**
  into your dotfiles dir (`~/.teeupshrc`, `~/.shellrc.common`) are removed — but only
  once your overlay no longer ships that legacy file, so a back-compat link stays put
  while you migrate. A foreign-target symlink or pre-existing `~/.teeup.common` is
  left untouched.
- A sibling `../dotfiles` that has moved to chezmoi previously triggered the
  managed-block fallback and appended a source line to `~/.bashrc`/`~/.zshrc`.
  It is now applied with chezmoi instead. Remove the stale `# Added by teeup.sh -
  teeup.common` block from your rc file if one was written, or let `chezmoi apply`
  overwrite it.

---

### [2.0.0] - 2026-05-30

#### Changed
- **Neutral by default.** A bare `./teeup.sh` now installs a lean `base` profile
  (package manager + login shell + core CLI) instead of the entire stack. Use
  `--all` (or `TEEUP_PROFILE=full`) for the full curated stack. This is a
  behavior change for no-argument runs.

#### Added
- `--profile base|full` and `--all` to choose the default module set.
- `--except a,b` to subtract modules (e.g. `--all --except apps,docker`).
- `--init-dotfiles [DIR]` to generate a neutral starter dotfiles repo you own
  (from `templates/dotfiles/`), then symlink it.
- `--dotfiles PATH|URL` to use an existing dotfiles directory or clone a git repo
  as your overlay.
- Wizard: a **Minimal (base)** setup preset (now the default) and a Dotfiles step
  that auto-detects a sibling `dotfiles`, generates a starter, or uses none.

#### Notes
- Dotfiles are now modeled as a neutral base (owned by teeup) plus a personal
  overlay you bring — teeup no longer ships one person's config as the default
  payload. The generated starter omits editor/mergetool lock-in and personal
  aliases.

---

### [1.0.0] - 2026-02-18

#### Added

#### Core Features
- **Interactive Wizard Mode** - User-friendly step-by-step setup experience
- **Dry-Run Mode** - Preview all commands without making changes
  - Preview installations before execution
  - Test script behavior safely
  - Display all commands that would run
  - No modifications to system
- **Input Validation** - Comprehensive validation for all user inputs
  - Version format validation (Python versions)
  - Numeric range validation with sensible limits
  - Menu choice validation with retry loops
  - Clear error messages for invalid inputs
- **Module System** - Install only what you need with `--only` flag
- **UV Support** - Modern Python package manager (10-100x faster than pip)
- **Bruno Integration** - Open-source Postman alternative
- **Comprehensive Testing** - automated test suite (`./tests/run_tests.sh`)

#### Modules
- **Homebrew** - Package manager with auto-detection for Apple Silicon
- **Oh My Zsh** - Shell framework with Powerlevel10k theme
  - zsh-autosuggestions plugin
  - zsh-syntax-highlighting plugin
- **CLI Tools** - Essential utilities (git, jq, ripgrep, fd, etc.)
- **Python Environment**
  - UV (default) - Modern all-in-one Python manager
  - pyenv + poetry (legacy option)
  - Tool installation (ruff, black, httpie)
- **Java Environment**
  - SDKMAN! installer
  - Configurable JDK versions (Temurin 21/17/11)
  - Maven and Gradle support
- **Ruby Environment** - rbenv with RubyGems and Bundler
- **Rust Environment** - rustup toolchain (`rustc`, `cargo`)
- **Emacs** - Text editor with minimal starter config
- **Docker** - Colima VM + Docker CLI
  - Configurable resources (CPU, memory, disk)
- **Apps** - GUI applications
  - Bruno (API client)
  - Obsidian (note-taking)

#### Documentation
- Comprehensive README with usage examples
- Git aliases reference (150+ aliases)
- Migration guide (pyenv → UV)
- Module documentation
- Testing documentation
- Bruno usage guide
- Contributing guidelines

#### Testing
- Test framework with test_helper.sh
- 18 tests for teeup.sh (including dry-run mode)
- 23 tests for teeup-wizard.sh (including validation and dry-run)
- Syntax validation
- Compatibility checks
- Feature verification

#### Configuration
- Environment variable overrides
- Feature toggles for all modules
- Version customization
- Dotfile management
- macOS defaults tuning (optional)

#### Features

#### Wizard Mode
- Welcome screen with overview
- Setup type selection (Full/Custom/Migration)
- Module toggle interface
- Python configuration (UV vs pyenv)
- Java version selection
- Docker/Colima resource configuration
- Apps selection
- Summary and confirmation
- Completion screen with next steps

#### Script Features
- **Idempotent** - Safe to run multiple times
- **Dry-Run Mode** - Preview commands without execution (--dry-run flag)
- **Apple Silicon Support** - Automatic detection and Rosetta 2 installation
- **Partial Execution** - Install specific modules only
- **Migration Tool** - Easy pyenv to UV migration
- **Smart Defaults** - Sensible defaults with override options
- **Progress Indicators** - Clear feedback with emojis
- **Error Handling** - Graceful error handling and warnings
- **Summary Report** - Installation summary at completion

#### Technical Details

#### Compatibility
- macOS 12+ (Monterey, Ventura, Sonoma)
- Apple Silicon (M1, M2, M3) and Intel
- Bash 3.2+ (macOS default shell)

#### Code Quality
- Strict mode enabled (`set -euo pipefail`)
- Bash 3.2 compatible (no Bash 4 syntax)
- Safe array expansion patterns
- Proper error handling
- Comprehensive logging
- Security best practices

#### Installation

```bash
# Clone repository
git clone <repository-url>
cd teeup.sh

# Make executable
chmod +x teeup.sh teeup-wizard.sh

# Run wizard
./teeup-wizard.sh

# Or run directly
./teeup.sh

# Or partial installation
./teeup.sh --only python,java
```

#### Migration

For users migrating from pyenv to UV:

```bash
./teeup.sh --migrate-to-uv
```

#### Testing

```bash
# Run all tests
./tests/run_tests.sh
```

---

### [Unreleased]

#### Added
- **Linux support** — first-class Ubuntu (APT) and Fedora (DNF); `PACKAGE_MANAGER=auto` resolves by platform
- **MacPorts support** on older macOS (≤ 12); Homebrew on macOS 13+
- **bash support** — Starship prompt + bash-completion, with tool init in a shared POSIX `~/.teeupshrc`
  - `TARGET_SHELL` (auto/bash/zsh) detection and override
  - Segregated bash/zsh deployments — only the target shell's dotfiles/rc are configured
  - `shell` and `bash` module aliases (`zsh`/`ohmyzsh` force zsh)
- **Ruby via rbenv** + RubyGems and Bundler
- **Rust via rustup** (`rustc`, `cargo`)
- Linux: adds the invoking user to the `docker` group (sudo-free `docker` after re-login)

#### Changed
- Platform, package-manager, and shell logic extracted into `lib/platform.sh`, `lib/package_manager.sh`, `lib/shell.sh`
- Tool initialization (uv, cargo, SDKMAN, rbenv, pyenv) consolidated into `~/.teeupshrc`

#### Planned Features
- Progress bars for long operations
- Checksum verification for downloads
- Parallel module installation

---

### Version History

#### [1.0.0] - 2026-02-18
- Initial release with full feature set
- Comprehensive automated test suite
- Interactive wizard mode
- UV and Bruno integration
- Dry-run mode
- Input validation

---

### Notes

- This is the first stable release
- All features are production-ready
- Code reviewed and approved (Grade: A+)
- No known critical issues
---

### Acknowledgments

- Oh My Zsh community
- Homebrew maintainers
- UV (Astral) team
- Bruno developers
- SDKMAN! project
- All contributors

---

**Legend:**
- `Added` - New features
- `Changed` - Changes in existing functionality
- `Deprecated` - Soon-to-be removed features
- `Removed` - Removed features
- `Fixed` - Bug fixes
- `Security` - Security fixes

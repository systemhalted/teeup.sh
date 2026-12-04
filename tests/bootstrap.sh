#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/helper.sh"

BOOT="$TEEUP_PATH/bootstrap"

# Answers piped to the plain-read prompts, one per prompt. The package manager
# is asked first and on its own, before step 2 installs one; the rest is the
# wizard in step 4:
# package manager choice, name, email, theme choice, daily confirm, Emacs
# flavor. Work is never asked (it is per-machine, not a question; see
# machines/*.conf). "1" is the detected backend (Homebrew on the mocked
# modern Mac), "2" the other one; for the theme choice, "1" is the first
# theme themes/ ships, i.e. catppuccin. The flavor question is asked only
# after a "y" to the daily set, and the plain-read fallback takes an empty
# answer (end of input here) as the first option, starter, so inputs that
# stop after the daily confirm still work.
WIZARD_INPUT=$'1\nAda Lovelace\nada@example.com\n1\ny\n'

setup() {
  setup_test_env
  mock_macos_base
  mock_command softwareupdate 0 ""
  mock_command_script brew <<'EOF2'
case "$1" in list) exit 1 ;; *) exit 0 ;; esac
EOF2
  # /usr/bin/security is macOS-only. The admin trust query has a healthy
  # empty-domain answer; every unrelated Keychain lookup keeps security's
  # "no such item" status.
  mock_command_script security <<'EOF2'
case "$1 $2" in
  "dump-trust-settings -d") echo "Number of trusted certs = 0"; exit 0 ;;
  *) exit 44 ;;
esac
EOF2
  # zsh capability: the login-shell probe, the change itself, and the
  # appearance read the shell layer performs (never reached from bootstrap,
  # mocked so a stray call cannot touch the host).
  mock_command dscl 0 "UserShell: /bin/zsh"
  mock_command chsh 0 ""
  mock_command defaults 1 ""
  # aerospace/configure probes /Applications outside run_cmd; point it at an
  # empty tree so the walk is the same on a developer's Mac and on CI.
  export TEEUP_APPS_DIR="$TEST_HOME/Applications"
  # ssh capability: never let a real keygen or agent call escape a test run.
  mock_command ssh-keygen 0 ""
  mock_command ssh-add 0 ""
  # github capability: signed out, with an empty key list. These two calls are
  # reads, so they are not covered by DRY_RUN and would otherwise hit the real
  # gh session and the GitHub API. Shaped like the github suite's mock (a
  # "Token scopes:" line on a successful auth status, and the real five-column
  # non-TTY `ssh-key list` format TITLE/KEY/ADDED/ID/TYPE) even though this
  # fresh-machine walk never reaches the signed-in branch, so the two mocks do
  # not drift apart.
  mock_command_script gh <<'EOF2'
host=""
prev=""
for a in "$@"; do
  [ "$prev" = "-h" ] && host="$a"
  prev="$a"
done
case "$1 ${2:-}" in
  "auth status")
    session_file="$HOME/gh-session"
    [ -z "$host" ] || [ "$host" = "github.com" ] || session_file="$HOME/gh-session-$host"
    [ -f "$session_file" ] || exit 1
    echo "${host:-github.com}"
    echo "  Token scopes: $(cat "$session_file")"
    ;;
  "ssh-key list") cat "$HOME/gh-keys" 2>/dev/null || true ;;
  *) : ;;
esac
exit 0
EOF2
  # mise capability: `mise ls --global` is a read, so DRY_RUN does not cover
  # it, and mock_mise_tools answers it with nothing, the fresh-machine
  # answer. The same mock installs and links the pinned user tools.
  mock_mise_tools
  # emacs and emacsclient are in the list below because a fresh Mac has
  # neither and a Linux developer machine may have both in /usr/bin: with them
  # hidden, emacs configure skips the daemon agent and never reaches launchctl.
  export TEEUP_TEST_MISSING="brew gum jq starship rg fd fzf bat eza zoxide yq btop tldr dust gpg delta git-lfs lazygit emacs emacsclient"
  export TEEUP_NO_GUM=1
  export DRY_RUN=true
}

test_refuses_non_macos() {
  setup
  mock_command uname 0 "Linux"
  local rc=0 out
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")" || rc=$?
  assert_equals "1" "$rc" || return 1
  assert_contains "$out" "teeup targets macOS only" || return 1
  cleanup_test_env
}

test_refuses_root() {
  setup
  mock_command id 0 "0"
  local rc=0 out
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")" || rc=$?
  assert_equals "1" "$rc" || return 1
  assert_contains "$out" "not root" || return 1
  cleanup_test_env
}

test_refuses_an_unwritable_config_parent() {
  setup
  local bad="$TEST_HOME/locked-config"
  mkdir -p "$bad"
  chmod 555 "$bad"
  export XDG_CONFIG_HOME="$bad"
  local rc=0 out
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")" || rc=$?
  chmod u+w "$bad"
  assert_equals "1" "$rc" || return 1
  assert_contains "$out" "teeup cannot write to the folders it needs" || return 1
  assert_contains "$out" "$bad is not writable" || return 1
  assert_contains "$out" "ls -lde -- $bad" || return 1
  assert_contains "$out" "chmod u+wx -- $bad" || return 1
  assert_not_contains "$out" "Starting:" "bootstrap must stop before running any capability" || return 1
  [[ ! -e "$bad/teeup" ]] || { echo "bootstrap wrote into the locked config dir"; return 1; }
  cleanup_test_env
}

# -w alone cannot tell a real ACL refusal from a plain unwritable directory
# (both pass access(2) differently), so writable_dirs_check also does a real
# mkdir-and-remove; this run is not a dry run (DRY_RUN=false, no --dry-run),
# so that probe actually runs, and mktemp is mocked to fail it everywhere, as
# a sandbox has no way to set up a real macOS ACL.
test_an_acl_denied_directory_stops_bootstrap_before_the_wizard() {
  setup
  export DRY_RUN=false
  # An existing, writable config dir distinct from $HOME, so its own probe
  # failure reads as "refuses new folders", not the home-folder wording that
  # a missing (ancestor-walked-to-$HOME) directory would get.
  mkdir -p "$TEST_HOME/writable-config"
  export XDG_CONFIG_HOME="$TEST_HOME/writable-config"
  mock_command_script mktemp <<'EOF2'
echo "mktemp: mkdtemp failed: Operation not permitted" >&2
exit 1
EOF2
  local rc=0 out
  out="$("$BOOT" 2>&1 <<<"$WIZARD_INPUT")" || rc=$?
  assert_equals "1" "$rc" || return 1
  assert_contains "$out" "teeup cannot write to the folders it needs" || return 1
  assert_contains "$out" "$XDG_CONFIG_HOME refuses new folders" || return 1
  assert_contains "$out" "Operation not permitted" || return 1
  assert_contains "$out" "ls -lde -- $XDG_CONFIG_HOME to see its permissions and ACLs" || return 1
  assert_not_contains "$out" "Starting:" "bootstrap must stop before running any capability" || return 1
  cleanup_test_env
}

# Round 4, item 2: writable_dirs_check also checks the log directory, and
# bootstrap's preflight runs after TEEUP_LOG_FILE is set but before
# anything appends to it (run_logged, the first thing that does, is not
# reached until a capability runs), so an unwritable log directory is
# this die, never a bare mkdir error out of run_logged later.
test_an_unwritable_log_dir_stops_bootstrap_with_the_preflight_message() {
  setup
  local log_dir="$TEST_HOME/.local/state/teeup/logs"
  mkdir -p "$log_dir"
  chmod 555 "$log_dir"
  local rc=0 out
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")" || rc=$?
  chmod u+w "$log_dir"
  assert_equals "1" "$rc" || return 1
  assert_contains "$out" "teeup cannot write to the folders it needs" || return 1
  assert_contains "$out" "$log_dir is not writable" || return 1
  assert_not_contains "$out" "mkdir:" "bootstrap must not leak a bare mkdir error" || return 1
  assert_not_contains "$out" "Starting:" "bootstrap must stop before running any capability" || return 1
  cleanup_test_env
}

test_unknown_flag_exits_2() {
  setup
  local rc=0
  "$BOOT" --frobnicate >/dev/null 2>&1 || rc=$?
  assert_equals "2" "$rc" || return 1
  cleanup_test_env
}

test_dry_run_walks_core_tier_in_order() {
  setup
  local out
  out="$("$BOOT" --dry-run <<<"$WIZARD_INPUT")"
  local x p r d
  x="$(printf '%s\n' "$out" | grep -n 'Completed: xcode-clt install' | head -1 | cut -d: -f1)"
  p="$(printf '%s\n' "$out" | grep -n 'Completed: package-manager install' | head -1 | cut -d: -f1)"
  r="$(printf '%s\n' "$out" | grep -n 'Completed: teeup-runtime configure' | head -1 | cut -d: -f1)"
  d="$(printf '%s\n' "$out" | grep -n 'Completed: dev-dirs configure' | head -1 | cut -d: -f1)"
  [[ -n "$x" && -n "$p" && -n "$r" && -n "$d" ]] || { echo "a core step did not complete:"; printf '%s\n' "$out"; return 1; }
  [[ "$x" -lt "$p" && "$p" -lt "$r" && "$r" -lt "$d" ]] || { echo "core tier ran out of order"; return 1; }
  assert_contains "$out" "Homebrew/install/HEAD/install.sh" || return 1
  assert_contains "$out" "Would set TEEUP_NAME" || return 1
  assert_contains "$out" "Would set TEEUP_THEME" || return 1
  assert_contains "$out" "Would record state: done/bootstrap" || return 1
  assert_contains "$out" "Bootstrap finished" || return 1
  cleanup_test_env
}

test_the_theme_is_rendered_once() {
  setup
  # theme is the last core capability; step 7 must not render it a second
  # time (every template, every theme-apply hook, starship.toml again).
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")"
  assert_equals "1" "$(printf '%s\n' "$out" | grep -c 'Completed: theme configure')" || return 1
  assert_equals "1" "$(printf '%s\n' "$out" | grep -c 'Would swap')" || return 1
  assert_contains "$out" "Would record state: done/bootstrap" || return 1
  cleanup_test_env
}

test_choosing_macports_runs_the_macports_path() {
  setup
  # MacPorts is never auto-installed, so the choice only reaches its path when
  # `port` is already there; a modern Mac detects Homebrew, so option 2 is
  # MacPorts. Before this question moved ahead of step 2, the answer arrived
  # after Homebrew had already been installed and recorded.
  mock_command port 0 ""
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<$'2\nAda Lovelace\nada@example.com\n1\ny\n')"
  assert_contains "$out" "Would execute: sudo port selfupdate" || return 1
  assert_not_contains "$out" "Homebrew/install/HEAD/install.sh" || return 1
  assert_contains "$out" "Would set TEEUP_PACKAGE_MANAGER" || return 1
  cleanup_test_env
}

test_the_package_manager_is_asked_before_it_is_installed() {
  setup
  local out pm_line install_line
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")"
  # ui_choose's plain fallback prints the prompt on a line of its own, which
  # is what -x matches; the capability's "Package manager already recorded"
  # log lines are not the question.
  pm_line="$(printf '%s\n' "$out" | grep -nx 'Package manager' | head -1 | cut -d: -f1)"
  install_line="$(printf '%s\n' "$out" | grep -n 'Starting: package-manager install' | head -1 | cut -d: -f1)"
  [[ -n "$pm_line" && -n "$install_line" ]] ||
    { echo "expected both the question and the install:"; printf '%s\n' "$out"; return 1; }
  [[ "$pm_line" -lt "$install_line" ]] || { echo "the package manager was asked after it was installed"; return 1; }
  # And it is asked exactly once: the wizard no longer repeats the question.
  assert_equals "1" "$(printf '%s\n' "$out" | grep -cx 'Package manager')" || return 1
  # The choice is recorded before the capability that installs it runs, so the
  # capability agrees with it instead of recording a backend of its own.
  assert_contains "$out" "Package manager already recorded: homebrew" || return 1
  cleanup_test_env
}

test_ca_bundle_refreshes_before_package_manager_work() {
  setup
  export DRY_RUN=false
  export TEEUP_PLUTIL="$MOCK_BIN/plutil"
  export TEEUP_SYSTEM_ROOT_KEYCHAIN="$TEST_HOME/SystemRootCertificates.keychain"
  export TEEUP_SYSTEM_KEYCHAIN="$TEST_HOME/System.keychain"
  touch "$TEEUP_SYSTEM_ROOT_KEYCHAIN" "$TEEUP_SYSTEM_KEYCHAIN"
  mock_command_script security <<'EOF2'
case "$1" in
  dump-trust-settings) echo "Number of trusted certs = 1"; echo "Cert 0: Company Root" ;;
  trust-settings-export)
    printf '%s\n' '<plist><dict><key>trustList</key><dict>' \
      '<key>AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA</key><dict></dict>' \
      '</dict></dict></plist>' > "$3"
    ;;
  find-certificate)
    case "$*" in
      *SystemRootCertificates.keychain*)
        printf '%s\n' '-----BEGIN CERTIFICATE-----' 'SYSTEM_ROOT' '-----END CERTIFICATE-----' ;;
      *System.keychain*)
        printf '%s\n' 'SHA-1 hash: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' \
          '-----BEGIN CERTIFICATE-----' 'COMPANY_ROOT' '-----END CERTIFICATE-----' ;;
    esac
    ;;
  *) exit 44 ;;
esac
EOF2
  mock_command_script plutil <<'EOF2'
cp "$5" "$4"
EOF2
  # This real-run integration keeps every package command inside the mock.
  export TEEUP_TEST_MISSING="gum jq starship rg fd fzf bat eza zoxide yq btop tldr dust gpg delta git-lfs lazygit emacs emacsclient"
  : > "$MOCK_LOG"

  "$BOOT" --skip-daily <<<$'1\nAda Lovelace\nada@example.com\n1\nn\n' >/dev/null 2>&1

  local export_line package_line
  export_line="$(grep -n 'security trust-settings-export -d' "$MOCK_LOG" | head -1 | cut -d: -f1)"
  package_line="$(grep -n 'brew update' "$MOCK_LOG" | head -1 | cut -d: -f1)"
  [[ -n "$export_line" && -n "$package_line" ]] || { echo "expected trust export and package-manager work"; cat "$MOCK_LOG"; return 1; }
  [[ "$export_line" -lt "$package_line" ]] || { echo "package-manager work ran before the CA bundle refresh"; return 1; }
  cleanup_test_env
}

test_git_is_reconfigured_after_ssh_makes_the_keys() {
  setup
  local out ssh_start git_done ssh_done
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")"
  ssh_start="$(printf '%s\n' "$out" | grep -n 'Starting: ssh configure' | head -1 | cut -d: -f1)"
  ssh_done="$(printf '%s\n' "$out" | grep -n 'Completed: ssh configure' | head -1 | cut -d: -f1)"
  git_done="$(printf '%s\n' "$out" | grep -n 'Completed: git configure' | tail -1 | cut -d: -f1)"
  [[ -n "$ssh_start" && -n "$ssh_done" && -n "$git_done" ]] ||
    { echo "a step did not complete:"; printf '%s\n' "$out"; return 1; }
  # git runs before ssh in the core list, so its first pass sees no keys and
  # writes commit.gpgsign = false. The last `git configure` must therefore be
  # the one ssh re-runs for itself, nested inside ssh configure.
  [[ "$git_done" -gt "$ssh_start" && "$git_done" -lt "$ssh_done" ]] ||
    { echo "git was not reconfigured inside ssh configure (ssh $ssh_start..$ssh_done, git $git_done)"; return 1; }
  cleanup_test_env
}

test_post_bootstrap_hooks_run_before_the_summary() {
  setup
  mkdir -p "$TEST_HOME/.config/teeup/hooks/post-bootstrap.d"
  printf '#!/usr/bin/env bash\ntouch "$HOME/hook-ran"\n' > "$TEST_HOME/.config/teeup/hooks/post-bootstrap.d/10-mark.sh"
  local out h s
  out="$("$BOOT" --dry-run <<<"$WIZARD_INPUT")"
  assert_contains "$out" "[DRY-RUN] Would run hook: $TEST_HOME/.config/teeup/hooks/post-bootstrap.d/10-mark.sh" || return 1
  h="$(printf '%s\n' "$out" | grep -n 'Would run hook' | head -1 | cut -d: -f1)"
  s="$(printf '%s\n' "$out" | grep -n 'Bootstrap finished' | head -1 | cut -d: -f1)"
  [[ "$h" -lt "$s" ]] || { echo "the hook must come before the summary"; return 1; }
  [[ ! -e "$TEST_HOME/hook-ran" ]] || { echo "a hook ran in dry run"; return 1; }
  cleanup_test_env
}

test_a_fresh_bootstrap_marks_every_migration_without_running_it() {
  setup
  export TEEUP_MIGRATIONS_DIR="$TEST_HOME/migrations"
  mkdir -p "$TEEUP_MIGRATIONS_DIR"
  printf '#!/usr/bin/env bash\ntouch "$HOME/migration-ran"\n' > "$TEEUP_MIGRATIONS_DIR/1780000000.sh"
  cp "$TEEUP_MIGRATIONS_DIR/1780000000.sh" "$TEEUP_MIGRATIONS_DIR/1790000000.sh"
  local out
  out="$("$BOOT" --dry-run <<<"$WIZARD_INPUT")"
  assert_contains "$out" "Would record state: migrations/1780000000.sh" || return 1
  assert_contains "$out" "Would record state: migrations/1790000000.sh" || return 1
  assert_not_contains "$out" "Starting: migration" "bootstrap runs no migration" || return 1
  [[ ! -e "$TEST_HOME/migration-ran" ]] || { echo "a migration ran during bootstrap"; return 1; }
  cleanup_test_env
}

# The spec's Verification gate asks for two real (DRY_RUN=false) bootstraps,
# which needs more of the machine than the dry-run walk above: a package
# manager that remembers what it installed, keys that really appear, a
# defaults database that keeps what was written, and the macOS-only commands
# the capabilities call. Everything still lands inside $TEST_HOME.
mock_a_real_machine() {
  # brew is hidden in setup so the dry-run walk sees a fresh Mac. Here it has
  # to be visible: `have brew` gates pkg_installed and cask_installed, and
  # with it missing every check is false and the second bootstrap reinstalls
  # the lot.
  export TEEUP_TEST_MISSING="gum jq starship rg fd fzf bat eza zoxide yq btop tldr dust gpg delta git-lfs lazygit emacs emacsclient"
  export BREWDB="$TEST_HOME/brewdb"
  mkdir -p "$BREWDB"
  mock_command_script brew <<'EOF2'
case "$1 ${2:-}" in
  "list --formula") [ -f "$BREWDB/f-$3" ] ;;
  "list --cask") [ -f "$BREWDB/c-${3##*/}" ] ;;
  "install --cask")
    # A cask puts its app in place, as a real one does: teeup reinstalls a
    # listed cask whose app is gone.
    shift 2
    for c in "$@"; do
      touch "$BREWDB/c-${c##*/}"
      for f in "$TEEUP_PATH"/capabilities/*/capability; do
        grep -qx "casks=\"$c\"" "$f" || continue
        rest="$(sed -n 's/^apps="\(.*\)"$/\1/p' "$f");"
        while [ -n "$rest" ]; do
          app="${rest%%;*}"; rest="${rest#*;}"
          app="$(printf '%s' "$app" | sed 's/^ *//; s/ *$//')"
          if [ -n "$app" ]; then
            mkdir -p "$HOME/Applications/$app.app/Contents"
            : > "$HOME/Applications/$app.app/Contents/Info.plist"
          fi
        done
      done
    done
    ;;
  "install "*) shift; for p in "$@"; do touch "$BREWDB/f-$p"; done ;;
  *) : ;;
esac
EOF2
  # pkg_backend_prepare looks for brew at the prefix, not on PATH; with it
  # there the Homebrew installer (a curl | bash) never runs. curl fails for
  # the same reason: nothing in a test may reach the network.
  mkdir -p "$TEEUP_PKG_PREFIX/bin"
  cp "$MOCK_BIN/brew" "$TEEUP_PKG_PREFIX/bin/brew"
  mock_command curl 1 ""
  mock_command launchctl 0 ""
  mock_command hidutil 0 ""
  mock_command killall 0 ""
  mock_command open 0 ""
  mock_command osascript 0 ""
  mock_command mas 0 ""
  # ssh-keygen writes the pair it is asked for, so the second run finds it.
  mock_command_script ssh-keygen <<'EOF2'
prev=""
for a in "$@"; do
  [ "$prev" = "-f" ] && { printf 'key\n' > "$a"; printf 'ssh-ed25519 AAAA test\n' > "$a.pub"; }
  prev="$a"
done
exit 0
EOF2
  # A gh that is already signed in with the scopes the github capability wants.
  printf 'admin:public_key\n' > "$TEST_HOME/gh-session"
  # A stateful defaults(1): what configure writes, the next read returns, so
  # the second run finds every preference already set. Same shape as the one
  # in tests/lib/macos.sh, without the write validation that suite needs.
  export DDB="$TEST_HOME/defaults-db"
  mkdir -p "$DDB"
  mock_command_script defaults <<'EOF2'
op="$1"; shift
f="$DDB/$1.$2"
case "$op" in
  read)
    [ -f "$f" ] || exit 1
    t="$(head -1 "$f")"; v="$(tail -n +2 "$f")"
    if [ "$t" = boolean ]; then
      case "$v" in [Tt][Rr][Uu][Ee]|[Yy][Ee][Ss]|1) echo 1 ;; *) echo 0 ;; esac
    else
      printf '%s\n' "$v"
    fi
    ;;
  read-type) [ -f "$f" ] || exit 1; echo "Type is $(head -1 "$f")" ;;
  write)
    case "$3" in
      -bool) t=boolean ;;
      -int) t=integer ;;
      -float) t=float ;;
      -string) t=string ;;
      *) exit 1 ;;
    esac
    printf '%s\n%s\n' "$t" "$4" > "$f"
    ;;
  delete) rm -f "$f" ;;
esac
EOF2
}

# home_state -> every file under $HOME with a checksum of its contents, one
# per line, sorted. The harness's own scratch (the mock log, the marker, the
# bootstrap log) is left out; everything else, including symlink targets, is
# in. Two identical listings mean the second run changed nothing at all.
home_state() {
  ( cd "$TEST_HOME" && find . \( -type f -o -type l \) \
      ! -name 'mock.log' ! -name '.idempotency-marker' \
      ! -path './.local/state/teeup/logs/*' -print0 \
    | LC_ALL=C sort -z \
    | while IFS= read -r -d '' f; do
        if [[ -L "$f" ]]; then printf '%s link:%s\n' "$f" "$(readlink "$f")"
        else printf '%s %s\n' "$f" "$(cksum < "$f")"
        fi
      done )
}

test_a_second_bootstrap_changes_nothing() {
  setup
  mock_a_real_machine
  export DRY_RUN=false
  "$BOOT" <<<"$WIZARD_INPUT" >/dev/null 2>&1 || { echo "the first bootstrap failed"; return 1; }
  local marker="$TEST_HOME/.idempotency-marker"
  : > "$marker"
  local before after out
  before="$(home_state)"
  out="$("$BOOT" </dev/null 2>&1)" || { echo "the second bootstrap failed"; return 1; }
  after="$(home_state)"
  assert_equals "$before" "$after" "the second bootstrap changed a file under \$HOME" || return 1
  # Nothing outside teeup's own state directory may even be rewritten.
  # wezterm.lua is the one exception and it is deliberate: theme-apply touches
  # it so a running WezTerm reloads (its contents are in the comparison above).
  local written
  written="$(find "$TEST_HOME" -newer "$marker" \( -type f -o -type l \) \
    ! -name 'mock.log' ! -name '.idempotency-marker' \
    ! -path "$TEST_HOME/.local/state/teeup/*" \
    ! -path "$TEST_HOME/.config/wezterm/wezterm.lua" 2>/dev/null)"
  assert_equals "" "$written" "the second bootstrap wrote outside the state directory" || return 1
  # And it says so: every step reports what is already there.
  assert_contains "$out" "Homebrew already installed." || return 1
  assert_contains "$out" "Already installed: gum" || return 1
  assert_contains "$out" "Already current: $TEST_HOME/.config/teeup/env" || return 1
  assert_contains "$out" "Already installed: $TEST_HOME/.zshrc" || return 1
  assert_contains "$out" "Already present: $TEST_HOME/Work" || return 1
  assert_contains "$out" "Already signed in to GitHub (" || return 1
  assert_contains "$out" "macOS preferences already set; nothing to restart." || return 1
  assert_not_contains "$out" "Installed jq (Homebrew)" "nothing was installed again" || return 1
  assert_contains "$out" "Already linked: rg (ripgrep $(lock_version ripgrep))" "the pinned tools are already in place" || return 1
  assert_not_contains "$out" "Installed wezterm (cask)" "no cask was installed again" || return 1
  assert_not_contains "$out" "Generating the" "the keys were left alone" || return 1
  assert_not_contains "$out" "One manual step" "the AeroSpace block is printed once" || return 1
  cleanup_test_env
}
test_dry_run_touches_nothing() {
  setup
  "$BOOT" --dry-run <<<"$WIZARD_INPUT" >/dev/null
  [[ ! -e "$TEST_HOME/.config/teeup/answers" ]] || { echo "answers written in dry run"; return 1; }
  [[ ! -e "$TEST_HOME/Work" ]] || { echo "Work created in dry run"; return 1; }
  assert_not_contains "$(cat "$MOCK_LOG")" "sudo" "no sudo in dry run" || return 1
  cleanup_test_env
}

test_existing_answers_skip_wizard() {
  setup
  mkdir -p "$TEST_HOME/.config/teeup"
  printf 'TEEUP_NAME="Ada"\nTEEUP_EMAIL="ada@example.com"\nTEEUP_PACKAGE_MANAGER="homebrew"\nTEEUP_THEME="catppuccin"\nTEEUP_DAILY="yes"\n' > "$TEST_HOME/.config/teeup/answers"
  local out
  out="$("$BOOT" --dry-run </dev/null)"
  assert_contains "$out" "Using existing answers" || return 1
  assert_not_contains "$out" "Your full name" || return 1
  cleanup_test_env
}

test_wizard_runs_when_only_backend_recorded() {
  setup
  mkdir -p "$TEST_HOME/.config/teeup"
  printf 'TEEUP_PACKAGE_MANAGER="homebrew"\n' > "$TEST_HOME/.config/teeup/answers"
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")"
  assert_contains "$out" "Your full name" || return 1
  cleanup_test_env
}

test_ctrl_c_in_gum_stops_the_nested_wizard_prompt() {
  setup
  export TEEUP_TEST_MISSING="jq starship rg fd fzf bat eza zoxide yq btop tldr dust gpg delta git-lfs lazygit emacs emacsclient"
  unset TEEUP_NO_GUM
  mock_command gum 130 ""
  mkdir -p "$TEST_HOME/.config/teeup"
  printf 'TEEUP_PACKAGE_MANAGER="homebrew"\n' > "$TEST_HOME/.config/teeup/answers"
  local rc=0 out
  out="$("$BOOT" --dry-run </dev/null 2>&1)" || rc=$?
  assert_equals 130 "$rc" "Ctrl-C in wizard ui_input must keep status 130" || return 1
  assert_not_contains "$out" "Bootstrap finished" "bootstrap went on after Ctrl-C" || return 1
  cleanup_test_env
}

test_reconfigure_reruns_wizard() {
  setup
  mkdir -p "$TEST_HOME/.config/teeup"
  printf 'TEEUP_NAME="Ada"\n' > "$TEST_HOME/.config/teeup/answers"
  local out
  out="$("$BOOT" --dry-run --reconfigure 2>&1 <<<"$WIZARD_INPUT")"
  assert_contains "$out" "Your full name" || return 1
  cleanup_test_env
}

test_reconfigure_does_not_ask_for_a_pinned_package_manager() {
  setup
  # machines/<hostname>.conf pins the backend. Asking anyway would export the
  # answer into bootstrap's own shell while every capability (which reloads
  # the machine file) ignored it, so pkg_backend_path in bootstrap would add
  # the wrong bin dir and lose the gum the capability had just installed.
  # The question is only reachable with --reconfigure, so that is the probe.
  export TEEUP_MACHINES_DIR="$TEST_HOME/machines"
  mkdir -p "$TEST_HOME/machines" "$TEST_HOME/.config/teeup"
  printf 'TEEUP_PACKAGE_MANAGER="homebrew"\n' > "$TEST_HOME/machines/testmac.conf"
  printf 'TEEUP_NAME="Ada"\n' > "$TEST_HOME/.config/teeup/answers"
  # The wizard input minus the package-manager line: it must not be asked.
  local out
  out="$("$BOOT" --dry-run --reconfigure 2>&1 <<<$'Ada Lovelace\nada@example.com\n1\ny\n')"
  assert_contains "$out" "Package manager is pinned to homebrew by $TEST_HOME/machines/testmac.conf" || return 1
  assert_equals "0" "$(printf '%s\n' "$out" | grep -cx 'Package manager')" || return 1
  assert_not_contains "$out" "Would set TEEUP_PACKAGE_MANAGER" || return 1
  assert_contains "$out" "Homebrew/install/HEAD/install.sh" || return 1
  assert_contains "$out" "Your full name" || return 1
  assert_contains "$out" "Bootstrap finished" || return 1
  unset TEEUP_MACHINES_DIR
  cleanup_test_env
}

test_an_empty_machine_pin_is_still_a_pin() {
  setup
  # `TEEUP_PACKAGE_MANAGER=""` in the machine file pins the backend to
  # detection. A non-emptiness test read it as "not pinned" and asked, and the
  # answer was then exported here and ignored everywhere else.
  export TEEUP_MACHINES_DIR="$TEST_HOME/machines"
  mkdir -p "$TEST_HOME/machines"
  printf 'TEEUP_PACKAGE_MANAGER=""\n' > "$TEST_HOME/machines/testmac.conf"
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<$'Ada Lovelace\nada@example.com\n1\ny\n')"
  assert_contains "$out" "Package manager is pinned to auto-detection by $TEST_HOME/machines/testmac.conf" || return 1
  assert_equals "0" "$(printf '%s\n' "$out" | grep -cx 'Package manager')" || return 1
  # The package-manager capability still records the backend it detected (an
  # answer the machine file keeps overriding to ""); what must not happen is
  # the question, and the prompt-line count above is what proves it.
  assert_contains "$out" "Bootstrap finished" || return 1
  cleanup_test_env
}

test_wizard_does_not_ask_for_a_pinned_theme() {
  setup
  # Whatever the wizard recorded, answers_load would apply the machine file's
  # TEEUP_THEME last, so the question would be answered and then ignored.
  export TEEUP_MACHINES_DIR="$TEST_HOME/machines"
  mkdir -p "$TEST_HOME/machines"
  printf 'TEEUP_THEME="catppuccin"\n' > "$TEST_HOME/machines/testmac.conf"
  # The wizard input minus the theme line.
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<$'1\nAda Lovelace\nada@example.com\ny\n')"
  assert_contains "$out" "Theme is pinned to catppuccin by $TEST_HOME/machines/testmac.conf; not asking." || return 1
  assert_equals "0" "$(printf '%s\n' "$out" | grep -cx 'Theme')" "the theme question was asked" || return 1
  assert_not_contains "$out" "Would set TEEUP_THEME" || return 1
  assert_not_contains "$out" "Skipping the daily tier (TEEUP_DAILY=no)" "the daily answer lined up with its question" || return 1
  assert_contains "$out" "Bootstrap finished" || return 1
  unset TEEUP_MACHINES_DIR
  cleanup_test_env
}

test_the_wizard_offers_every_shipped_theme() {
  setup
  # A user theme with only one mode is not a theme, so it is never offered.
  mkdir -p "$TEST_HOME/.config/teeup/themes/half"
  printf 'mode = "dark"\n' > "$TEST_HOME/.config/teeup/themes/half/dark.toml"
  local expected count last d name i=0 out
  # The wizard offers theme_list's sorted names; ui_choose's plain fallback
  # prints them as "  <n>) <name>" on stderr, which is captured here.
  expected="$(for d in "$TEEUP_PATH"/themes/*/; do basename "$d"; done | sort)"
  # Answer the theme question with the last number, so bootstrap renders the
  # theme listed last rather than the default.
  count="$(printf '%s\n' "$expected" | wc -l | tr -d ' ')"
  last="$(printf '%s\n' "$expected" | tail -n 1)"
  out="$("$BOOT" --dry-run 2>&1 <<<$'1\nAda Lovelace\nada@example.com\n'"$count"$'\ny\n')"
  while IFS= read -r name; do
    i=$((i + 1))
    assert_contains "$out" "  $i) $name" "the wizard offers $name as option $i" || return 1
  done <<<"$expected"
  assert_not_contains "$out" ") half" "a theme with one mode is not offered" || return 1
  assert_contains "$out" "Would set TEEUP_THEME" || return 1
  assert_contains "$out" "and record theme $last" "bootstrap renders the theme chosen by number" || return 1
  cleanup_test_env
}

test_skip_daily_and_daily_no_skip_the_tier() {
  setup
  local out
  out="$("$BOOT" --dry-run --skip-daily <<<"$WIZARD_INPUT")"
  assert_contains "$out" "Skipping the daily tier" || return 1
  cleanup_test_env
}

test_teeup_skip_skips_a_core_capability() {
  setup
  local out
  out="$(TEEUP_SKIP=dev-dirs "$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")"
  assert_contains "$out" "Skipping dev-dirs (TEEUP_SKIP)" || return 1
  assert_not_contains "$out" "Completed: dev-dirs configure" || return 1
  cleanup_test_env
}

test_core_failure_aborts() {
  setup
  mock_command sw_vers 0 "12.7.1"   # MacPorts path, port missing -> package-manager fails
  local rc=0 out
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")" || rc=$?
  assert_equals "1" "$rc" || return 1
  assert_contains "$out" "Core capability package-manager failed" || return 1
  assert_not_contains "$out" "Completed: dev-dirs configure" || return 1
  cleanup_test_env
}

# AeroSpace's own README floor (macOS 13+) is stricter than package-manager's
# MacPorts-vs-Homebrew line (macOS 12 or older). On a macOS 12 machine that
# still answers Homebrew explicitly (bypassing package-manager's own MacPorts
# auto-pick, so this test is isolated to aerospace's own floor), aerospace
# must say so and skip cleanly rather than aborting the run core failures do.
test_aerospace_not_applicable_completes_bootstrap() {
  setup
  mock_command sw_vers 0 "12.7.6"
  # ask_package_manager's "detected" option is macports on this mocked OS
  # (macos_major <= 12), so "2" (the other option) is the explicit Homebrew
  # choice here, not "1" as on the modern Mac WIZARD_INPUT assumes.
  local rc=0 out
  out="$("$BOOT" --dry-run 2>&1 <<<$'2\nAda Lovelace\nada@example.com\n1\ny\n')" || rc=$?
  assert_success "$rc" "an unsupported capability must not abort bootstrap" || return 1
  assert_contains "$out" "AeroSpace requires macOS 13 or newer; this Mac is on macOS 12, so there is nothing to install." || return 1
  assert_contains "$out" "AeroSpace requires macOS 13 or newer; this Mac is on macOS 12, so there is nothing to configure." || return 1
  assert_contains "$out" "Would record state: na/cap-aerospace" || return 1
  assert_not_contains "$out" "Would record state: done/cap-aerospace" || return 1
  assert_contains "$out" "Bootstrap finished" || return 1
  cleanup_test_env
}

test_empty_personal_email_reprompts_and_second_answer_is_recorded() {
  setup
  # F2: the wizard used to accept an empty personal email outright. Now it
  # must re-prompt, and the second (valid) answer is what flows downstream --
  # proved through ssh configure's own dry-run preview of the ssh-keygen
  # command it would run. That is run_cmd's built-in "Would execute" line
  # (a preview, not a claim of completion), so unlike git configure's
  # identity summary it is correctly still visible under DRY_RUN after the
  # F1 sweep fix.
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<$'1\nAda Lovelace\n\nada@example.com\n1\ny\n')"
  assert_contains "$out" "email address is required" || return 1
  assert_contains "$out" "Would execute: ssh-keygen -t ed25519 -C ada@example.com -f $TEST_HOME/.ssh/id_ed25519_personal" || return 1
  assert_contains "$out" "Bootstrap finished" || return 1
  cleanup_test_env
}

test_valid_wizard_answers_pass_validation_on_the_first_try() {
  setup
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")"
  assert_not_contains "$out" "email address is required" || return 1
  assert_not_contains "$out" "does not look like an email address" || return 1
  # Each prompt must fire exactly once: a spurious re-prompt would consume the
  # next line of input meant for a later question and desync the whole wizard.
  assert_equals "1" "$(printf '%s\n' "$out" | grep -c 'Personal email (your git identity')" || return 1
  assert_contains "$out" "Bootstrap finished" || return 1
  cleanup_test_env
}

test_the_retry_limit_dies_with_a_clear_message() {
  setup
  local rc=0 out
  out="$("$BOOT" --dry-run 2>&1 <<<$'1\nAda Lovelace\n\nnotanemail\nstill@bad\n')" || rc=$?
  assert_equals "1" "$rc" || return 1
  assert_contains "$out" "Too many invalid answers" || return 1
  assert_contains "$out" "Personal email" "the message names the question that failed" || return 1
  assert_not_contains "$out" "Bootstrap finished" || return 1
  cleanup_test_env
}

# Sourcing all of bootstrap would run its top-level flow (argument parsing,
# the xcode-clt/package-manager/wizard steps), so only the wizard validator
# functions are extracted and eval'd -- the same functions wizard_ask
# actually calls, not a reimplementation of them. lib/core.sh supplies warn,
# which every validator's failure path calls.
source_wizard_validators() {
  # all.sh, not core.sh alone: _wizard_valid_email is the wizard's contract
  # over email_valid, which lives in lib/answers.sh.
  source "$TEEUP_PATH/lib/all.sh"
  eval "$(sed -n '/^_wizard_valid_name() {/,/^wizard() {/p' "$BOOT" | sed '$d')"
}

# B2: the old wizard wrote TEEUP_WORK_EMAIL into the answers file. The new one
# neither asks for it nor reads it, so a leftover answer would sit there
# forever with no supported way to remove it. Running the wizard clears it.
# Only the wizard's own functions are extracted and eval'd (see
# source_wizard_validators above for why): sourcing all of bootstrap would run
# its whole install flow.
source_wizard() {
  local f body
  source "$TEEUP_PATH/lib/all.sh"
  # wizard_ask's retry limit, normally set at bootstrap's top level.
  # shellcheck disable=SC2034
  WIZARD_MAX_TRIES=3
  for f in wizard_ask _wizard_valid_name _wizard_valid_email wizard; do
    # The extraction lands in a variable before eval sees it: bash 3.2
    # mis-parses `eval "$(sed -n "/^$f() {/..." ...)"` and hands sed a
    # truncated expression.
    body="$(sed -n "/^$f() {/,/^}/p" "$BOOT")"
    eval "$body"
  done
  export TEEUP_NO_GUM=1
}

test_the_wizard_clears_a_stale_work_email() {
  setup
  source_wizard
  mkdir -p "$TEST_HOME/.config/teeup"
  {
    printf 'TEEUP_EMAIL="ada@example.com"\n'
    printf 'TEEUP_NAME="Ada Lovelace"\n'
    printf 'TEEUP_WORK_EMAIL="ada@corp.example"\n'
  } > "$TEST_HOME/.config/teeup/answers"
  answers_load
  local out
  # name, email, theme choice, daily confirm.
  out="$(DRY_RUN=false wizard 2>&1 <<<$'Ada Lovelace\nada@example.com\n1\ny\n')"
  assert_contains "$out" "Removed the old TEEUP_WORK_EMAIL answer" || return 1
  assert_not_contains "$(cat "$TEST_HOME/.config/teeup/answers")" "TEEUP_WORK_EMAIL" || return 1
  assert_contains "$(cat "$TEST_HOME/.config/teeup/answers")" 'TEEUP_EMAIL="ada@example.com"' || return 1
  cleanup_test_env
}

test_the_wizard_says_nothing_about_work_on_a_clean_answers_file() {
  setup
  source_wizard
  mkdir -p "$TEST_HOME/.config/teeup"
  printf 'TEEUP_EMAIL="ada@example.com"\n' > "$TEST_HOME/.config/teeup/answers"
  answers_load
  local out
  out="$(DRY_RUN=false wizard 2>&1 <<<$'Ada Lovelace\nada@example.com\n1\ny\n')"
  assert_not_contains "$out" "TEEUP_WORK_EMAIL" || return 1
  cleanup_test_env
}

# A password typed into the email prompt by mistake must not come back: not
# in the warning, and not as the retry's default ("Personal email [<it>]").
test_the_wizard_never_shows_a_rejected_answer_again() {
  setup
  source_wizard
  mkdir -p "$TEST_HOME/.config/teeup"
  : > "$TEST_HOME/.config/teeup/answers"
  answers_load
  local out
  out="$(DRY_RUN=false wizard 2>&1 <<<$'Ada Lovelace\nhunter2Secret\nada@example.com\n1\ny\n')"
  assert_not_contains "$out" "hunter2" "the wizard showed the rejected answer again" || return 1
  assert_contains "$(cat "$TEST_HOME/.config/teeup/answers")" 'TEEUP_EMAIL="ada@example.com"' || return 1
  cleanup_test_env
}

test_wizard_email_validator_rejects_a_trailing_dot() {
  setup
  source_wizard_validators
  local rc=0 out
  out="$(_wizard_valid_email "ada@example.com." 2>&1)" || rc=$?
  assert_failure "$rc" || return 1
  assert_contains "$out" "ends with a dot" || return 1
  cleanup_test_env
}
test_wizard_email_validator_still_accepts_a_normal_address() {
  setup
  source_wizard_validators
  assert_equals "ada@example.com" "$(_wizard_valid_email "ada@example.com")" || return 1
  cleanup_test_env
}

# Minor review fix: _wizard_valid_name checked a trimmed value for
# emptiness but printed (and so stored) the original, untrimmed candidate.
test_wizard_name_validator_stores_the_trimmed_value() {
  setup
  source_wizard_validators
  assert_equals "Ada Lovelace" "$(_wizard_valid_name "  Ada Lovelace  ")" || return 1
  cleanup_test_env
}
# Issue #82: a piece of a terminal reply that reached the name prompt.
test_wizard_name_validator_rejects_a_terminal_reply() {
  setup
  source_wizard_validators
  local bad rc out
  for bad in '[?2026Ada Lovelace' $'\033[?2026;2$yAda'; do
    rc=0
    out="$(_wizard_valid_name "$bad" 2>&1)" || rc=$?
    assert_failure "$rc" || return 1
    assert_contains "$out" "part of a terminal reply" || return 1
  done
  cleanup_test_env
}

test_dry_run_summary_is_a_preview_not_a_status_suggestion() {
  setup
  # F1: the closing summary used to tell the user to run `teeup status`, which
  # does not exist after a dry run (nothing was installed or linked).
  local out
  out="$("$BOOT" --dry-run <<<"$WIZARD_INPUT")"
  assert_contains "$out" "Bootstrap finished" || return 1
  assert_contains "$out" "This was a dry run: nothing was installed or written." || return 1
  assert_not_contains "$out" "teeup status" || return 1
  cleanup_test_env
}

test_dry_run_answers_take_effect() {
  setup
  local out wizard_no_daily
  wizard_no_daily=$'1\nAda Lovelace\nada@example.com\n1\nn\n'
  out="$("$BOOT" --dry-run <<<"$wizard_no_daily")"
  assert_contains "$out" "Skipping the daily tier (TEEUP_DAILY=no)" || return 1
  cleanup_test_env
}

test_dry_run_walks_the_daily_tier() {
  setup
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")"
  assert_contains "$out" "Completed: emacs install" || return 1
  assert_contains "$out" "Completed: emacs configure" || return 1
  assert_contains "$out" "Would install $TEST_HOME/.config/emacs/init.el" "the default flavor is the starter" || return 1
  cleanup_test_env
}

test_dry_run_walks_the_daily_tier_in_order() {
  setup
  local out e
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")"
  e="$(printf '%s\n' "$out" | grep -n 'Completed: emacs configure' | head -1 | cut -d: -f1)"
  [[ -n "$e" ]] || { echo "a daily capability did not complete:"; printf '%s\n' "$out"; return 1; }
  assert_not_contains "$out" "Starting: zed install" "zed is lazy" || return 1
  assert_not_contains "$out" "Starting: obsidian install" "obsidian is lazy" || return 1
  assert_not_contains "$out" "Starting: firefox-developer-edition install" "firefox is lazy" || return 1
  assert_not_contains "$out" "Starting: chrome install" "chrome is lazy" || return 1
  assert_not_contains "$out" "Starting: neovim install" "neovim is lazy" || return 1
  assert_not_contains "$out" "Starting: vscode install" "vscode is lazy" || return 1
  cleanup_test_env
}

test_wizard_records_the_emacs_flavor() {
  setup
  # Option 2 after "y" is doom (the current answer, starter, is offered first).
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<$'1\nAda Lovelace\nada@example.com\n1\ny\n2\n')"
  assert_contains "$out" "Would set TEEUP_EMACS_FLAVOR" || return 1
  assert_contains "$out" "git clone --depth 1 https://github.com/doomemacs/core $TEST_HOME/.config/emacs" "the answer reached emacs configure in the same run" || return 1
  cleanup_test_env
}

test_wizard_does_not_ask_the_flavor_without_the_daily_tier() {
  setup
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<$'1\nAda Lovelace\nada@example.com\n1\nn\n')"
  assert_equals "0" "$(printf '%s\n' "$out" | grep -c 'Emacs flavor')" "the flavor question was asked" || return 1
  assert_not_contains "$out" "Would set TEEUP_EMACS_FLAVOR" || return 1
  cleanup_test_env
}

test_wizard_does_not_ask_for_a_pinned_flavor() {
  setup
  export TEEUP_MACHINES_DIR="$TEST_HOME/machines"
  mkdir -p "$TEST_HOME/machines"
  printf 'TEEUP_EMACS_FLAVOR="none"\n' > "$TEST_HOME/machines/testmac.conf"
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")"
  assert_contains "$out" "Emacs flavor is pinned to none by $TEST_HOME/machines/testmac.conf; not asking." || return 1
  assert_not_contains "$out" "Would set TEEUP_EMACS_FLAVOR" || return 1
  assert_contains "$out" "TEEUP_EMACS_FLAVOR=none: leaving your Emacs configuration alone." || return 1
  unset TEEUP_MACHINES_DIR
  cleanup_test_env
}

# first_choice <output> <header> -> the first option the plain-read ui_choose
# listed under the first line containing <header>, which is also the answer
# an empty reply takes. The header shares a line with the previous prompt.
first_choice() {
  printf '%s\n' "$1" | awk -v h="$2" '
    found && /^  1\) / { sub(/^  1\) /, ""); print; exit }
    index($0, h) > 0 { found = 1 }'
}

test_wizard_offers_emacsclient_with_the_daily_emacs() {
  setup
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")"
  assert_equals "emacsclient -c" "$(first_choice "$out" "Default editor")" || return 1
  assert_equals "emacsclient -t" "$(first_choice "$out" "Terminal editor")" || return 1
  assert_contains "$out" "Would set TEEUP_EDITOR in" || return 1
  assert_contains "$out" "Would set TEEUP_TERMINAL_EDITOR in" || return 1
  local terminal_choices
  terminal_choices="$(printf '%s\n' "$out" | awk '/Terminal editor/ { f = 1; next } f && /^  [0-9]+\) / { print } f && !/^  [0-9]+\) / { exit }')"
  assert_not_contains "$terminal_choices" "--wait" "the terminal question offers only terminal editors" || return 1
  assert_not_contains "$terminal_choices" "emacsclient -c" || return 1
  cleanup_test_env
}

# MacPorts' emacs port is terminal-only, so emacsclient -c cannot open a
# window there: the default editor is the terminal frame, and -c is not
# offered.
test_wizard_offers_the_terminal_emacs_on_macports() {
  setup
  # Option 2 of the package-manager question is MacPorts (see
  # test_choosing_macports_runs_the_macports_path).
  mock_command port 0 ""
  local out choices
  out="$("$BOOT" --dry-run 2>&1 <<<$'2\nAda Lovelace\nada@example.com\n1\ny\n1\n')"
  assert_equals "emacsclient -t" "$(first_choice "$out" "Default editor")" || return 1
  assert_equals "emacsclient -t" "$(first_choice "$out" "Terminal editor")" || return 1
  choices="$(printf '%s\n' "$out" | awk '/Default editor/ { f = 1; next } f && /^  [0-9]+\) / { print } f && !/^  [0-9]+\) / { exit }')"
  assert_not_contains "$choices" "emacsclient -c" "MacPorts' emacs cannot open a window" || return 1
  cleanup_test_env
}

# The daily set answered yes, but this run will not install Emacs: the
# default must not name an editor that will not exist.
test_wizard_offers_nvim_when_emacs_is_skipped_this_run() {
  setup
  local out
  out="$("$BOOT" --dry-run --skip-daily 2>&1 <<<"$WIZARD_INPUT")"
  assert_equals "nvim" "$(first_choice "$out" "Default editor")" "--skip-daily" || return 1
  assert_equals "nvim" "$(first_choice "$out" "Terminal editor")" "--skip-daily" || return 1
  out="$(TEEUP_SKIP="emacs" "$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")"
  assert_equals "nvim" "$(first_choice "$out" "Default editor")" "TEEUP_SKIP=emacs" || return 1
  assert_equals "nvim" "$(first_choice "$out" "Terminal editor")" "TEEUP_SKIP=emacs" || return 1
  cleanup_test_env
}

# Neovim installs through mise; with either skipped, nvim will not exist (#120).
test_wizard_offers_vim_when_neovim_is_skipped() {
  setup
  local out skip
  for skip in mise neovim; do
    out="$(TEEUP_SKIP="$skip" "$BOOT" --dry-run --skip-daily 2>&1 <<<"$WIZARD_INPUT")"
    assert_equals "vim" "$(first_choice "$out" "Default editor")" "TEEUP_SKIP=$skip" || return 1
    assert_equals "vim" "$(first_choice "$out" "Terminal editor")" "TEEUP_SKIP=$skip" || return 1
  done
  cleanup_test_env
}

test_wizard_offers_nvim_without_the_daily_emacs() {
  setup
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<$'1\nAda Lovelace\nada@example.com\n1\nn\n')"
  assert_equals "nvim" "$(first_choice "$out" "Default editor")" "no daily set" || return 1
  assert_equals "nvim" "$(first_choice "$out" "Terminal editor")" "no daily set" || return 1
  # Option 4 of the flavor question is none: the daily set without Emacs.
  out="$("$BOOT" --dry-run 2>&1 <<<$'1\nAda Lovelace\nada@example.com\n1\ny\n4\n')"
  assert_equals "nvim" "$(first_choice "$out" "Default editor")" "flavor none" || return 1
  assert_equals "nvim" "$(first_choice "$out" "Terminal editor")" "flavor none" || return 1
  cleanup_test_env
}

test_wizard_offers_the_recorded_editor_first_on_a_rerun() {
  setup
  mkdir -p "$TEST_HOME/.config/teeup"
  printf 'TEEUP_EDITOR="hx"\nTEEUP_NAME="Ada"\nTEEUP_TERMINAL_EDITOR="vim"\n' > "$TEST_HOME/.config/teeup/answers"
  local out
  out="$("$BOOT" --dry-run --reconfigure 2>&1 <<<"$WIZARD_INPUT")"
  assert_equals "hx" "$(first_choice "$out" "Default editor")" "a value set by teeup config set" || return 1
  assert_equals "vim" "$(first_choice "$out" "Terminal editor")" || return 1
  cleanup_test_env
}

test_wizard_does_not_ask_for_a_pinned_editor() {
  setup
  export TEEUP_MACHINES_DIR="$TEST_HOME/machines"
  mkdir -p "$TEST_HOME/machines"
  printf 'TEEUP_EDITOR="zed --wait"\nTEEUP_TERMINAL_EDITOR="nvim"\n' > "$TEST_HOME/machines/testmac.conf"
  local out
  out="$("$BOOT" --dry-run 2>&1 <<<"$WIZARD_INPUT")"
  assert_contains "$out" "Default editor is pinned to zed --wait by $TEST_HOME/machines/testmac.conf; not asking." || return 1
  assert_contains "$out" "Terminal editor is pinned to nvim by $TEST_HOME/machines/testmac.conf; not asking." || return 1
  assert_not_contains "$out" "Would set TEEUP_EDITOR in" || return 1
  assert_not_contains "$out" "Would set TEEUP_TERMINAL_EDITOR in" || return 1
  unset TEEUP_MACHINES_DIR
  cleanup_test_env
}

echo "bootstrap"
run_test "refuses non-macOS" test_refuses_non_macos
run_test "refuses root" test_refuses_root
run_test "refuses an unwritable config parent" test_refuses_an_unwritable_config_parent
run_test "an ACL-denied directory stops bootstrap before the wizard" test_an_acl_denied_directory_stops_bootstrap_before_the_wizard
run_test "an unwritable log dir stops bootstrap with the preflight message" test_an_unwritable_log_dir_stops_bootstrap_with_the_preflight_message
run_test "unknown flag exits 2" test_unknown_flag_exits_2
run_test "dry run walks core tier in order" test_dry_run_walks_core_tier_in_order
run_test "the theme is rendered once" test_the_theme_is_rendered_once
run_test "the package manager is asked before it is installed" test_the_package_manager_is_asked_before_it_is_installed
run_test "CA bundle refreshes before package-manager work" test_ca_bundle_refreshes_before_package_manager_work
run_test "choosing macports runs the MacPorts path" test_choosing_macports_runs_the_macports_path
run_test "git is reconfigured after ssh makes the keys" test_git_is_reconfigured_after_ssh_makes_the_keys
run_test "post-bootstrap hooks run before the summary" test_post_bootstrap_hooks_run_before_the_summary
run_test "a fresh bootstrap marks every migration without running it" test_a_fresh_bootstrap_marks_every_migration_without_running_it

test_ctrl_c_in_capability_stops_bootstrap() {
  setup
  export TEEUP_CAPS_DIR="$TEST_HOME/caps"
  cp -r "$TEEUP_PATH/capabilities" "$TEEUP_CAPS_DIR"
  printf '#!/usr/bin/env bash\nexit 130\n' > "$TEEUP_CAPS_DIR/package-manager/install"
  local rc=0 out
  out="$("$BOOT" --dry-run </dev/null 2>&1)" || rc=$?
  assert_not_contains "$out" "Bootstrap finished" "bootstrap went on after capability Ctrl-C" || return 1
  assert_equals 130 "$rc" "Ctrl-C in capability must stop bootstrap with 130" || return 1
  cleanup_test_env
}

# A real (DRY_RUN=false) bootstrap over fixture capabilities: the three that
# bootstrap runs by name, then alpha and beta as the core tier. alpha's
# install runs a command that, like brew, catches SIGINT and exits 1, after
# sending SIGINT to the whole process group, as Ctrl-C in a terminal does.
# alpha's script then carries on by itself; bootstrap must still stop.
test_ctrl_c_during_a_capability_script_stops_bootstrap() {
  setup
  export DRY_RUN=false
  export TEEUP_CAPS_DIR="$TEST_HOME/caps"
  local name
  for name in xcode-clt package-manager teeup-runtime alpha beta; do
    mkdir -p "$TEEUP_CAPS_DIR/$name"
    printf 'summary="Fixture %s"\ngroup=system\ntier=core\nrequires=""\nprovides=""\ninteractive=false\n' "$name" > "$TEEUP_CAPS_DIR/$name/capability"
    printf '#!/usr/bin/env bash\necho "install:%s"\n' "$name" > "$TEEUP_CAPS_DIR/$name/install"
    printf '#!/usr/bin/env bash\necho "configure:%s"\n' "$name" > "$TEEUP_CAPS_DIR/$name/configure"
  done
  cat > "$TEEUP_CAPS_DIR/alpha/install" <<'EOF2'
#!/usr/bin/env bash
echo "install:alpha"
bash -c 'trap "exit 1" INT; kill -INT 0; exit 1' || true
echo "install:alpha carried on"
EOF2
  chmod +x "$TEEUP_CAPS_DIR"/*/install "$TEEUP_CAPS_DIR"/*/configure
  printf 'alpha\nbeta\n' > "$TEEUP_CAPS_DIR/core.list"
  : > "$TEEUP_CAPS_DIR/daily.list"
  mkdir -p "$TEST_HOME/.config/teeup"
  printf 'TEEUP_PACKAGE_MANAGER="homebrew"\nTEEUP_NAME="Ada"\nTEEUP_EMAIL="ada@example.com"\nTEEUP_DAILY="no"\n' > "$TEST_HOME/.config/teeup/answers"
  local rc=0 out
  out="$(run_in_new_group "$BOOT" </dev/null 2>&1)" || rc=$?
  assert_equals 130 "$rc" "Ctrl-C must stop bootstrap with status 130" || return 1
  assert_contains "$out" "Stopped (Ctrl-C)." || return 1
  assert_contains "$out" "install:alpha" || return 1
  assert_not_contains "$out" "configure:alpha" "alpha's configure must not start" || return 1
  assert_not_contains "$out" "install:beta" "the next capability must not start" || return 1
  assert_not_contains "$out" "Bootstrap finished" || return 1
  if (source "$TEEUP_PATH/lib/all.sh"; state_done check cap-alpha); then
    echo "an interrupted capability must not be marked done"
    return 1
  fi
  cleanup_test_env
}
run_test "Ctrl-C during a capability script stops bootstrap" test_ctrl_c_during_a_capability_script_stops_bootstrap
run_test "a second bootstrap changes nothing" test_a_second_bootstrap_changes_nothing
run_test "Ctrl-C in capability stops bootstrap" test_ctrl_c_in_capability_stops_bootstrap
run_test "dry run touches nothing" test_dry_run_touches_nothing
run_test "existing answers skip wizard" test_existing_answers_skip_wizard
run_test "wizard runs when only backend recorded" test_wizard_runs_when_only_backend_recorded
run_test "Ctrl-C in gum stops the nested wizard prompt" test_ctrl_c_in_gum_stops_the_nested_wizard_prompt
run_test "--reconfigure reruns wizard" test_reconfigure_reruns_wizard
run_test "--reconfigure does not ask for a pinned package manager" test_reconfigure_does_not_ask_for_a_pinned_package_manager
run_test "an empty machine pin is still a pin" test_an_empty_machine_pin_is_still_a_pin
run_test "the wizard does not ask for a pinned theme" test_wizard_does_not_ask_for_a_pinned_theme
run_test "the wizard offers every shipped theme" test_the_wizard_offers_every_shipped_theme
run_test "--skip-daily skips the tier" test_skip_daily_and_daily_no_skip_the_tier
run_test "TEEUP_SKIP skips a core capability" test_teeup_skip_skips_a_core_capability
run_test "core failure aborts" test_core_failure_aborts
run_test "aerospace not-applicable completes bootstrap" test_aerospace_not_applicable_completes_bootstrap
run_test "empty personal email re-prompts and the second answer is recorded" test_empty_personal_email_reprompts_and_second_answer_is_recorded
run_test "valid wizard answers pass validation on the first try" test_valid_wizard_answers_pass_validation_on_the_first_try
run_test "the retry limit dies with a clear message" test_the_retry_limit_dies_with_a_clear_message
run_test "the wizard clears a stale work email" test_the_wizard_clears_a_stale_work_email
run_test "the wizard says nothing about work on a clean answers file" test_the_wizard_says_nothing_about_work_on_a_clean_answers_file
run_test "the wizard never shows a rejected answer again" test_the_wizard_never_shows_a_rejected_answer_again
run_test "wizard email validator rejects a trailing dot" test_wizard_email_validator_rejects_a_trailing_dot
run_test "wizard email validator still accepts a normal address" test_wizard_email_validator_still_accepts_a_normal_address
run_test "wizard name validator rejects a terminal reply" test_wizard_name_validator_rejects_a_terminal_reply
run_test "wizard name validator stores the trimmed value" test_wizard_name_validator_stores_the_trimmed_value
run_test "dry run summary is a preview, not a status suggestion" test_dry_run_summary_is_a_preview_not_a_status_suggestion
run_test "dry run answers take effect" test_dry_run_answers_take_effect
run_test "dry run walks the daily tier" test_dry_run_walks_the_daily_tier
run_test "dry run walks the daily tier in order" test_dry_run_walks_the_daily_tier_in_order
run_test "the wizard records the Emacs flavor" test_wizard_records_the_emacs_flavor
run_test "the wizard does not ask the flavor without the daily tier" test_wizard_does_not_ask_the_flavor_without_the_daily_tier
run_test "the wizard does not ask for a pinned flavor" test_wizard_does_not_ask_for_a_pinned_flavor
run_test "the wizard offers emacsclient with the daily Emacs" test_wizard_offers_emacsclient_with_the_daily_emacs
run_test "the wizard offers nvim without the daily Emacs" test_wizard_offers_nvim_without_the_daily_emacs
run_test "wizard offers vim when Neovim is skipped" test_wizard_offers_vim_when_neovim_is_skipped
run_test "the wizard offers the terminal Emacs on MacPorts" test_wizard_offers_the_terminal_emacs_on_macports
run_test "the wizard offers nvim when Emacs is skipped this run" test_wizard_offers_nvim_when_emacs_is_skipped_this_run
run_test "the wizard offers the recorded editor first on a rerun" test_wizard_offers_the_recorded_editor_first_on_a_rerun
run_test "the wizard does not ask for a pinned editor" test_wizard_does_not_ask_for_a_pinned_editor

print_summary

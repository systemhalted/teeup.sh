#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/../helper.sh"

setup() {
  setup_test_env
  source "$TEEUP_PATH/lib/all.sh"
  export TEEUP_NO_GUM=1
}

test_input_reads_piped_answer() {
  setup
  assert_equals "Ada" "$(echo Ada | ui_input "Name" "Nobody")" || return 1
  cleanup_test_env
}

test_input_uses_default_on_empty_line() {
  setup
  assert_equals "Nobody" "$(echo | ui_input "Name" "Nobody")" || return 1
  cleanup_test_env
}

test_confirm_yes_and_no() {
  setup
  echo y | ui_confirm "Continue?" || { echo "y should confirm"; return 1; }
  echo n | ui_confirm "Continue?" && { echo "n should refuse"; return 1; }
  echo | ui_confirm "Continue?" yes || { echo "empty uses default yes"; return 1; }
  echo | ui_confirm "Continue?" no && { echo "empty uses default no"; return 1; }
  cleanup_test_env
}

test_choose_by_number_and_by_name() {
  setup
  assert_equals "macports" "$(echo 2 | ui_choose "Package manager" homebrew macports)" || return 1
  assert_equals "homebrew" "$(echo homebrew | ui_choose "Package manager" homebrew macports)" || return 1
  cleanup_test_env
}

test_choose_defaults_to_first_on_empty() {
  setup
  assert_equals "homebrew" "$(echo | ui_choose "Package manager" homebrew macports)" || return 1
  cleanup_test_env
}

test_input_reads_a_value_with_no_trailing_newline() {
  setup
  assert_equals "Ada" "$(printf Ada | ui_input "Name" "Nobody")" || return 1
  cleanup_test_env
}

test_secret_reads_a_value_with_no_trailing_newline() {
  setup
  assert_equals "s3cret" "$(printf s3cret | ui_secret "Value" 2>/dev/null)" || return 1
  cleanup_test_env
}

test_secret_reads_a_piped_value_without_echoing_it() {
  setup
  local out err
  out="$(echo s3cret | ui_secret "Value" 2>"$TEST_HOME/stderr.log")"
  err="$(cat "$TEST_HOME/stderr.log")"
  assert_equals "s3cret" "$out" || return 1
  assert_not_contains "$err" "s3cret" "the secret must not appear on stderr" || return 1
  cleanup_test_env
}

test_secret_uses_gum_password_mode() {
  setup
  unset TEEUP_NO_GUM
  mock_command gum 0 "from-gum"
  assert_equals "from-gum" "$(ui_secret "Value" </dev/null)" || return 1
  assert_contains "$(cat "$MOCK_LOG")" "--password" || return 1
  cleanup_test_env
}

test_gum_is_used_when_available() {
  setup
  unset TEEUP_NO_GUM
  mock_command gum 0 "from-gum"
  assert_equals "from-gum" "$(ui_input "Name" </dev/null)" || return 1
  assert_contains "$(cat "$MOCK_LOG")" "gum input" || return 1
  cleanup_test_env
}

# gum reads Ctrl-C itself (raw mode) and exits 130, so no SIGINT reaches
# teeup. Each prompt must stop the run then, not take it as an empty answer
# or a no. run.sh starts suites in the background, where SIGINT is ignored;
# preserve that disposition while giving the script its own process group.
# The prompt must still stop the script without depending on group signalling.
test_ctrl_c_in_gum_stops_the_run() {
  setup
  unset TEEUP_NO_GUM
  mock_command gum 130 ""
  local fn out rc
  for fn in 'ui_input Name' 'ui_secret Value' 'ui_confirm Sure' 'ui_choose Pick a b'; do
    rc=0
    out="$(trap '' INT; perl -e 'setpgrp 0,0; exec @ARGV' bash -c 'source "$TEEUP_PATH/lib/all.sh"; '"$fn"' </dev/null; echo carried-on' 2>&1)" || rc=$?
    assert_not_contains "$out" "carried-on" "$fn went on after Ctrl-C" || return 1
    assert_equals 130 "$rc" "$fn exit status" || return 1
  done
  cleanup_test_env
}

test_choose_accepts_leading_zero_number() {
  setup
  local err
  assert_equals "h" "$(echo 08 | ui_choose "Pick" a b c d e f g h i 2>/dev/null)" || return 1
  err="$(echo 08 | ui_choose "Pick" a b c d e f g h i 2>&1 >/dev/null)"
  assert_not_contains "$err" "value too great" "no bash diagnostic leaks" || return 1
  cleanup_test_env
}

echo "lib/ui.sh"
# Issue #82: gum 2 asks the terminal about modes 2026 and 2027 as it starts.
# When the answer, ESC[?2026;2$y, arrives split after its "[", gum types the
# rest into the field. These are the pieces seen with gum 2.0.2.
test_strip_term_reply_drops_reply_pieces() {
  setup
  local esc=$'\033' piece
  for piece in "${esc}[?2026;2\$y" "${esc}[?2026;2\$y${esc}[?2027;0\$y" "[?2026;2\$y" \
    "?2026;2\$y" "2026;2\$y" ";2\$y" "[?2026" "[?2026;2\$y;0\$y"; do
    assert_equals "ada@example.com" "$(_ui_strip_term_reply "${piece}ada@example.com")" "piece: ${piece#"$esc"}" || return 1
  done
  cleanup_test_env
}

test_strip_term_reply_keeps_ordinary_answers() {
  setup
  local v
  for v in "ada@example.com" "Ada Lovelace" "yvonne" "2026 plans" "[draft] notes" "docs/Work" "2\$year@example.com" "2026;5\$y" ""; do
    assert_equals "$v" "$(_ui_strip_term_reply "$v")" || return 1
  done
  cleanup_test_env
}

test_input_strips_a_terminal_reply_from_gum() {
  setup
  unset TEEUP_NO_GUM
  mock_command_script gum <<'GUM'
printf '\033[?2026;2$yada@example.com\n'
GUM
  assert_equals "ada@example.com" "$(ui_input "Email" </dev/null)" || return 1
  cleanup_test_env
}

# Nothing but a reply piece is an empty answer, so the default applies.
test_input_uses_default_when_gum_returns_only_a_reply() {
  setup
  unset TEEUP_NO_GUM
  mock_command_script gum <<'GUM'
printf '2026;2$y\n'
GUM
  assert_equals "ada@example.com" "$(ui_input "Email" "ada@example.com" </dev/null)" || return 1
  cleanup_test_env
}

# An accepted default is kept as it is, whatever it starts with.
test_input_keeps_an_accepted_default() {
  setup
  unset TEEUP_NO_GUM
  mock_command_script gum <<'GUM'
printf '[?2026weird@example.com\n'
GUM
  assert_equals "[?2026weird@example.com" "$(ui_input "Email" "[?2026weird@example.com" </dev/null)" || return 1
  cleanup_test_env
}

# A secret is never shown, so a changed one would fail silently: leave it.
test_secret_is_not_stripped() {
  setup
  unset TEEUP_NO_GUM
  mock_command_script gum <<'GUM'
printf '2$yKey\n'
GUM
  assert_equals '2$yKey' "$(ui_secret "Value" </dev/null)" || return 1
  cleanup_test_env
}

run_test "input reads piped answer" test_input_reads_piped_answer
run_test "input uses default on empty line" test_input_uses_default_on_empty_line
run_test "input reads a value with no trailing newline" test_input_reads_a_value_with_no_trailing_newline
run_test "secret reads a value with no trailing newline" test_secret_reads_a_value_with_no_trailing_newline
run_test "confirm yes and no" test_confirm_yes_and_no
run_test "choose by number and by name" test_choose_by_number_and_by_name
run_test "choose defaults to first on empty" test_choose_defaults_to_first_on_empty
run_test "secret reads a piped value without echoing it" test_secret_reads_a_piped_value_without_echoing_it
run_test "secret uses gum password mode" test_secret_uses_gum_password_mode
run_test "gum is used when available" test_gum_is_used_when_available
run_test "Ctrl-C in gum stops the run" test_ctrl_c_in_gum_stops_the_run
run_test "choose accepts leading zero number" test_choose_accepts_leading_zero_number
run_test "strip term reply drops reply pieces" test_strip_term_reply_drops_reply_pieces
run_test "strip term reply keeps ordinary answers" test_strip_term_reply_keeps_ordinary_answers
run_test "input strips a terminal reply from gum" test_input_strips_a_terminal_reply_from_gum
run_test "input uses default when gum returns only a reply" test_input_uses_default_when_gum_returns_only_a_reply
run_test "input keeps an accepted default" test_input_keeps_an_accepted_default
run_test "secret is not stripped" test_secret_is_not_stripped
print_summary

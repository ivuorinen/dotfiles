#!/usr/bin/env bats
#
# Tests for local/bin/x-secure-input-lock — specifically the secure_input_pid
# parser, which turns `ioreg -l` output into the PID holding secure input.
# The script guards main() behind a BASH_SOURCE check so it can be sourced here
# without running. Parser runs inside `run bash -c` so the script's `set -e`
# stays isolated from the bats shell.

# bats file_tags=bin

setup()
{
  load 'test_helper/common'
  common_setup
  SCRIPT="$DOTFILES/local/bin/x-secure-input-lock"
  export SCRIPT
}

parse()
{
  run bash -c "source '$SCRIPT' >/dev/null 2>&1 || true; printf '%s\n' \"\$1\" | secure_input_pid || true" _ "$1"
}

@test "secure_input_pid extracts the held pid" {
  parse 'foo "kCGSSessionSecureInputPID"=4242 bar'
  assert_success
  assert_output "4242"
}

@test "secure_input_pid tolerates spaces around =" {
  parse '"kCGSSessionSecureInputPID" = 512'
  assert_output "512"
}

@test "secure_input_pid ignores a zero pid (not held)" {
  parse '"kCGSSessionSecureInputPID"=0'
  refute_output
}

@test "secure_input_pid is empty when the key is absent" {
  parse 'no secure input claim in this line'
  refute_output
}

@test "secure_input_pid returns the first non-zero pid across sessions" {
  parse '"kCGSSessionSecureInputPID"=0 ... "kCGSSessionSecureInputPID"=777'
  assert_output "777"
}

# printable() renders process-supplied text; a crafted argv must not reach
# the terminal as a control sequence.
show()
{
  run bash -c "source '$SCRIPT' >/dev/null 2>&1 || true; printable \"\$1\"" _ "$1"
}

@test "printable replaces control characters" {
  show $'evil\033]0;pwned\007 --flag'
  assert_success
  assert_output 'evil?]0;pwned? --flag'
}

@test "printable keeps a literal backslash escape as text" {
  show 'app \e[31mred'
  assert_output 'app \e[31mred'
}

@test "printable leaves an ordinary command line unchanged" {
  show '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome --type=renderer'
  assert_output '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome --type=renderer'
}

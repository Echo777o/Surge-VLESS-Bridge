#!/bin/zsh

set -eu
set -o pipefail
umask 077

PROJECT_ROOT="${0:A:h:h}"
BRIDGE="${PROJECT_ROOT}/bin/surge-vless-bridge"
TEST_ROOT="$(/usr/bin/mktemp -d /private/tmp/surge-vless-prepare-command.XXXXXX)"
STATE_DIR="${TEST_ROOT}/state"
PROFILE_PATH="${TEST_ROOT}/Profiles/surge-vless-bridge.conf"

cleanup() {
  if [[ "$TEST_ROOT" == /private/tmp/surge-vless-prepare-command.* && -d "$TEST_ROOT" ]]; then
    /bin/rm -rf -- "$TEST_ROOT"
  fi
}
trap cleanup EXIT INT TERM

output="$(
  SURGE_VLESS_BRIDGE_STATE_DIR="$STATE_DIR" \
  SURGE_VLESS_BRIDGE_PROFILE_SOURCE_FILE="${PROJECT_ROOT}/tests/fixtures/surge.conf" \
  SURGE_VLESS_BRIDGE_PROFILE_PATH="$PROFILE_PATH" \
  SURGE_VLESS_BRIDGE_SOURCE_FILE="${PROJECT_ROOT}/tests/fixtures/source.yaml" \
  SURGE_VLESS_BRIDGE_SURGE_CLI=/usr/bin/true \
  SURGE_VLESS_BRIDGE_TEST_ASSUME_FREE=1 \
  SURGE_VLESS_BRIDGE_TEST_OCCUPIED_PORTS=17891 \
  "$BRIDGE" prepare
)"

print -r -- "$output" | /usr/bin/grep -Fq 'port-adjusted: 🇯🇵 DMIT VLESS 17891 -> 17900'
print -r -- "$output" | /usr/bin/grep -Fq 'prepared-nodes: 9'
[[ -s "${STATE_DIR}/config/nodes.tsv" ]]
[[ -s "${STATE_DIR}/runtime/mihomo.yaml" ]]
[[ -s "$PROFILE_PATH" ]]
[[ ! -e "${STATE_DIR}/prepare.incomplete" ]]
! /usr/bin/grep -Fq '#!MANAGED-CONFIG' "$PROFILE_PATH"
/usr/bin/grep -Fq 'local-port = 17900' "$PROFILE_PATH"

if [[ -s "${STATE_DIR}/logs/bridge.log" ]]; then
  print -r -- 'successful prepare wrote a Bridge error log' >&2
  exit 1
fi
if [[ -s "${STATE_DIR}/logs/validation.log" ]]; then
  print -r -- 'successful prepare wrote a validation error log' >&2
  exit 1
fi

invalid_profile="${TEST_ROOT}/invalid.conf"
/usr/bin/ruby -e '
text = File.read(ARGV.fetch(0), encoding: "UTF-8")
text.sub!(/, args = "[^"]+"(?=, local-port)/, "")
File.write(ARGV.fetch(1), text, mode: "w:UTF-8")
' "${PROJECT_ROOT}/tests/fixtures/surge.conf" "$invalid_profile"

set +e
SURGE_VLESS_BRIDGE_STATE_DIR="${TEST_ROOT}/failed-state" \
  SURGE_VLESS_BRIDGE_PROFILE_SOURCE_FILE="$invalid_profile" \
  SURGE_VLESS_BRIDGE_PROFILE_PATH="${TEST_ROOT}/failed-profile.conf" \
  SURGE_VLESS_BRIDGE_SOURCE_FILE="${PROJECT_ROOT}/tests/fixtures/source.yaml" \
  SURGE_VLESS_BRIDGE_SURGE_CLI=/usr/bin/true \
  SURGE_VLESS_BRIDGE_TEST_ASSUME_FREE=1 \
  "$BRIDGE" prepare >/dev/null 2>&1
failed_exit=$?
set -e
[[ "$failed_exit" != 0 ]]
leftovers="$(/usr/bin/find "${TEST_ROOT}/failed-state" -maxdepth 1 \( -name 'prepare.*' -o -name 'prepare.lock' \) | /usr/bin/wc -l | /usr/bin/tr -d ' ')"
[[ "$leftovers" == 0 ]] || {
  print -r -- 'failed prepare left a temporary directory or lock' >&2
  exit 1
}

print -r -- 'prepare command test passed'

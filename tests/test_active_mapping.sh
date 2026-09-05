#!/bin/zsh

set -eu
set -o pipefail
umask 077

PROJECT_ROOT="${0:A:h:h}"
BRIDGE="${PROJECT_ROOT}/bin/surge-vless-bridge"
TEST_ROOT="$(/usr/bin/mktemp -d /private/tmp/surge-vless-active-mapping.XXXXXX)"
STATE_DIR="${TEST_ROOT}/state"
PROFILE="${TEST_ROOT}/surge.conf"

/usr/bin/ruby -e '
content = File.read(ARGV.fetch(0), encoding: "UTF-8")
content.gsub!(/(local-port\s*=\s*)(\d+)/) { "#{Regexp.last_match(1)}#{Regexp.last_match(2).to_i + 1000}" }
File.write(ARGV.fetch(1), content, mode: "w:UTF-8")
' "${PROJECT_ROOT}/tests/fixtures/surge.conf" "$PROFILE"

cleanup() {
  if [[ "$TEST_ROOT" == /private/tmp/surge-vless-active-mapping.* && -d "$TEST_ROOT" ]]; then
    /bin/rm -rf -- "$TEST_ROOT"
  fi
}
trap cleanup EXIT INT TERM

output="$(
  SURGE_VLESS_BRIDGE_STATE_DIR="$STATE_DIR" \
  SURGE_VLESS_BRIDGE_ACTIVE_PROFILE_FILE="$PROFILE" \
  SURGE_VLESS_BRIDGE_SOURCE_FILE="${PROJECT_ROOT}/tests/fixtures/source.yaml" \
  "$BRIDGE" check
)"

print -r -- "$output" | /usr/bin/grep -Fq 'mapped-nodes: 10'
[[ -s "${STATE_DIR}/config/nodes.tsv" ]]
[[ -s "${STATE_DIR}/config/available-nodes.tsv" ]]
[[ -s "${STATE_DIR}/config/active-nodes.tsv" ]]
[[ -s "${STATE_DIR}/runtime/mihomo.yaml" ]]
/usr/bin/grep -Fq $'jp-dmit\t🇯🇵 DMIT\t🇯🇵 DMIT VLESS\t18891' "${STATE_DIR}/config/nodes.tsv"

if [[ -s "${STATE_DIR}/logs/bridge.log" ]]; then
  print -r -- 'successful active mapping wrote a Bridge error log' >&2
  exit 1
fi
if [[ -s "${STATE_DIR}/logs/validation.log" ]]; then
  print -r -- 'successful active mapping wrote a validation error log' >&2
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
  SURGE_VLESS_BRIDGE_ACTIVE_PROFILE_FILE="$invalid_profile" \
  SURGE_VLESS_BRIDGE_SOURCE_FILE="${PROJECT_ROOT}/tests/fixtures/source.yaml" \
  "$BRIDGE" check >/dev/null 2>&1
failed_exit=$?
set -e
[[ "$failed_exit" != 0 ]]

print -r -- 'active mapping test passed'

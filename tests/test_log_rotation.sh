#!/bin/zsh

set -eu
set -o pipefail
umask 077

PROJECT_ROOT="${0:A:h:h}"
TEST_ROOT="$(/usr/bin/mktemp -d /private/tmp/surge-vless-log-test.XXXXXX)"
STATE_DIR="${TEST_ROOT}/state"
BRIDGE="${PROJECT_ROOT}/bin/surge-vless-bridge"

cleanup() {
  if [[ "$TEST_ROOT" == /private/tmp/surge-vless-log-test.* && -d "$TEST_ROOT" ]]; then
    /bin/rm -rf -- "$TEST_ROOT"
  fi
}
trap cleanup EXIT INT TERM

/bin/mkdir -p "${STATE_DIR}/logs" "${STATE_DIR}/config"
/bin/dd if=/dev/zero of="${STATE_DIR}/logs/bridge.log" bs=1048576 count=2 2>/dev/null

set +e
SURGE_VLESS_BRIDGE_STATE_DIR="$STATE_DIR" "$BRIDGE" >/dev/null 2>&1
exit_code=$?
set -e
[[ "$exit_code" != 0 ]]

[[ -s "${STATE_DIR}/logs/bridge.log.1" ]] || {
  print -r -- 'bridge error log was not rotated' >&2
  exit 1
}
[[ "$(/usr/bin/stat -f '%z' "${STATE_DIR}/logs/bridge.log")" -lt 2097152 ]]
/usr/bin/grep -Fq 'ERROR Usage:' "${STATE_DIR}/logs/bridge.log"

for index in {1..5}; do
  /bin/dd if=/dev/zero of="${STATE_DIR}/logs/bridge.log" bs=1048576 count=2 2>/dev/null
  set +e
  SURGE_VLESS_BRIDGE_STATE_DIR="$STATE_DIR" "$BRIDGE" >/dev/null 2>&1
  set -e
done

[[ -f "${STATE_DIR}/logs/bridge.log.1" ]]
[[ -f "${STATE_DIR}/logs/bridge.log.2" ]]
[[ -f "${STATE_DIR}/logs/bridge.log.3" ]]
[[ ! -e "${STATE_DIR}/logs/bridge.log.4" ]]

/usr/bin/printf '%s\n' \
  'time="2026-01-01T00:00:00Z" level=info msg="startup"' \
  'time="2026-01-01T00:00:01Z" level=error msg="failure"' |
  /usr/bin/ruby "${PROJECT_ROOT}/lib/log_writer.rb" "${STATE_DIR}/logs/mihomo.log" 2097152 3 error-only
! /usr/bin/grep -Fq 'level=info' "${STATE_DIR}/logs/mihomo.log"
/usr/bin/grep -Fq 'level=error' "${STATE_DIR}/logs/mihomo.log"
/bin/rm -f "${STATE_DIR}/logs/mihomo.log"

/usr/bin/ruby -e 'line = %(time="2026-01-01T00:00:01Z" level=error msg=") + ("x" * 1024) + %("\n); 7000.times { STDOUT.write(line) }' |
  /usr/bin/ruby "${PROJECT_ROOT}/lib/log_writer.rb" "${STATE_DIR}/logs/mihomo.log" 2097152 3 error-only
for path in \
  "${STATE_DIR}/logs/mihomo.log" \
  "${STATE_DIR}/logs/mihomo.log.1" \
  "${STATE_DIR}/logs/mihomo.log.2" \
  "${STATE_DIR}/logs/mihomo.log.3"; do
  [[ -f "$path" ]]
  [[ "$(/usr/bin/stat -f '%z' "$path")" -le 2097152 ]]
done
[[ ! -e "${STATE_DIR}/logs/mihomo.log.4" ]]

print -r -- 'log rotation test passed'

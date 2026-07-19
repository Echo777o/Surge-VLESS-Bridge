#!/bin/zsh

set -eu
set -o pipefail
umask 077

PROJECT_ROOT="${0:A:h:h}"
BRIDGE="${PROJECT_ROOT}/bin/surge-vless-bridge"
FIXTURE="${PROJECT_ROOT}/tests/fixtures/source.yaml"
PROFILE_FIXTURE="${PROJECT_ROOT}/tests/fixtures/surge.conf"
TEST_ROOT="$(/usr/bin/mktemp -d /private/tmp/surge-vless-bridge-test.XXXXXX)"
STATE_DIR="${TEST_ROOT}/state"
MAPPING="${STATE_DIR}/config/nodes.tsv"
SOURCE="${TEST_ROOT}/source.yaml"
PROFILE="${TEST_ROOT}/surge.conf"

/usr/bin/ruby -e '
content = File.read(ARGV.fetch(0), encoding: "UTF-8")
content.gsub!(/(local-port\s*=\s*)(\d+)/) { "#{Regexp.last_match(1)}#{Regexp.last_match(2).to_i + 1000}" }
File.write(ARGV.fetch(1), content, mode: "w:UTF-8")
' "$PROFILE_FIXTURE" "$PROFILE"
/bin/cp "$FIXTURE" "$SOURCE"
/bin/mkdir -p "$STATE_DIR"
print -r -- '999999' > "${STATE_DIR}/startup.lock"

bridge_run() {
  SURGE_VLESS_BRIDGE_ALLOW_MANUAL_START=1 \
  SURGE_VLESS_BRIDGE_MAPPING_FILE="$MAPPING" \
  SURGE_VLESS_BRIDGE_STATE_DIR="$STATE_DIR" \
  SURGE_VLESS_BRIDGE_ACTIVE_PROFILE_FILE="$PROFILE" \
  SURGE_VLESS_BRIDGE_SOURCE_FILE="$SOURCE" \
  SURGE_VLESS_BRIDGE_SYNC_INTERVAL_SECONDS=2 \
  SURGE_VLESS_BRIDGE_SYNC_RETRY_SECONDS=1 \
  SURGE_VLESS_BRIDGE_SYNC_POLL_SECONDS=1 \
  "$BRIDGE" "$@"
}

cleanup() {
  bridge_run stop >/dev/null 2>&1 || true
  [[ -n "${udp_holder:-}" ]] && /bin/kill "$udp_holder" 2>/dev/null || true
  [[ -n "${innocent_pid:-}" ]] && /bin/kill "$innocent_pid" 2>/dev/null || true
  if [[ "$TEST_ROOT" == /private/tmp/surge-vless-bridge-test.* && -d "$TEST_ROOT" ]]; then
    /bin/rm -rf -- "$TEST_ROOT"
  fi
}
trap cleanup EXIT INT TERM

bridge_run jp-dmit > "${TEST_ROOT}/owner.log" 2>&1 & owner_wrapper=$!
bridge_run jp-kddi > "${TEST_ROOT}/attached-1.log" 2>&1 & attached_one=$!
bridge_run hk-rfc-hkco > "${TEST_ROOT}/attached-2.log" 2>&1 & attached_two=$!

ready=false
for attempt in {1..100}; do
  if bridge_run status >/dev/null 2>&1; then
    ready=true
    break
  fi
  /bin/sleep 0.1
done
[[ "$ready" == true ]] || {
  print -r -- 'bridge did not become ready' >&2
  exit 1
}

core_pid="$(<"${STATE_DIR}/mihomo.pid")"
core_count="$(/usr/bin/pgrep -f "/mihomo.*${STATE_DIR}/runtime/mihomo.yaml" | /usr/bin/wc -l | /usr/bin/tr -d ' ')"
[[ "$core_count" == 1 ]] || {
  print -r -- "expected one mihomo process, got ${core_count}" >&2
  exit 1
}

/usr/bin/ruby -ryaml -e '
Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8
path = ARGV.fetch(0)
data = YAML.safe_load(File.read(path, encoding: "UTF-8"), aliases: true)
proxy = data.fetch("proxies").first
proxy["client-fingerprint"] = "safari"
File.write(path, YAML.dump(data), mode: "w:UTF-8")
' "$SOURCE"

auto_updated=false
for attempt in {1..15}; do
  if /usr/bin/ruby -ryaml -e '
config = YAML.safe_load(File.read(ARGV.fetch(0), encoding: "UTF-8"), aliases: true)
exit(config.fetch("proxies").first["client-fingerprint"] == ARGV.fetch(1) ? 0 : 1)
' "${STATE_DIR}/runtime/mihomo.yaml" "safari" 2>/dev/null; then
    auto_updated=true
    break
  fi
  /bin/sleep 1
done
[[ "$auto_updated" == true ]] || {
  print -r -- 'periodic hot reload did not occur' >&2
  exit 1
}
[[ "$(<"${STATE_DIR}/mihomo.pid")" == "$core_pid" ]] || {
  print -r -- 'mihomo PID changed during hot reload' >&2
  exit 1
}

bridge_run stop >/dev/null
wait "$owner_wrapper" 2>/dev/null || true
wait "$attached_one" 2>/dev/null || true
wait "$attached_two" 2>/dev/null || true

/usr/bin/ruby -e '
lines = File.readlines(ARGV.fetch(0), encoding: "UTF-8")
lines.reject! { |line| line.include?(%q{args = "hk-rfc-hkco"}) }
File.write(ARGV.fetch(0), lines.join, mode: "w:UTF-8")
' "$PROFILE"
bridge_run jp-dmit > "${TEST_ROOT}/managed-restart.log" 2>&1 & managed_wrapper=$!
managed_ready=false
for attempt in {1..100}; do
  if bridge_run status >/dev/null 2>&1; then
    managed_ready=true
    break
  fi
  /bin/sleep 0.1
done
[[ "$managed_ready" == true ]]
mapping_count="$(/usr/bin/awk -F '\t' '!/^#/ && NF {count++} END {print count+0}' "$MAPPING")"
[[ "$mapping_count" == 8 ]] || {
  print -r -- "managed restart did not rebuild the mapping: ${mapping_count}" >&2
  exit 1
}
bridge_run stop >/dev/null
wait "$managed_wrapper" 2>/dev/null || true

/usr/bin/ruby -ryaml -e '
data = YAML.safe_load(File.read(ARGV.fetch(0), encoding: "UTF-8"), aliases: true)
data.fetch("proxies").delete_at(1)
File.write(ARGV.fetch(0), YAML.dump(data), mode: "w:UTF-8")
' "$SOURCE"
bridge_run jp-dmit > "${TEST_ROOT}/invalid-node.log" 2>&1 & invalid_wrapper=$!
invalid_ready=false
for attempt in {1..100}; do
  if bridge_run status >/dev/null 2>&1; then
    invalid_ready=true
    break
  fi
  /bin/sleep 0.1
done
[[ "$invalid_ready" == true ]]
active_count="$(/usr/bin/awk -F '\t' '!/^#/ && NF {count++} END {print count+0}' "${STATE_DIR}/config/active-nodes.tsv")"
[[ "$active_count" == 7 ]]
! /usr/bin/grep -Fq $'jp-kddi\t' "${STATE_DIR}/config/active-nodes.tsv"
/usr/bin/grep -Fq 'Disabled Bridge node' "${STATE_DIR}/logs/bridge.log"
bridge_run stop >/dev/null
wait "$invalid_wrapper" 2>/dev/null || true
/bin/cp "$FIXTURE" "$SOURCE"

/bin/sleep 30 & innocent_pid=$!
print -r -- "$innocent_pid" > "${STATE_DIR}/mihomo.pid"
bridge_run stop >/dev/null
/bin/kill -0 "$innocent_pid"
/bin/kill "$innocent_pid"
wait "$innocent_pid" 2>/dev/null || true
innocent_pid=''

first_port="$(/usr/bin/awk -F '\t' '!/^#/ && NF {print $4; exit}' "$MAPPING")"
/usr/bin/ruby -rsocket -e 'socket = UDPSocket.new; socket.bind("127.0.0.1", ARGV[0].to_i); sleep' \
  "$first_port" &
udp_holder=$!
for attempt in {1..30}; do
  /usr/sbin/lsof -nP -iUDP@127.0.0.1:"$first_port" -t >/dev/null 2>&1 && break
  /bin/sleep 0.1
done

bridge_run jp-dmit > "${TEST_ROOT}/udp-conflict.log" 2>&1 & conflict_wrapper=$!
conflict_ready=false
for attempt in {1..100}; do
  if bridge_run status >/dev/null 2>&1; then
    conflict_ready=true
    break
  fi
  /bin/sleep 0.1
done
[[ "$conflict_ready" == true ]]
! /usr/bin/awk -F '\t' -v port="$first_port" '!/^#/ && $4 == port {found=1} END {exit found ? 0 : 1}' \
  "${STATE_DIR}/config/active-nodes.tsv"
/usr/bin/grep -Fq "Disabled managed node on UDP port ${first_port}" "${STATE_DIR}/logs/bridge.log"
if /usr/bin/grep -Eq 'Remote VLESS configuration synchronized|Hot-reloaded|Started shared mihomo|Reusing the existing mihomo|Periodic remote synchronization' "${STATE_DIR}/logs/bridge.log" 2>/dev/null; then
  print -r -- 'Bridge error log contains an informational message' >&2
  exit 1
fi
/bin/kill "$udp_holder"
wait "$udp_holder" 2>/dev/null || true
udp_holder=''
bridge_run stop >/dev/null
wait "$conflict_wrapper" 2>/dev/null || true

cleanup
trap - EXIT INT TERM
print -r -- "bridge integration test passed (core pid ${core_pid})"

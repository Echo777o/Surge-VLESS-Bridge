#!/bin/bash

set -euo pipefail
umask 077

PROJECT_REPOSITORY="Echo777o/Surge-VLESS-Bridge"
PROJECT_ARCHIVE_URL="${SURGE_VLESS_BRIDGE_ARCHIVE_URL:-https://github.com/${PROJECT_REPOSITORY}/archive/refs/heads/main.tar.gz}"
MANAGED_PROFILE_URL="${SURGE_VLESS_BRIDGE_MANAGED_PROFILE_URL:-https://sub.calxx.com/surge}"
SOURCE_API_URL="${SURGE_VLESS_BRIDGE_SOURCE_URL:-https://api.github.com/repos/Echo777o/Loon_Scripts/contents/mihomo/DMIT_TYO_Pro_Shinagawa.ruleset_backup.yaml?ref=main}"
INSTALL_ROOT="${HOME}/Library/Application Support/Surge/VLESS Bridge"
LAUNCHER_PATH="${SURGE_VLESS_BRIDGE_LAUNCHER_PATH:-/usr/local/bin/surge-vless-bridge}"
PROFILE_DIR="${HOME}/Library/Application Support/Surge/Profiles"
PROFILE_PATH="${PROFILE_DIR}/surge-vless-bridge.conf"
SURGE_CLI="/Applications/Surge.app/Contents/Applications/surge-cli"
KEYCHAIN_SERVICE="com.xuyilang.surge-vless-bridge.github"
KEYCHAIN_ACCOUNT="${USER:-$(/usr/bin/id -un)}"

MODE="install"
INSTALL_PROFILE=true
SOURCE_ROOT="${SURGE_VLESS_BRIDGE_SOURCE_DIR:-}"
TEMP_ROOT=""
PROFILE_TEMP_ROOT=""
BREW_BIN=""

say() {
  printf '[Surge VLESS Bridge] %s\n' "$*"
}

die() {
  say "ERROR: $*" >&2
  exit 1
}

cleanup() {
  if [[ -n "$TEMP_ROOT" && -d "$TEMP_ROOT" ]]; then
    rm -rf -- "$TEMP_ROOT"
  fi
  if [[ -n "$PROFILE_TEMP_ROOT" && -d "$PROFILE_TEMP_ROOT" ]]; then
    rm -rf -- "$PROFILE_TEMP_ROOT"
  fi
}
trap cleanup EXIT

usage() {
  cat <<'EOF'
Usage: install.sh [--upgrade] [--no-profile] [--source DIR]

  --upgrade      Upgrade an existing installation.
  --no-profile   Do not install or switch the managed Surge profile.
  --source DIR   Install from a local project checkout (for development).
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --upgrade)
      MODE="upgrade"
      shift
      ;;
    --no-profile)
      INSTALL_PROFILE=false
      shift
      ;;
    --source)
      [[ $# -ge 2 ]] || die "--source requires a directory"
      SOURCE_ROOT="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown argument: $1"
      ;;
  esac
done

find_brew() {
  if command -v brew >/dev/null 2>&1; then
    command -v brew
    return 0
  fi
  for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

ensure_homebrew() {
  if BREW_BIN="$(find_brew)"; then
    return 0
  fi

  [[ -r /dev/tty ]] || die "Homebrew is missing and no interactive terminal is available"
  printf 'Homebrew is required. Install it now? [Y/n] ' >/dev/tty
  local answer
  IFS= read -r answer </dev/tty || true
  case "$answer" in
    n|N|no|NO)
      die "Homebrew is required"
      ;;
  esac

  local brew_installer
  brew_installer="$(mktemp /private/tmp/homebrew-install.XXXXXX)"
  /usr/bin/curl --fail --silent --show-error --location \
    --connect-timeout 5 --max-time 60 \
    https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh \
    --output "$brew_installer"
  /bin/bash "$brew_installer"
  rm -f "$brew_installer"
  BREW_BIN="$(find_brew)" || die "Homebrew installation completed but brew was not found"
}

ruby_works() {
  local ruby_bin="$1"
  [[ -x "$ruby_bin" ]] || return 1
  "$ruby_bin" -ryaml -rjson -e 'exit 0' >/dev/null 2>&1
}

ensure_dependencies() {
  ensure_homebrew

  local mihomo_bin=""
  for candidate in /opt/homebrew/bin/mihomo /usr/local/bin/mihomo; do
    if [[ -x "$candidate" ]]; then
      mihomo_bin="$candidate"
      break
    fi
  done
  if [[ -z "$mihomo_bin" ]]; then
    say "Installing mihomo with Homebrew"
    "$BREW_BIN" install mihomo
  fi

  local ruby_bin=""
  for candidate in /usr/bin/ruby /opt/homebrew/opt/ruby/bin/ruby /usr/local/opt/ruby/bin/ruby; do
    if ruby_works "$candidate"; then
      ruby_bin="$candidate"
      break
    fi
  done
  if [[ -z "$ruby_bin" ]]; then
    say "Installing Ruby with Homebrew"
    "$BREW_BIN" install ruby
    local ruby_prefix
    ruby_prefix="$("$BREW_BIN" --prefix ruby)"
    ruby_works "${ruby_prefix}/bin/ruby" || die "Ruby was installed but YAML/JSON support is unavailable"
  fi
}

download_project() {
  [[ -n "$SOURCE_ROOT" ]] && return 0

  TEMP_ROOT="$(mktemp -d /private/tmp/surge-vless-bridge-install.XXXXXX)"
  local archive="${TEMP_ROOT}/project.tar.gz"
  say "Downloading ${PROJECT_REPOSITORY}"
  /usr/bin/curl --fail --silent --show-error --location \
    --connect-timeout 5 --max-time 60 \
    "$PROJECT_ARCHIVE_URL" --output "$archive"
  /usr/bin/tar -xzf "$archive" -C "$TEMP_ROOT"
  SOURCE_ROOT="$(find "$TEMP_ROOT" -mindepth 1 -maxdepth 1 -type d -name 'Surge-VLESS-Bridge-*' | head -1)"
  [[ -n "$SOURCE_ROOT" ]] || die "Downloaded archive has an unexpected layout"
}

validate_source_tree() {
  local required
  for required in \
    bin/surge-vless-bridge \
    bin/surge-vless-bridge-launcher \
    lib/generate_mihomo.rb \
    lib/log_writer.rb \
    lib/extract_mapping.rb \
    scripts/uninstall.sh \
    VERSION; do
    [[ -f "${SOURCE_ROOT}/${required}" ]] || die "source file is missing: ${required}"
  done
}

install_launcher() {
  local launcher_source="${SOURCE_ROOT}/bin/surge-vless-bridge-launcher"
  local launcher_dir
  launcher_dir="$(dirname "$LAUNCHER_PATH")"
  if [[ -f "$LAUNCHER_PATH" ]] && /usr/bin/cmp -s "$launcher_source" "$LAUNCHER_PATH"; then
    return 0
  fi
  if [[ -d "$launcher_dir" && -w "$launcher_dir" ]]; then
    /usr/bin/install -m 755 "$launcher_source" "$LAUNCHER_PATH"
  else
    /usr/bin/sudo /bin/mkdir -p "$launcher_dir"
    /usr/bin/sudo /usr/bin/install -m 755 "$launcher_source" "$LAUNCHER_PATH"
  fi
}

install_project_files() {
  if [[ -x "$LAUNCHER_PATH" ]]; then
    "$LAUNCHER_PATH" stop >/dev/null 2>&1 || true
  elif [[ -x "${INSTALL_ROOT}/bin/surge-vless-bridge" ]]; then
    "${INSTALL_ROOT}/bin/surge-vless-bridge" stop >/dev/null 2>&1 || true
  fi

  /bin/mkdir -p \
    "${INSTALL_ROOT}/bin" \
    "${INSTALL_ROOT}/lib" \
    "${INSTALL_ROOT}/scripts"

  /usr/bin/install -m 755 "${SOURCE_ROOT}/bin/surge-vless-bridge" "${INSTALL_ROOT}/bin/surge-vless-bridge"
  /usr/bin/install -m 600 "${SOURCE_ROOT}/lib/generate_mihomo.rb" "${INSTALL_ROOT}/lib/generate_mihomo.rb"
  /usr/bin/install -m 600 "${SOURCE_ROOT}/lib/log_writer.rb" "${INSTALL_ROOT}/lib/log_writer.rb"
  /usr/bin/install -m 600 "${SOURCE_ROOT}/lib/extract_mapping.rb" "${INSTALL_ROOT}/lib/extract_mapping.rb"
  /bin/rm -f "${INSTALL_ROOT}/lib/prepare_profile.rb"
  /usr/bin/install -m 755 "${SOURCE_ROOT}/install.sh" "${INSTALL_ROOT}/install.sh"
  /usr/bin/install -m 755 "${SOURCE_ROOT}/scripts/uninstall.sh" "${INSTALL_ROOT}/scripts/uninstall.sh"
  /usr/bin/install -m 600 "${SOURCE_ROOT}/VERSION" "${INSTALL_ROOT}/VERSION"
  /usr/bin/install -m 600 "${SOURCE_ROOT}/README.md" "${INSTALL_ROOT}/README.md"
  install_launcher
}

migrate_error_only_logs() {
  local log_dir="${INSTALL_ROOT}/state/logs"
  local marker="${log_dir}/.error-only-v1"
  [[ -e "$marker" ]] && return 0

  /bin/mkdir -p "$log_dir"
  local name index
  for name in bridge.log mihomo.log validation.log; do
    : > "${log_dir}/${name}"
    /bin/chmod 600 "${log_dir}/${name}"
    for index in 1 2 3; do
      /bin/rm -f "${log_dir}/${name}.${index}"
    done
  done
  /usr/bin/install -m 600 /dev/null "$marker"
}

ensure_keychain_token() {
  if /usr/bin/security find-generic-password \
      -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" -w >/dev/null 2>&1; then
    say "Using the existing GitHub token from Keychain"
    return 0
  fi

  [[ -r /dev/tty ]] || die "A GitHub token is required and no interactive terminal is available"
  printf 'Paste a fine-grained GitHub token with read access to Echo777o/Loon_Scripts: ' >/dev/tty
  local token
  IFS= read -r -s token </dev/tty
  printf '\n' >/dev/tty
  [[ -n "$token" ]] || die "token was empty"

  local probe
  probe="$(mktemp /private/tmp/surge-vless-token-probe.XXXXXX)"
  if ! /usr/bin/printf 'header = "Authorization: Bearer %s"\n' "$token" |
      /usr/bin/curl --config - --fail --silent --show-error --location \
        --connect-timeout 3 --max-time 15 \
        --header 'Accept: application/vnd.github.raw+json' \
        --header 'X-GitHub-Api-Version: 2022-11-28' \
        "$SOURCE_API_URL" --output "$probe"; then
    rm -f "$probe"
    unset token
    die "the token cannot read the private VLESS source"
  fi
  rm -f "$probe"

  /usr/bin/security add-generic-password -U \
    -a "$KEYCHAIN_ACCOUNT" -s "$KEYCHAIN_SERVICE" -w "$token" >/dev/null
  unset token
  say "Stored the GitHub token in macOS Keychain"
}

install_managed_profile() {
  [[ "$INSTALL_PROFILE" == true ]] || return 0
  [[ -x "$SURGE_CLI" ]] || {
    say "Surge is not installed; skipping managed profile installation"
    return 0
  }

  local profile_tmp mapping_tmp
  PROFILE_TEMP_ROOT="$(mktemp -d /private/tmp/surge-vless-profile.XXXXXX)"
  profile_tmp="${PROFILE_TEMP_ROOT}/profile.conf"
  mapping_tmp="${PROFILE_TEMP_ROOT}/nodes.tsv"
  say "Downloading and validating the managed Surge profile"
  /usr/bin/curl --fail --silent --show-error --location \
    --connect-timeout 5 --max-time 30 \
    "$MANAGED_PROFILE_URL" --output "$profile_tmp"
  /usr/bin/grep -Eq '^#!MANAGED-CONFIG[[:space:]]+' "$profile_tmp" ||
    die "remote Surge profile is not fully managed"
  "$SURGE_CLI" --check "$profile_tmp" >/dev/null || die "Surge rejected the managed profile"
  /usr/bin/ruby "${SOURCE_ROOT}/lib/extract_mapping.rb" \
    "$profile_tmp" "$mapping_tmp" /usr/local/bin/surge-vless-bridge >/dev/null ||
    die "managed profile has invalid Bridge policies"

  /bin/mkdir -p "$PROFILE_DIR"
  if [[ -f "$PROFILE_PATH" ]]; then
    /bin/cp -p "$PROFILE_PATH" "${PROFILE_PATH}.backup"
  fi
  /usr/bin/install -m 600 "$profile_tmp" "$PROFILE_PATH"
  rm -rf -- "$PROFILE_TEMP_ROOT"
  PROFILE_TEMP_ROOT=""

  local profile_name
  profile_name="$(basename "$PROFILE_PATH" .conf)"
  "$SURGE_CLI" switch-profile "$profile_name" >/dev/null
  if ! "$LAUNCHER_PATH" check >/dev/null; then
    if [[ -f "${PROFILE_PATH}.backup" ]]; then
      /bin/cp -p "${PROFILE_PATH}.backup" "$PROFILE_PATH"
      "$SURGE_CLI" switch-profile "$profile_name" >/dev/null || true
    fi
    die "managed profile or private VLESS source validation failed; restored the previous profile"
  fi
  say "Installed and activated fully managed profile: ${PROFILE_PATH}"
}

main() {
  say "Starting ${MODE} on $(/usr/bin/uname -m) for ${KEYCHAIN_ACCOUNT}"
  download_project
  validate_source_tree
  ensure_dependencies
  install_project_files
  migrate_error_only_logs
  ensure_keychain_token
  install_managed_profile
  say "Installation complete"
  "$LAUNCHER_PATH" version
  say "Run 'surge-vless-bridge diagnose' for a health report"
}

main

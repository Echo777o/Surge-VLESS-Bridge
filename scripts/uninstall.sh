#!/bin/bash

set -euo pipefail

INSTALL_ROOT="${HOME}/Library/Application Support/Surge/VLESS Bridge"
LAUNCHER_PATH="/usr/local/bin/surge-vless-bridge"
PROFILE_PATH="${HOME}/Library/Application Support/Surge/Profiles/surge-vless-bridge.conf"
KEYCHAIN_SERVICE="com.xuyilang.surge-vless-bridge.github"
KEYCHAIN_ACCOUNT="${USER:-$(/usr/bin/id -un)}"
PURGE=false
ASSUME_YES=false
DRY_RUN=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --purge)
      PURGE=true
      ;;
    --yes|-y)
      ASSUME_YES=true
      ;;
    --dry-run)
      DRY_RUN=true
      ;;
    -h|--help)
      printf 'Usage: uninstall.sh [--purge] [--yes] [--dry-run]\n'
      exit 0
      ;;
    *)
      printf 'Unknown argument: %s\n' "$1" >&2
      exit 64
      ;;
  esac
  shift
done

if [[ "$ASSUME_YES" != true ]]; then
  printf 'Uninstall Surge VLESS Bridge? The program will be moved to Trash. [y/N] ' >/dev/tty
  answer=""
  IFS= read -r answer </dev/tty || true
  case "$answer" in
    y|Y|yes|YES) ;;
    *) printf 'Cancelled.\n'; exit 0 ;;
  esac
fi

if [[ "$DRY_RUN" == true ]]; then
  printf 'Would stop Bridge, remove %s, and move %s to Trash.\n' "$LAUNCHER_PATH" "$INSTALL_ROOT"
  [[ "$PURGE" == true ]] && printf 'Would also remove the prepared profile and Keychain token.\n'
  exit 0
fi

if [[ -x "$LAUNCHER_PATH" ]]; then
  "$LAUNCHER_PATH" stop >/dev/null 2>&1 || true
fi

if [[ -e "$LAUNCHER_PATH" ]]; then
  if [[ -w "$(dirname "$LAUNCHER_PATH")" ]]; then
    rm -f -- "$LAUNCHER_PATH"
  else
    /usr/bin/sudo rm -f -- "$LAUNCHER_PATH"
  fi
fi

if [[ -d "$INSTALL_ROOT" ]]; then
  trash_target="${HOME}/.Trash/Surge VLESS Bridge $(/bin/date +%Y%m%d-%H%M%S)"
  /bin/mkdir -p "${HOME}/.Trash"
  /bin/mv "$INSTALL_ROOT" "$trash_target"
  printf 'Moved the program and runtime state to: %s\n' "$trash_target"
fi

if [[ "$PURGE" == true ]]; then
  if [[ -f "$PROFILE_PATH" ]]; then
    /bin/mv "$PROFILE_PATH" "${HOME}/.Trash/surge-vless-bridge.conf"
  fi
  /usr/bin/security delete-generic-password \
    -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" >/dev/null 2>&1 || true
  printf 'Removed the prepared profile and Keychain token.\n'
else
  printf 'The prepared profile and Keychain token were preserved. Use --purge to remove them.\n'
fi

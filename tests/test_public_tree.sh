#!/bin/bash

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if grep -RInE --exclude-dir=.git --exclude='test_public_tree.sh' \
    '(/Users/[^/]+|GitHub token\.txt|gh[pousr]_[A-Za-z0-9_]{20,}|github_pat_[A-Za-z0-9_]{20,})' \
    "$PROJECT_ROOT"; then
  echo 'Public-tree secret/path scan failed' >&2
  exit 1
fi

for forbidden in state cache runtime '*.log' '*.token'; do
  if find "$PROJECT_ROOT" -path '*/.git' -prune -o -name "$forbidden" -print | grep -q .; then
    echo "Forbidden runtime artifact found: ${forbidden}" >&2
    exit 1
  fi
done

echo 'public-tree scan passed'

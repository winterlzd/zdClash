#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
if [[ ! -f concord/Cargo.toml ]]; then
  echo 'Initialize the Concord submodule with git submodule update --init --recursive.' >&2
  exit 1
fi
for patch in "$PWD"/tool/patches/concord-{quickjs,tsubasa,tailscale}.patch; do
  if git -C concord apply --reverse --check "$patch" 2>/dev/null; then
    continue
  fi
  git -C concord apply --check "$patch"
  git -C concord apply "$patch"
done

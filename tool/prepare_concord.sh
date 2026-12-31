#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
patch="$PWD/tool/patches/concord-tsubasa.patch"
if [[ ! -f concord/Cargo.toml ]]; then
  echo 'Initialize the Concord submodule with git submodule update --init --recursive.' >&2
  exit 1
fi
if git -C concord apply --reverse --check "$patch" 2>/dev/null; then
  exit 0
fi
git -C concord apply --check "$patch"
git -C concord apply "$patch"

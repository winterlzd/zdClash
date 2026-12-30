#!/usr/bin/env bash
# Source this from the checkout on the external volume before invoking Flutter.
export ZD_CACHE="${ZD_CACHE:-$(cd .. && pwd)/zd-cache}"
export PUB_CACHE="$ZD_CACHE/pub" GRADLE_USER_HOME="$ZD_CACHE/gradle"
export CARGO_HOME="$ZD_CACHE/cargo" RUSTUP_HOME="$ZD_CACHE/rustup"
export GOCACHE="$ZD_CACHE/go-build" GOPATH="$ZD_CACHE/go"
export XDG_CACHE_HOME="$ZD_CACHE/cache" TMPDIR="$ZD_CACHE/tmp"
export CCACHE_DIR="$ZD_CACHE/ccache" ANDROID_USER_HOME="$ZD_CACHE/android-user"
export npm_config_cache="$ZD_CACHE/npm" GOMODCACHE="$GOPATH/pkg/mod"
export CLANG_MODULE_CACHE_PATH="$ZD_CACHE/clang" SWIFT_MODULECACHE_PATH="$ZD_CACHE/swift"
export CP_HOME_DIR="$ZD_CACHE/cocoapods" CP_CACHE_DIR="$ZD_CACHE/pods-cache" COCOAPODS_DISABLE_STATS=true
export PATH="$ZD_CACHE/flutter/bin:$CARGO_HOME/bin:$ZD_CACHE/go-sdk/bin:$PATH"
mkdir -p "$TMPDIR" "$PUB_CACHE" "$GRADLE_USER_HOME" "$XDG_CACHE_HOME"

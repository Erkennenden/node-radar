#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
xcrun clang -fobjc-arc -framework Cocoa Sources/Session.m tests/check.m -o build/check
build/check "$@"
sh tests/sample-gpus.sh

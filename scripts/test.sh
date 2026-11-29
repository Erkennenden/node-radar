#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
xcrun clang -fobjc-arc -framework Cocoa Sources/Ascend.m Sources/Session.m tests/check.m -o build/check
build/check "$@"
sh tests/sample-gpus.sh
sh tests/bastion-menu.sh
sh tests/ssh-transport.sh

#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
xcrun clang -fobjc-arc -framework Cocoa -framework Security Sources/SSHPassword.m Sources/AskpassChannel.m Sources/Ascend.m Sources/Session.m tests/check.m -o build/check
build/check "$@"
xcrun clang -fobjc-arc -framework Cocoa -framework Security Sources/SSHPassword.m Sources/AskpassChannel.m tests/password.m -o build/password-check
build/password-check
sh tests/sample-gpus.sh
sh tests/bastion-menu.sh
sh tests/ssh-transport.sh

#!/bin/bash
# 验证菜单栏应用的合盖检测、更新和熄屏判断。不会真的锁屏、改亮度或联网。
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_BUILD=$(mktemp -d "${TMPDIR:-/tmp}/macminimode-menubar-tests.XXXXXX")
trap 'rm -rf "$TEST_BUILD"' EXIT
swiftc Sources/shared/LidLock.swift Sources/menubar/{ScreenLock,LidScreen,Updater}.swift Tests/MenuBarTests.swift -o "$TEST_BUILD/test-menubar"
"$TEST_BUILD/test-menubar"

#!/bin/bash
# 验证切换模式的来源校验和合盖锁屏的判断逻辑。不会真的锁屏，也不修改系统设置。
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_BUILD=$(mktemp -d "${TMPDIR:-/tmp}/macminimode-hardening-tests.XXXXXX")
trap 'rm -rf "$TEST_BUILD"' EXIT
swiftc Sources/shared/*.swift Sources/daemon/ControlListener.swift Tests/HardeningTests.swift -o "$TEST_BUILD/test-hardening"
codesign --force --sign - "$TEST_BUILD/test-hardening" 2>/dev/null
REQUIREMENT=$(codesign -d -r- "$TEST_BUILD/test-hardening" 2>/dev/null | sed -n 's/^\(# \)\{0,1\}designated => //p')
"$TEST_BUILD/test-hardening" "$REQUIREMENT"

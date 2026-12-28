#!/bin/bash
# 验证低电量和过热保护的判断逻辑，不修改系统设置。
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_BUILD=$(mktemp -d "${TMPDIR:-/tmp}/macminimode-safeguard-tests.XXXXXX")
trap 'rm -rf "$TEST_BUILD"' EXIT
swiftc Sources/shared/Safeguards.swift Tests/SafeguardTests.swift -o "$TEST_BUILD/test-safeguards"
"$TEST_BUILD/test-safeguards"

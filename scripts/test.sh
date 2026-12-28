#!/bin/bash
# 同时跑全部测试，它们互不依赖。GitHub 上每次推送也跑这个（.github/workflows/test.yml）。
set -euo pipefail
cd "$(dirname "$0")"
OUT=$(mktemp -d "${TMPDIR:-/tmp}/macminimode-tests.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
TESTS=(test-*.sh)
PIDS=()
for test in "${TESTS[@]}"; do
    "./$test" > "$OUT/$test" 2>&1 &
    PIDS+=($!)
done
FAILED=0
for i in "${!TESTS[@]}"; do
    if wait "${PIDS[$i]}"; then result="通过 / passed"; else result="失败 / FAILED"; FAILED=1; fi
    echo "==> ${TESTS[$i]}: $result"
    cat "$OUT/${TESTS[$i]}"
done
exit $FAILED

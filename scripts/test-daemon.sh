#!/bin/bash
# 用 --dry-run 运行真正的后台服务，模拟电量、温度和合盖，检查它会执行哪些电源命令。不修改系统设置。
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_BUILD=$(mktemp -d "${TMPDIR:-/tmp}/macminimode-daemon-tests.XXXXXX")
PID=
stop() {
    if [ -n "$PID" ]; then
        kill "$PID" 2>/dev/null || true
        wait "$PID" 2>/dev/null || true
        PID=
    fi
}
trap 'stop; rm -rf "$TEST_BUILD"' EXIT

# --dry-run 不启动 XPC 服务，签名要求随便填一个。
echo 'let clientRequirement = "never"' > "$TEST_BUILD/ClientRequirement.swift"
swiftc Sources/daemon/*.swift Sources/shared/*.swift "$TEST_BUILD/ClientRequirement.swift" -o "$TEST_BUILD/moded"

LOG=$TEST_BUILD/log
SIM=$TEST_BUILD/sim
PREFIX=com.macminimode.dryrun
AWAKE="pmset -a disablesleep 1"
ASLEEP="pmset -a disablesleep 0"
SLEEPNOW="pmset sleepnow"
LOCK="pmset displaysleepnow"

fail() {
    echo "FAIL: $1" >&2
    cat "$LOG" >&2
    exit 1
}
set_state() { # 整个替换，服务不会读到写了一半的文件
    printf '%s\n' "$@" > "$SIM.new"
    mv "$SIM.new" "$SIM"
}
start() {
    stop
    : > "$LOG"
    MARK=0
    "$TEST_BUILD/moded" -AppleLanguages "(en)" --dry-run --log-file="$LOG" --simulate-file="$SIM" --tick=0.2 --heat-grace=2 &
    PID=$!
    expect "started" "the service did not start"
}
mode() { notifyutil -p "$PREFIX.set-$1"; }
# 等 MARK 之后出现这一行，再把 MARK 移到它后面，保证先后顺序。
expect() {
    local hit
    for _ in $(seq 100); do
        hit=$(tail -n "+$((MARK + 1))" "$LOG" | grep -nF -- "$1" | head -n 1 | cut -d: -f1 || true)
        if [ -n "$hit" ]; then
            MARK=$((MARK + hit))
            return
        fi
        sleep 0.1
    done
    fail "$2"
}
# 接下来的 $3 秒（默认 1 秒）内不能出现。
never() {
    sleep "${3:-1}"
    if tail -n "+$((MARK + 1))" "$LOG" | grep -qF -- "$1"; then fail "$2"; fi
}
shows() {
    [ "$(notifyutil -g "$PREFIX.safeguard" | awk '{print $2}')" = "$1" ] || fail "the app would show the wrong warning, expected $1"
}
COOL="thermal=nominal"

set_state power=ac battery=80 $COOL lid=open locked=no
start
expect "$AWAKE" "Automatic must keep the Mac awake on AC power"
set_state power=battery battery=80 $COOL lid=closed locked=yes
expect "$ASLEEP" "Automatic must allow sleep on battery"
expect "$SLEEPNOW" "a closed Mac must go to sleep when unplugged"
mode off
set_state power=ac battery=80 $COOL lid=open locked=no
never "$AWAKE" "Always Off must stay off on AC power"
echo "PASS: Automatic follows the power adapter, Always Off stays off"

set_state power=ac battery=80 $COOL lid=open locked=no
start
expect "$AWAKE" "the mode did not turn on"
set_state power=ac battery=80 $COOL lid=closed locked=no
expect "$LOCK" "the service must lock when the app has not"
never "$LOCK" "must lock only once per closing"
set_state power=ac battery=80 $COOL lid=open locked=no
sleep 0.6
set_state power=ac battery=80 $COOL lid=docked locked=yes
never "$LOCK" "must not touch the display when already locked"
echo "PASS: the service locks a closed, unlocked Mac once"

set_state power=battery battery=21 $COOL lid=closed locked=yes
start
mode on
expect "$AWAKE" "Always On must keep the Mac awake at 21%"
set_state power=battery battery=20 $COOL lid=closed locked=yes
expect "$ASLEEP" "must allow sleep at 20%"
shows 2
expect "$SLEEPNOW" "a closed Mac must go to sleep at 20%"
set_state power=battery battery=24 $COOL lid=closed locked=yes
never "$AWAKE" "must not resume below 25%"
set_state power=battery battery=25 $COOL lid=closed locked=yes
expect "$AWAKE" "must resume at 25%"
shows 0
set_state power=battery battery=10 $COOL lid=closed locked=yes
expect "$ASLEEP" "must cut off again"
set_state power=ac battery=10 $COOL lid=closed locked=yes
expect "$AWAKE" "must resume when plugged in"
echo "PASS: battery cutoff at 20%, resumes at 25% or when plugged in"

set_state power=ac battery=80 $COOL lid=closed locked=yes
start
expect "$AWAKE" "the mode did not turn on"
set_state power=ac battery=80 thermal=serious lid=closed locked=yes
expect "running hot" "must warn first"
sleep 0.3
shows 1
expect "$ASLEEP" "must allow sleep when it stays hot"
shows 3
expect "$SLEEPNOW" "a closed, hot Mac must go to sleep"
set_state power=ac battery=80 $COOL lid=closed locked=yes
never "$AWAKE" "must not resume with the lid still closed"
set_state power=ac battery=80 $COOL lid=open locked=yes
expect "$AWAKE" "must resume once cool with the lid open"
set_state power=ac battery=80 thermal=serious lid=open locked=yes
expect "running hot" "must warn again"
set_state power=ac battery=80 thermal=fair lid=open locked=yes
never "$ASLEEP" "a short hot spell must not cut off" 3
set_state power=ac battery=80 thermal=critical lid=docked locked=yes
expect "$ASLEEP" "critical heat must cut off"
never "$SLEEPNOW" "must not force sleep with an external display" 3
set_state power=ac battery=80 $COOL lid=docked locked=yes
expect "$AWAKE" "with an external display, cooling down is enough"
echo "PASS: heat warns, cuts off, and resumes only when safe"

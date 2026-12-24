#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d /tmp/dynamicisland-awake.XXXXXX)"
trap 'rm -rf "$work"' EXIT
swiftc -module-cache-path /tmp/DynamicIslandSwiftCache \
    DynamicIslandV2/Modules/Awake/AwakeController.swift \
    DynamicIslandV2/Modules/Shelf/{DownloadMonitor,PartialDownloadWatcher}.swift \
    Tests/AwakeDownloadChecks.swift -o "$work/check"
"$work/check"

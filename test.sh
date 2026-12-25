#!/bin/sh
set -e
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 5 Sources/Core.swift Sources/Language.swift Sources/Processes.swift Sources/SmartClean.swift Sources/Sensors.swift Tests/main.swift -o build/tests
build/tests

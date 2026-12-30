#!/bin/bash
# Drives the real menu, popup and Preferences. Windows open for about a minute: leave the Mac alone meanwhile.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -o build/uitest $(ls Sources/*.swift | grep -v '/main.swift') Tests/ui/main.swift
build/uitest 2>&1 | grep -v sandbox_extension

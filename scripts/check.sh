#!/bin/sh
# Compiles and runs the checks on made-up sessions. Never touches real ones.
set -e
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -parse-as-library -o build/checks Sources/Core/*.swift Checks/checks.swift
exec build/checks

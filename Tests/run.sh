#!/bin/bash
# Compile the real editing and rendering code against Apple's Catalyst frameworks.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d "${TMPDIR:-/tmp}/lively-checks.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
sdk="$(xcrun --sdk macosx --show-sdk-path)"
support="$sdk/System/iOSSupport"
sources=()
while IFS= read -r -d '' source; do
    sources+=("$source")
done < <(find Lively -name '*.swift' ! -name 'LivelyApp.swift' -print0)
xcrun swiftc -parse-as-library -target "$(uname -m)-apple-ios17.0-macabi" \
    -sdk "$sdk" -F "$support/System/Library/Frameworks" \
    -I "$support/usr/include" -L "$support/usr/lib" \
    -module-cache-path "$scratch/ModuleCache" \
    "${sources[@]}" Tests/StudioChecks.swift -o "$scratch/checks"
TMPDIR="$scratch/" "$scratch/checks" "$scratch"

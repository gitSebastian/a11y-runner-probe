#!/bin/bash
# build.sh <build dir> -- compiles Probe.swift to <build dir>/SettingsBlueProbe.
# One deprecation warning (SwitchToggleStyle(tint:)) is expected.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
out="${1:?build dir}"
mkdir -p "$out"
xcrun swiftc --version
xcrun swiftc -O -o "$out/SettingsBlueProbe" "$here/Probe.swift"
echo "BUILD ok $out/SettingsBlueProbe"

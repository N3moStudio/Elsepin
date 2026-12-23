#!/bin/bash
# Compile the unmodified state machine against deterministic network + engine fixtures on Linux.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sed -e '/^import Combine$/d' -e '/^import Network$/d' Elsepin/Support/SetupConnectionModel.swift > "$work/Model.swift"
swiftc -swift-version 5 -parse-as-library scripts/phone-link-check/SetupScenarios.swift "$work/Model.swift" \
  Shared/ConnectionDoctor.swift Shared/SetupReadiness.swift -o "$work/cases"
"$work/cases"

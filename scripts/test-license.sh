#!/bin/bash
set -euo pipefail
project_root="$(cd "$(dirname "$0")/.." && pwd)"
test_dir="$(mktemp -d)"
trap 'rm -rf "$test_dir"' EXIT
xcrun swiftc -module-cache-path "$test_dir/module-cache" \
  "$project_root/FolderBeacon-Mac/Core/License/LicensePolicy.swift" \
  "$project_root/FolderBeacon-Mac/Core/License/LicenseToken.swift" \
  "$project_root/FolderBeacon-Mac/Core/License/LicenseKeychain.swift" \
  "$project_root/tests/LicensePolicyTests.swift" -o "$test_dir/tests"
"$test_dir/tests"

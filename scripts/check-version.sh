#!/usr/bin/env bash
# The SDK's version (NiioChat.version) must match the tag being released ($1).
set -euo pipefail
cd "$(dirname "$0")/.."

have="$(sed -n 's/.*public static let version = "\(.*\)".*/\1/p' Sources/NiioChat/NiioChat.swift)"
want="${1:-$have}"
if [ "$have" != "$want" ]; then
  echo "::error file=Sources/NiioChat/NiioChat.swift::NiioChat.version is '$have', expected '$want'"
  exit 1
fi
echo "Version is $want"

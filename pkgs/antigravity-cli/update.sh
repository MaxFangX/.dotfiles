#!/usr/bin/env nix
#!nix shell nixpkgs#bash nixpkgs#curl nixpkgs#jq --command bash
# shellcheck shell=bash

set -euo pipefail

BASE_URL="https://storage.googleapis.com/antigravity-public/antigravity-cli"
VERSION="$(curl -fsSL "$BASE_URL/latest")"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Upstream's manifest pins each platform's tarball url and sha512, so
# there is nothing to prefetch. jq reformats the manifest, and rejects a
# truncated or non-JSON response before it can overwrite manifest.json.
MANIFEST="$(curl -fsSL "$BASE_URL/$VERSION/manifest.json" | jq -e .)"
printf '%s\n' "$MANIFEST" > "$SCRIPT_DIR/manifest.json"

echo "Updated manifest.json to v$VERSION"

#!/usr/bin/env nix
#!nix shell nixpkgs#bash nixpkgs#curl nixpkgs#jq nixpkgs#nix --command bash
# shellcheck shell=bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCES_FILE="$SCRIPT_DIR/sources.json"
RELEASES="https://github.com/earendil-works/pi/releases"

# Fetch latest version from GitHub releases
VERSION=$(
  curl -s \
    "https://api.github.com/repos/earendil-works/pi/releases/latest" \
    | jq -r '.tag_name | ltrimstr("v")'
)
echo "Latest version: $VERSION" >&2

url() {
  echo "$RELEASES/download/v${VERSION}/pi-$1.tar.gz"
}

prefetch_hash() {
  echo "Prefetching $1..." >&2
  nix store prefetch-file "$(url "$1")" --json | jq -r '.hash'
}

X86_64_HASH=$(prefetch_hash "linux-x64")
AARCH64_LINUX_HASH=$(prefetch_hash "linux-arm64")
DARWIN_HASH=$(prefetch_hash "darwin-arm64")

jq -n \
  --arg version "$VERSION" \
  --arg x86_64_url "$(url "linux-x64")" \
  --arg x86_64_hash "$X86_64_HASH" \
  --arg aarch64_linux_url "$(url "linux-arm64")" \
  --arg aarch64_linux_hash "$AARCH64_LINUX_HASH" \
  --arg darwin_url "$(url "darwin-arm64")" \
  --arg darwin_hash "$DARWIN_HASH" \
  '{
    version: $version,
    "x86_64-linux": { url: $x86_64_url, hash: $x86_64_hash },
    "aarch64-linux": {
      url: $aarch64_linux_url,
      hash: $aarch64_linux_hash
    },
    "aarch64-darwin": { url: $darwin_url, hash: $darwin_hash }
  }' > "$SOURCES_FILE"

echo "Updated $SOURCES_FILE to version $VERSION"

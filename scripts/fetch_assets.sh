#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ASSET_DIR="$ROOT/assets/characters"
mkdir -p "$ASSET_DIR"
# CC0 fictional footballer asset, pinned to immutable upstream commit.
BASE="https://raw.githubusercontent.com/ArjunD717/Web-Based-Football-Game/24f26bcd29d09d375867f1f9174e2d7bedf12dbb/assets/characters"
fetch() {
  local name="$1" expected="$2"
  local target="$ASSET_DIR/$name"
  if [[ -s "$target" ]] && [[ "$(wc -c < "$target" | tr -d ' ')" == "$expected" ]]; then
    echo "Asset already valid: $name"
    return
  fi
  curl --fail --location --retry 4 --retry-delay 2 --connect-timeout 20 "$BASE/$name" --output "$target"
  local actual
  actual="$(wc -c < "$target" | tr -d ' ')"
  if [[ "$actual" != "$expected" ]]; then
    echo "Unexpected size for $name: $actual (expected $expected)" >&2
    exit 1
  fi
}
fetch "player-01-match.glb" "1111124"
fetch "player-01-low.glb" "923976"
fetch "player-01.glb" "1591088"
curl --fail --location --retry 4 "https://raw.githubusercontent.com/ArjunD717/Web-Based-Football-Game/24f26bcd29d09d375867f1f9174e2d7bedf12dbb/assets/README.md" --output "$ASSET_DIR/SOURCE_AND_LICENSE.md"
echo "Football Rivals character assets ready."

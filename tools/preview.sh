#!/bin/bash
# Render a view offscreen BEFORE it goes near the Touch Bar.
#   bash tools/preview.sh sky [out.png]
# Compiles src/*.swift (minus main.swift) with tools/preview/<name>.swift as the
# entry point. Each harness renders through BOTH a bottom-up and a top-down host
# and compares the pixels: NSButton-based views are top-down on the real bar, and
# a harness that only draws bottom-up hides orientation bugs (v1.8's sky shipped
# upside down because the first preview did exactly that).
set -e
HERE="$(cd "$(dirname "$0")/.." && pwd)"
NAME="${1:?usage: preview.sh <name> [out.png]}"
OUT="${2:-/tmp/loulou-preview-$NAME.png}"
TMP="$(mktemp -d)"
cp "$HERE/tools/preview/$NAME.swift" "$TMP/main.swift"
FILES=()
for f in "$HERE"/src/*.swift; do [ "$(basename "$f")" = "main.swift" ] || FILES+=("$f"); done
swiftc -o "$TMP/preview" "$TMP/main.swift" "${FILES[@]}" -framework Cocoa -framework IOKit
"$TMP/preview" "$OUT"
rm -rf "$TMP"

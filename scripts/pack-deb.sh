#!/bin/bash
set -euo pipefail
ROOT="$1"; CONTROL="$2"; OUT="$3"
TMP=$(mktemp -d)
grep -v '^$' "$CONTROL" > "$TMP/control"
SIZE=$(du -sk "$ROOT" | cut -f1)
echo "Installed-Size: $SIZE" >> "$TMP/control"
tar -czf "$TMP/control.tar.gz" -C "$TMP" control
tar -czf "$TMP/data.tar.gz" -C "$ROOT" .
echo "2.0" > "$TMP/debian-binary"
rm -f "$OUT"
ar rcs "$OUT" "$TMP/debian-binary" "$TMP/control.tar.gz" "$TMP/data.tar.gz"
rm -rf "$TMP"

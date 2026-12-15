#!/usr/bin/env bash
# Build the release binary and a small, reproducible source/docs tarball.
#
# Usage: ./scripts/package-release.sh [output-dir]
#   default output-dir: ./dist
#
# The archive contains the release binary, README, manual, changelog, and
# license.  It does not contain the folder images or the compiler.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../toolchain.env
source "$ROOT/toolchain.env"

VERSION="$(sed -n 's/^version = "\(.*\)"/\1/p' "$ROOT/package.toml" | head -n1)"
OUT="${1:-$ROOT/dist}"
NAME="peektea-$VERSION-linux-x86_64"
STAGE="$OUT/$NAME"

[ -x "$MTC_BIN" ] || {
    echo "package-release: compiler not executable: $MTC_BIN" >&2
    exit 1
}
[ -n "$VERSION" ] || {
    echo "package-release: cannot read the version from package.toml" >&2
    exit 1
}

mkdir -p "$OUT"
rm -rf "$STAGE"
mkdir -p "$STAGE"

echo "building peektea $VERSION with $("$MTC_BIN" version)"
(
    cd "$ROOT"
    "$MTC_BIN" build . --profile release -o "$STAGE/peektea"
)
chmod 755 "$STAGE/peektea"
rm -f "$STAGE/peektea.mtdbg.json"
cp "$ROOT/README.md" "$ROOT/MANUAL.md" "$ROOT/CHANGELOG.md" "$ROOT/LICENSE" "$STAGE/"

tar -C "$OUT" -czf "$OUT/$NAME.tar.gz" "$NAME"
(
    cd "$OUT"
    sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256"
)

echo "packaged $OUT/$NAME.tar.gz"
cat "$OUT/$NAME.tar.gz.sha256"

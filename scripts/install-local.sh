#!/usr/bin/env bash
# Build PeekTea and link it into ~/.local/bin so it can open any folder:
#
#   ./scripts/install-local.sh
#   peektea ~/Pictures/some-folder
#
# The binary is versioned under ~/.local/opt/peektea/<version>/; the ~/.local/bin
# symlink is repointed on each run.  Override the locations with PEEKTEA_PREFIX
# and PEEKTEA_BIN_DIR.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../toolchain.env
source "$ROOT/toolchain.env"

PREFIX="${PEEKTEA_PREFIX:-$HOME/.local/opt/peektea}"
BIN_DIR="${PEEKTEA_BIN_DIR:-$HOME/.local/bin}"
VERSION="$(sed -n 's/^version = "\(.*\)"/\1/p' "$ROOT/package.toml" | head -n1)"

[ -x "$MTC_BIN" ] || {
    echo "install-local: compiler not executable: $MTC_BIN" >&2
    exit 1
}
[ -n "$VERSION" ] || {
    echo "install-local: cannot read the version from package.toml" >&2
    exit 1
}

DEST="$PREFIX/$VERSION/peektea"
mkdir -p "$PREFIX/$VERSION" "$BIN_DIR"

echo "building peektea $VERSION with $("$MTC_BIN" version)"
(
    cd "$ROOT"
    "$MTC_BIN" build . --profile release -o "$DEST"
)
chmod 755 "$DEST"
ln -sfn "$DEST" "$BIN_DIR/peektea"

echo "installed $DEST"
echo "linked   $BIN_DIR/peektea"
"$BIN_DIR/peektea" --version

case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) echo "install-local: add $BIN_DIR to PATH to run 'peektea' directly" ;;
esac

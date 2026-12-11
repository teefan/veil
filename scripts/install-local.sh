#!/usr/bin/env bash
# Build Veil and link it into ~/.local/bin so it can open any folder:
#
#   ./scripts/install-local.sh
#   veil ~/Pictures/some-folder
#
# The binary is versioned under ~/.local/opt/veil/<version>/; the ~/.local/bin
# symlink is repointed on each run.  Override the locations with VEIL_PREFIX
# and VEIL_BIN_DIR.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../toolchain.env
source "$ROOT/toolchain.env"

PREFIX="${VEIL_PREFIX:-$HOME/.local/opt/veil}"
BIN_DIR="${VEIL_BIN_DIR:-$HOME/.local/bin}"
VERSION="$(sed -n 's/^version = "\(.*\)"/\1/p' "$ROOT/package.toml" | head -n1)"

[ -x "$MTC_BIN" ] || {
    echo "install-local: compiler not executable: $MTC_BIN" >&2
    exit 1
}
[ -n "$VERSION" ] || {
    echo "install-local: cannot read the version from package.toml" >&2
    exit 1
}

DEST="$PREFIX/$VERSION/veil"
mkdir -p "$PREFIX/$VERSION" "$BIN_DIR"

echo "building veil $VERSION with $("$MTC_BIN" version)"
(
    cd "$ROOT"
    "$MTC_BIN" build . --profile release -o "$DEST"
)
chmod 755 "$DEST"
ln -sfn "$DEST" "$BIN_DIR/veil"

echo "installed $DEST"
echo "linked   $BIN_DIR/veil"
"$BIN_DIR/veil" --version

case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) echo "install-local: add $BIN_DIR to PATH to run 'veil' directly" ;;
esac

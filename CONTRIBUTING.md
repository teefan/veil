# Contributing to PeekTea

Thanks for helping. PeekTea is a small, privacy-first image viewer written in
Milk Tea, a compiler that emits C. The reveal lifecycle is the product, so
changes that weaken it need an explicit design discussion first.

## Before you start

- Read [`README.md`](README.md), [`design/privacy-model.md`](design/privacy-model.md),
  and [`design/architecture.md`](design/architecture.md).
- The core rule is architectural: while browsing, only tiny mosaic textures may
  be resident. A full-resolution texture exists only during a deliberate,
  double-pressed, held reveal. Do not add a thumbnail cache, viewing history,
  automatic recent-folder list, network code, or telemetry.
- Keep the layer direction one-way: `main -> app -> ui/media -> model -> core`.
  `core/` is pure, `media/` owns textures, `ui/` does not open files, and `app/`
  maps decisions to texture operations.

## Toolchain

PeekTea is pinned to Milk Tea 0.34.6 in [`toolchain.env`](toolchain.env). Install
the compiler from the public
[v0.34.6 release](https://github.com/teefan/mt-lang/releases/tag/v0.34.6):

```bash
curl -LO https://github.com/teefan/mt-lang/releases/download/v0.34.6/mtc-0.34.6-linux-x86_64.tar.gz
tar -xzf mtc-0.34.6-linux-x86_64.tar.gz
./mtc-0.34.6-linux-x86_64/install.sh
```

The compiler needs glibc 2.38+, zlib (`libz.so.1`), and OpenSSL 3
(`libssl.so.3`). On Arch/Manjaro, install `openssl-3`; those distros default
to OpenSSL 4.

Put `mtc` on `PATH`, or point `MTC_BIN` at it:

```bash
export MTC_BIN="$HOME/.local/opt/mtc/0.34.6/bin/mtc"
./scripts/check-toolchain.sh
```

The check runs `mtc check -Werror`, lint, format, the in-language tests, a build,
and a hidden-window smoke when a display is available. For UI changes, also run:

```bash
./scripts/ui-tour.sh /tmp/peektea-ui-tour
```

The tour never maps a window and writes only to its own `XDG_STATE_HOME`, so it
is safe on a live desktop.

## Upstream first

PeekTea dogfoods Milk Tea. If the app exposes a real gap in the compiler or `std/`:

1. Reproduce it with a minimal case.
2. Fix it in the sibling `mt-lang` checkout with a regression test, release it,
   and publish the artifact.
3. Move `toolchain.env` to the new version and commit hash.
4. Re-run the toolchain check and the UI tour.
5. Record the finding and resolution in [`design/mt-dogfooding.md`](design/mt-dogfooding.md).

Do not fork, vendor, or silently work around a fixable upstream defect. If a
finding is real but not sensible to fix upstream, document the workaround.

## Pull requests

- Keep `mtc check src/main.mt -Werror`, `mtc lint src tests`,
  `mtc format src tests --check`, and `mtc test tests` clean.
- Add a test for every new pure rule; add or update a tour case for every new
  texture-lifetime or input path.
- Update the relevant design document and the README module table when a module
  or contract changes. Update [`MANUAL.md`](MANUAL.md) when user-facing behavior,
  key bindings, or on-screen text changes, and add a [`CHANGELOG.md`](CHANGELOG.md)
  entry for a release.
- Keep comments and docs in the present tense and free of local absolute paths,
  handoff notes, or private machine details.
- Do not commit generated screenshots unless you are intentionally refreshing
  `docs/`; run the tour and compare its output before changing committed
  screenshots.

## License

By contributing, you agree that your contribution is licensed under the
[MIT License](LICENSE).

## Releasing

1. Bump `package.toml` and `src/version.mt`.
2. Update `CHANGELOG.md`, the manual, and the screenshots.
3. Run `./scripts/check-toolchain.sh` and the hidden-window tour.
4. Run `./scripts/package-release.sh` and attach the tarball and checksum to a
   GitHub release.

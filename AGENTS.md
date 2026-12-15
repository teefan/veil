# PeekTea project rules

## Upstream first

PeekTea is a first-party Milk Tea dogfooding project. When the app exposes a real
gap in `mt-lang` or `std/`:

1. Reproduce it with a minimal case and decide whether it is **verifiable** and
   **sensible to fix upstream**. A missing vendored build feature, a miscompile,
   or a missing standard-library capability is upstream work, not something to
   paper over in the app.
2. Fix it in the sibling `mt-lang` checkout with a regression test.
3. Bump the compiler version correctly, run the release gates, build the
   artifact, commit, push, tag, and publish the release.
4. Move `toolchain.env` in this repo to the new version and commit hash, then
   re-run `./scripts/check-toolchain.sh` and the UI tour.
5. Record the finding and resolution in `design/mt-dogfooding.md`.

Do not fork, vendor, or silently work around a fixable upstream defect. If a
finding is real but not sensible to fix (for example, a third-party lifecycle
quirk with a clean local workaround), document it in `design/mt-dogfooding.md`
instead.

## Release hygiene

- A compiler release is not done until the tag is pushed and the release
  artifact is published.
- A PeekTea change that moves the compiler pin is not done until `check-toolchain`
  and the hidden-window tour pass on the new toolchain.
- Keep the working tree clean after a release: commit and push both repos.

## Public repository hygiene

- Track only source, tests, scripts, docs, screenshots, and the pinned
  `toolchain.env`.
- Do not commit local handoff notes, absolute home paths, private machine
  details, credentials, or generated build output.
- Keep `README.md`, the module table, the test count, and the design documents
  in step with the code.

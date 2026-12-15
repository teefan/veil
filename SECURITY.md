# Security policy

PeekTea is a shoulder-surfing control, not an encryption tool. Its guarantee stops
at screenshots, cameras, OS-level capture, root/debugger access, GPU memory,
swap, core dumps, and the command line itself. The full threat model is in
[`design/privacy-model.md`](design/privacy-model.md); please read it before
reporting a limitation that is already documented there.

## Reporting a vulnerability

Use GitHub's private vulnerability reporting on this repository
(**Security -> Report a vulnerability**) for anything that could:

- leave a full-resolution texture resident outside a held reveal;
- reveal an image after release, focus loss, lease expiry, panic, a source
  switch, or a decoy transition;
- escape the `--root` canonical-path bound during navigation or shelf open;
- crash or corrupt state through a malformed image, folder name, or shelf index;
- write image data, image filenames, or viewing history to disk.

Please do not open a public issue for those reports first.

Mosaic strength, decoded-image resemblance, and the fact that a screenshot taken
before the decoy still shows the screen are documented limits, not
vulnerabilities. Normal issues are welcome for those.

## Scope

The supported build is the pinned Milk Tea toolchain in
[`toolchain.env`](toolchain.env). Reports that reproduce only on a different
compiler or a modified `std/` are still useful, but say so.

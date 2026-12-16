# The shelf

**Status:** implemented in 0.6.2; current release 1.1.2. The shelf is a list of saved
**folders**, not a list of photos. It stores folder paths; the list derives a
short display label and a parent label at runtime. It never stores image paths,
image filenames, thumbnails, pixels, copies, or a viewing history.

## Why folders

Favoriting individual photos would create a curated index of exactly which
images matter, and it would need a second image-level viewer inside PeekTea. A
folder bookmark instead:

- keeps the index coarse: a shoulder-surfer learns which folders were saved,
  not which photos were picked;
- reuses the existing `Library`, navigator, filmstrip, mosaic cache, reveal,
  lease, decoy, and panic paths unchanged;
- survives files being added, removed, or renamed inside the saved folder;
- avoids adding the wrong image while browsing veiled;
- is one explicit action on the folder the user is already looking at.

Opening a bookmark is a normal folder open. The shelf is not a snapshot: the
folder's current contents are what appear.

## Model

```
Viewer.source = folder | shelf
Viewer.shelf  = saved-folder index + selection/scroll + load state
```

The folder library and its selection stay in RAM while the shelf is shown, so
`B` returns to the same folder and position. The shelf has its own selected row
and scroll. A source switch is a texture boundary, not a folder change:

- unload the full texture;
- drop every mosaic;
- force-hide and reset both zoom modes;
- lock reveal with `RevealLock.shelf` until the held input is released;
- reset both double-press latches.

Opening a bookmark scans the folder, replaces the folder library, resets the
folder selection, and enters the viewer if the folder has images (otherwise the
navigator). A failed open keeps the shelf visible and shows a generic inline
error. The folder is opened with the session's `--root` and `--recursive`; a
bookmark outside the root is refused, not silently widened.

## Controls

| Key | Action |
|---|---|
| `V` / top-bar **SAVE** | Save the current folder, or the selected directory row in the navigator |
| `B` | Open/close the shelf; in the shelf it returns to the last folder |
| `Enter` / `Right` | Open the selected saved folder |
| `Backspace` / `Left` | Return to the last folder |
| `Up` / `Down`, Page, Home, End | Move the shelf selection |
| `X` / top-bar **UNSAVE** | Remove the selected folder from the shelf |
| `U` / top-bar **UNDO** | Restore the last removed folder, session-only |
| `D` | Decoy screen |
| `F1` | Help |
| `Esc` / `F12` | Panic quit |

The top bar shows `SHELF` and `SAVE` buttons in folder mode and `FOLDER`,
`UNSAVE`, and `UNDO` buttons in shelf mode; UNSAVE/UNDO appear only when they
can act. The bottom bar repeats `V SAVE FOLDER | B SHELF` in folder mode
and `ENTER OPEN | X UNSAVE | U UNDO` in the shelf, so the actions are visible
without opening help. The shelf header shows `SHELF`, the folder count, the inline
error, and the folder rows. Row labels are the folder's final path component plus a short
parent-component label for disambiguation; the absolute path is never drawn.

## File format

Default path: `$XDG_STATE_HOME/veil/shelf` (or
`$HOME/.local/state/veil/shelf`). `--shelf-file PATH` overrides it;
`--no-shelf` disables reading and writing. The file is plain ASCII:

```text
veil-shelf 1
f /home/user/Pictures/2024
f /home/user/Pictures/Gia%20%C4%91%C3%ACnh
```

- One header line, then one `f ` line per canonical absolute folder path.
- Bytes outside `[A-Za-z0-9._~/-]` are percent-encoded from their UTF-8 bytes;
  `%` itself is encoded, so decoding is unambiguous.
- Duplicate paths collapse to the first occurrence.
- A malformed line, a non-absolute path, invalid UTF-8, a NUL, or an unknown
  version is a read-only error. The app never rewrites a file it could not
  parse.
- `missing` is a runtime flag from one `is_directory` check at load time. It is
  not written, never auto-pruned, and a removed USB drive can come back.

A damaged, newer, or oversized index (over 4 MiB) is a read-only error: the app
never rewrites a file it could not parse, and it rejects the oversized file
before reading it into memory.

Saving renders the whole index, writes a `.shelf-*.tmp` file in the same
directory, sets it to `0600` (best effort), and renames it over the index. A
failed write leaves the previous file intact, and the app rolls its in-memory
mutation back. The rename is atomic against a process crash, but the file and
directory are not fsynced, so a power loss can lose the newest mutation; the
previous file remains valid. Viewing the shelf, opening a folder, entering the
decoy, and panicking never write.

No categories are exposed in 1.1.2. The file is deliberately versioned so flat
category tags can be added later without a path-list migration.

## Privacy delta

New at-rest value: folder paths and the short parent names derived from them.
No image data. The index is written `0600`; the file is not encrypted and is
readable by the same user (and root). Use full-disk encryption, or point
`--shelf-file` at an encrypted volume, when at-rest metadata matters.

On screen, shelf folder names are the same class of metadata as navigator folder
names. The decoy covers the shelf; panic exits. Neither erases the index. The
shelf never shows image filenames or the absolute path, and it is never populated
by viewing.

The shelf is not a backup and not a copy:

- moving or renaming a saved folder breaks its bookmark (the row is marked
  `MISSING`; remove it with `X`);
- changing the contents of a saved folder changes what opens;
- deleting a photo inside the folder deletes it everywhere; the shelf only
  remembers the folder.

## Texture audit additions

| State | Full textures | Mosaic textures |
|---|---|---|
| Shelf list | 0 | 0 |
| Folder -> shelf switch | 0 | 0, dropped |
| Shelf -> folder switch | 0 | 0 until the viewer reloads |
| Shelf -> open bookmark | 0 | loaded by the normal viewer |
| Shelf -> decoy/panic | 0 | 0, dropped |

The hidden-window smoke adds `shelf_folders`, `shelf_writes`, and `shelf_error`.
The tour pins zero writes for every read-only shelf action, balances the one
full load/unload when a bookmark is revealed, and checks that a damaged index is
left byte-for-byte unchanged.

## Deliberate limits

- No per-image favorites. Save the folder, or move the photo into its own
  folder. A future optional image-pin layer can reuse the same source switch.
- No folder relinking when a path moves. A content hash or an inode match is a
  later feature, not part of a path bookmark.
- No nested categories in 1.1.2. Flat tags are the planned next step.
- Multiple PeekTea instances are last-write-wins. The index is tiny and writes only
  on an explicit mutation; a lock or mtime check can be added if that becomes
  real usage.
- No plaintext copies and no encryption claim. A preservation copy or encrypted
  container is a separate design with its own threat model.

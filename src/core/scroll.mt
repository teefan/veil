## Filmstrip scroll arithmetic, kept pure for tests.

## Keep `selected` visible in a window of `rows` items starting at `first`.
## Returns the new first visible index, clamped to the valid range.
public function ensure_visible(first: int, selected: int, rows: int, count: int) -> int:
    if count <= 0 or rows <= 0:
        return 0
    var start = first
    var max_first = count - rows
    if max_first < 0:
        max_first = 0
    if start > max_first:
        start = max_first
    if start < 0:
        start = 0
    if selected < start:
        start = selected
    if selected >= start + rows:
        start = selected - rows + 1
    if start > max_first:
        start = max_first
    if start < 0:
        start = 0
    return start


## Clamp a selection into [0, count).  An empty library returns -1.
public function clamp_selection(selected: int, count: int) -> int:
    if count <= 0:
        return -1
    if selected < 0:
        return 0
    if selected >= count:
        return count - 1
    return selected

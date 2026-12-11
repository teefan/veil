## Filmstrip scroll arithmetic, kept pure for tests.

## Keep `selected` visible in a window of `visible_rows` items starting at
## `scroll_first`.  Returns the new first visible index, clamped to the range.
public function ensure_visible(
    scroll_first: int,
    selected: int,
    visible_rows: int,
    count: int,
) -> int:
    if count <= 0 or visible_rows <= 0:
        return 0
    var start = scroll_first
    var max_first_index = count - visible_rows
    if max_first_index < 0:
        max_first_index = 0
    if start > max_first_index:
        start = max_first_index
    if start < 0:
        start = 0
    if selected < start:
        start = selected
    if selected >= start + visible_rows:
        start = selected - visible_rows + 1
    if start > max_first_index:
        start = max_first_index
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

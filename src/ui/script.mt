## Frame-scripted input and screenshot driver for hidden-window UI runs.
##
## Set `MT_VEIL_UI_SCRIPT` to a semicolon-separated command list and the app uses
## this driver instead of the OS pointer/keyboard.  `main` sets
## `FLAG_WINDOW_HIDDEN` first, so a tour never maps a window or takes focus.
##
## Commands, keyed by displayed frame (0-based):
##
##   <frame> key space 1          key down (1) or up (0)
##   <frame> key escape 1
##   <frame> key left 1
##   <frame> key right 1
##   <frame> key up 1
##   <frame> key down 1
##   <frame> key home 1
##   <frame> key end 1
##   <frame> key page_up 1
##   <frame> key page_down 1
##   <frame> key f1 1
##   <frame> key f12 1
##   <frame> key m 1
##   <frame> move <x> <y>         pointer position in window coordinates
##   <frame> left <0|1>           left mouse button
##   <frame> wheel <x> <y>        wheel delta for this frame
##   <frame> shot <path>          screenshot after this frame is drawn
##   <frame> quit                 ask `std.app` to exit after this frame
##
## Example:
##
##   MT_VEIL_UI_SCRIPT="4 key space 1;20 shot /tmp/veil.png;24 key space 0"

import std.app as sapp
import std.env as env
import std.input as inp
import std.libc as libc
import std.raylib as rl
import std.str as text

public const MAX_COMMANDS: int = 160

public enum Op: ubyte
    key = 0
    move = 1
    left = 2
    wheel = 3
    shot = 4
    quit = 5

public enum Key: ubyte
    space = 0
    escape = 1
    left = 2
    right = 3
    up = 4
    down = 5
    home = 6
    end = 7
    page_up = 8
    page_down = 9
    f1 = 10
    f12 = 11
    m = 12

public const KEY_COUNT: int = 13

public struct KeyBinding:
    name: str
    key: Key
    code: rl.KeyboardKey

const KEYS: array[KeyBinding, 13] = array[KeyBinding, 13](
    KeyBinding(name = "space", key = Key.space, code = rl.KeyboardKey.KEY_SPACE),
    KeyBinding(name = "escape", key = Key.escape, code = rl.KeyboardKey.KEY_ESCAPE),
    KeyBinding(name = "left", key = Key.left, code = rl.KeyboardKey.KEY_LEFT),
    KeyBinding(name = "right", key = Key.right, code = rl.KeyboardKey.KEY_RIGHT),
    KeyBinding(name = "up", key = Key.up, code = rl.KeyboardKey.KEY_UP),
    KeyBinding(name = "down", key = Key.down, code = rl.KeyboardKey.KEY_DOWN),
    KeyBinding(name = "home", key = Key.home, code = rl.KeyboardKey.KEY_HOME),
    KeyBinding(name = "end", key = Key.end, code = rl.KeyboardKey.KEY_END),
    KeyBinding(name = "page_up", key = Key.page_up, code = rl.KeyboardKey.KEY_PAGE_UP),
    KeyBinding(
        name = "page_down", key = Key.page_down, code = rl.KeyboardKey.KEY_PAGE_DOWN
    ),
    KeyBinding(name = "f1", key = Key.f1, code = rl.KeyboardKey.KEY_F1),
    KeyBinding(name = "f12", key = Key.f12, code = rl.KeyboardKey.KEY_F12),
    KeyBinding(name = "m", key = Key.m, code = rl.KeyboardKey.KEY_M),
)

public struct Command:
    frame: int
    op: Op
    key: Key
    down: bool
    x: int
    y: int
    path: str

public struct Script:
    active: bool
    count: int
    commands: array[Command, MAX_COMMANDS]


extending Script:
    public function shot_at(frame: int) -> Option[str]:
        for i in 0..this.count:
            let command = this.commands[i]
            if command.op == Op.shot and command.frame == frame:
                return Option[str].some(value = command.path)
        return Option[str].none

## Parsed script installed by `start_from_env` or `use`.
var current: Script
var frame_index: int = 0
var held: array[bool, 13]
var pointer_x: int = 0
var pointer_y: int = 0
var left_down: bool = false
var wheel_x: int = 0
var wheel_y: int = 0


function reset() -> void:
    current = Script()
    frame_index = 0
    pointer_x = 0
    pointer_y = 0
    left_down = false
    wheel_x = 0
    wheel_y = 0
    for i in 0..KEY_COUNT:
        held[i] = false


## Install a script without reading the environment.  Used by tests.
public function use(source_text: str) -> bool:
    reset()
    current = parse(source_text)
    current.active = current.count > 0
    return current.active


## Read `MT_VEIL_UI_SCRIPT` and install it.  Returns true when a script is active.
public function start_from_env() -> bool:
    reset()
    match env.get("MT_VEIL_UI_SCRIPT"):
        Option.some as value:
            return use(value.value)
        Option.none:
            return false


public function active() -> bool:
    return current.active


## The screenshot requested for this displayed frame, if any.
public function shot_at(frame: int) -> Option[str]:
    return current.shot_at(frame)


## Fill the snapshot from the script at the current frame, then advance.
public function latch(snapshot: ref[inp.InputSnapshot], dt: double) -> void:
    let _ = dt
    snapshot.begin_frame()
    for i in 0..current.count:
        let command = current.commands[i]
        if command.frame != frame_index:
            continue
        match command.op:
            Op.key:
                held[int<-command.key] = command.down
            Op.move:
                pointer_x = command.x
                pointer_y = command.y
            Op.left:
                left_down = command.down
            Op.wheel:
                wheel_x = command.x
                wheel_y = command.y
            Op.shot:
                let _ = command.path
            Op.quit:
                sapp.request_exit()
    snapshot.set_pointer(float<-pointer_x, float<-pointer_y)
    snapshot.set_mouse_button(0, left_down)
    for i in 0..KEY_COUNT:
        snapshot.set_key(int<-KEYS[i].code, held[i])
    snapshot.set_wheel(float<-wheel_x, float<-wheel_y)
    wheel_x = 0
    wheel_y = 0
    frame_index += 1

# ---------------------------------------------------------------- parsing


struct Scan:
    token: str
    rest: str


function is_space(value: ubyte) -> bool:
    return value == 32 or value == 9 or value == 10 or value == 13 or value == 12


function scan_word(source: str) -> Option[Scan]:
    var start: ptr_uint = 0
    while start < source.len and is_space(source.byte_at(start)):
        start += 1
    if start >= source.len:
        return Option[Scan].none
    var end = start
    while end < source.len and not is_space(source.byte_at(end)):
        end += 1
    var rest_start = end
    while rest_start < source.len and is_space(source.byte_at(rest_start)):
        rest_start += 1
    return Option[Scan].some(value = Scan(
        token = source.slice(start, end - start),
        rest = source.slice(rest_start, source.len - rest_start),
    ))


function down_from(token: str) -> bool:
    return libc.parse_int(token) != 0


function key_from_name(name: str) -> Option[Key]:
    for i in 0..KEY_COUNT:
        if KEYS[i].name.equal(name):
            return Option[Key].some(value = KEYS[i].key)
    return Option[Key].none


function add(script: ref[Script], command: Command) -> void:
    if script.count >= MAX_COMMANDS:
        return
    script.commands[script.count] = command
    script.count += 1


function parse_command(script: ref[Script], source: str) -> void:
    let first = scan_word(source) else:
        return
    let second = scan_word(first.rest) else:
        return
    let frame = libc.parse_int(first.token)
    let op = second.token

    if op.equal("key"):
        let key_word = scan_word(second.rest) else:
            return
        let down_word = scan_word(key_word.rest) else:
            return
        let key = key_from_name(key_word.token) else:
            return
        add(script, Command(
            frame = frame,
            op = Op.key,
            key = key,
            down = down_from(down_word.token),
        ))
        return
    if op.equal("move"):
        let x_word = scan_word(second.rest) else:
            return
        let y_word = scan_word(x_word.rest) else:
            return
        add(script, Command(
            frame = frame,
            op = Op.move,
            x = libc.parse_int(x_word.token),
            y = libc.parse_int(y_word.token),
        ))
        return
    if op.equal("left"):
        let down_word = scan_word(second.rest) else:
            return
        add(
            script,
            Command(frame = frame, op = Op.left, down = down_from(down_word.token)),
        )
        return
    if op.equal("wheel"):
        let x_word = scan_word(second.rest) else:
            return
        let y_word = scan_word(x_word.rest) else:
            return
        add(script, Command(
            frame = frame,
            op = Op.wheel,
            x = libc.parse_int(x_word.token),
            y = libc.parse_int(y_word.token),
        ))
        return
    if op.equal("shot"):
        let path = second.rest.trim_ascii_whitespace()
        if path.len == 0:
            return
        add(script, Command(frame = frame, op = Op.shot, path = path))
        return
    if op.equal("quit"):
        add(script, Command(frame = frame, op = Op.quit))
        return


## Parse a semicolon-separated command list.  Invalid commands are ignored.
function parse(source: str) -> Script:
    var script = Script()
    var rest = source
    while rest.len > 0:
        let semicolon = rest.find_byte(59)
        if semicolon.is_some():
            let index = semicolon.unwrap()
            parse_command(ref_of(script), rest.slice(0, index))
            rest = rest.slice(index + 1, rest.len - index - 1)
        else:
            parse_command(ref_of(script), rest)
            break
    return script

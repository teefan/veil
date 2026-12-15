## The decoy screen: a fake multi-terminal "intrusion" display.
##
## It is pure drawing.  There are no shell commands, no network, and no real
## system data.  The app drops every image texture before this module is drawn,
## so the decoy holds no photo pixels.  The return gestures are handled in
## `app.step`; this module only owns the screen and its animation state.

import app_shell as sapp
import std.raylib as rl
import std.str as text

const DECOY_BG: rl.Color = rl.Color(r = 3, g = 7, b = 4, a = 255)
const DECOY_PANEL: rl.Color = rl.Color(r = 6, g = 14, b = 8, a = 255)
const DECOY_DARK: rl.Color = rl.Color(r = 1, g = 5, b = 2, a = 255)
const DECOY_GREEN: rl.Color = rl.Color(r = 92, g = 255, b = 130, a = 255)
const DECOY_SOFT: rl.Color = rl.Color(r = 170, g = 255, b = 190, a = 255)
const DECOY_DIM: rl.Color = rl.Color(r = 32, g = 96, b = 48, a = 255)
const DECOY_AMBER: rl.Color = rl.Color(r = 255, g = 200, b = 80, a = 255)
const DECOY_RED: rl.Color = rl.Color(r = 255, g = 80, b = 80, a = 255)

## Decoy content is read-only by convention.  It is module `var` storage
## because the renderer reads these tables through `span[str]`, and safe code
## cannot form a span over `const` storage.
var NETWORK_LINES: array[str, 18] = array[str, 18](
    "[nmap] 22/tcp   open  ssh     OpenSSH 8.9",
    "[nmap] 80/tcp   open  http    nginx 1.24",
    "[nmap] 443/tcp  open  ssl/http",
    "[hydra] root:********  ACCEPT",
    "[+] uid=0(root) gid=0(root)",
    "[*] mounting /dev/sda1 ...",
    "[+] shadow copy extracted  1.2 GB",
    "[net] 45.33.32.156 -> 10.0.0.1  1.4 MB/s",
    "[!] ids sensor 0x4f disabled",
    "[+] reverse shell pts/3",
    "[crypt] aes-256-gcm key rotated",
    "[*] scanning 10.0.0.0/24 ...",
    "[!] kernel audit buffer cleared",
    "[+] persistence unit installed",
    "[net] beacon 10.0.0.1:443  12 ms",
    "[*] exfil queue 87%",
    "[+] remote access granted",
    "[!] WARNING: trace detected",
)

var ACCESS_LINES: array[str, 10] = array[str, 10](
    "ACCESS GRANTED  root   10.0.0.1",
    "ACCESS DENIED   admin  10.0.0.7",
    "ACCESS GRANTED  deploy 10.0.0.12",
    "WARN  sudo root  session 3",
    "ACCESS DENIED   guest  10.0.0.99",
    "ACCESS GRANTED  root   10.0.0.1",
    "WARN  ssh key replaced  ~/.ssh/id_rsa",
    "ACCESS GRANTED  backup 10.0.0.21",
    "ACCESS DENIED   vpn    10.0.0.2",
    "ACCESS GRANTED  root   pts/3",
)

var HEX_LINES: array[str, 4] = array[str, 4](
    "0x7f3a  4f 2e 11 00 9a 3c  ..O..<",
    "0x7f40  00 7e 2a ff 10 8b  .~*...",
    "0x7f48  de ad be ef 00 11  ......",
    "0x7f50  41 43 4b 21 20 20  ACK!  ",
)

var PROCESS_LINES: array[str, 6] = array[str, 6](
    "PID   USER   CPU%   COMMAND",
    "  1   root   0.3    systemd",
    "842   root  12.8    payload",
    "901   root   8.1    tunnel",
    "917   root   4.2    exfil",
    "1024  root   2.0    watchdog",
)


## A small LCG plus bounded random walks.  The seed comes from the frame when
## the decoy is entered, so real entries vary while a fixed tour frame stays
## reproducible for screenshots.
struct Animation:
    rng: uint
    seeded: bool
    network_offset: int
    access_offset: int
    network_countdown: int
    access_countdown: int
    cpu: int
    memory: int
    disk: int
    network: int
    bar_countdown: int
    cursor_on: bool
    cursor_countdown: int
    progress: int
    progress_countdown: int

var animation: Animation


## Restart the animation when the decoy is entered or left.  The first draw seeds
## the LCG from the current frame index.
public function reset() -> void:
    animation = Animation()


function next_random() -> uint:
    animation.rng = animation.rng * 1664525u + 1013904223u
    return animation.rng


## A non-negative value in [0, limit).  Casting the whole uint product to int
## would make the remainder negative for half the values, and a negative offset
## becomes a negative array index in the scrolling logs.
function random_below(limit: int) -> int:
    return int<-(next_random() % uint<-limit)


function clamp_int(value: int, low: int, high: int) -> int:
    if value < low:
        return low
    if value > high:
        return high
    return value


function seed_animation(frame_index: int) -> void:
    var seed = uint<-frame_index * 1103515245u + 12345u
    if seed == 0u:
        seed = 0x7F3A5C11u
    animation.rng = seed
    animation.seeded = true
    animation.network_offset = random_below(18)
    animation.access_offset = random_below(10)
    animation.network_countdown = 2 + random_below(10)
    animation.access_countdown = 4 + random_below(14)
    animation.cpu = 40 + random_below(35)
    animation.memory = 45 + random_below(35)
    animation.disk = 12 + random_below(24)
    animation.network = 35 + random_below(45)
    animation.bar_countdown = 2 + random_below(8)
    animation.cursor_on = true
    animation.cursor_countdown = 8 + random_below(24)
    animation.progress = random_below(100)
    animation.progress_countdown = 4 + random_below(18)


function advance_animation() -> void:
    animation.network_countdown -= 1
    if animation.network_countdown <= 0:
        animation.network_offset = (
            animation.network_offset + 1 + random_below(3)
        ) % int<-NETWORK_LINES.as_span().len
        animation.network_countdown = 3 + random_below(16)

    animation.access_countdown -= 1
    if animation.access_countdown <= 0:
        animation.access_offset = (
            animation.access_offset + 1 + random_below(2)
        ) % int<-ACCESS_LINES.as_span().len
        animation.access_countdown = 5 + random_below(18)

    animation.bar_countdown -= 1
    if animation.bar_countdown <= 0:
        animation.cpu = clamp_int(
            animation.cpu + random_below(9) - 4, 28, 98
        )
        animation.memory = clamp_int(
            animation.memory + random_below(9) - 4, 35, 96
        )
        animation.disk = clamp_int(
            animation.disk + random_below(9) - 4, 8, 44
        )
        animation.network = clamp_int(
            animation.network + random_below(11) - 5, 20, 99
        )
        animation.bar_countdown = 2 + random_below(8)

    animation.cursor_countdown -= 1
    if animation.cursor_countdown <= 0:
        animation.cursor_on = not animation.cursor_on
        animation.cursor_countdown = 5 + random_below(30)

    animation.progress_countdown -= 1
    if animation.progress_countdown <= 0:
        if random_below(9) == 0:
            animation.progress = random_below(100)
        else:
            animation.progress = (animation.progress + 1 + random_below(5)) % 100
        animation.progress_countdown = 3 + random_below(18)


public function draw(frame: sapp.Frame) -> void:
    if not animation.seeded:
        seed_animation(frame.index)
    advance_animation()
    let width = frame.width
    let height = frame.height
    rl.clear_background(DECOY_BG)

    draw_top_bar(width)
    let margin = 18
    let top = 56
    let bottom = height - 48
    let left_width = width * 58 / 100
    let gap = 12
    let left = rl.Rectangle(
        x = float<-margin,
        y = float<-top,
        width = float<-left_width,
        height = float<-bottom - top,
    )
    let right_x = margin + left_width + gap
    let right_width = width - right_x - margin
    let top_height = (bottom - top) * 55 / 100
    let system = rl.Rectangle(
        x = float<-right_x,
        y = float<-top,
        width = float<-right_width,
        height = float<-top_height,
    )
    let access = rl.Rectangle(
        x = float<-right_x,
        y = float<-top + top_height + gap,
        width = float<-right_width,
        height = float<-bottom - top - top_height - gap,
    )

    draw_panel(left, "NETWORK / INTRUSION")
    draw_panel(system, "SYSTEM")
    draw_panel(access, "ACCESS LOG")
    draw_lines(left, NETWORK_LINES.as_span(), animation.network_offset, DECOY_SOFT)
    draw_system(system)
    draw_access(access)
    draw_bottom(width, height)
    draw_scanlines(width, height)


function draw_top_bar(width: int) -> void:
    rl.draw_rectangle(0, 0, width, 34, DECOY_PANEL)
    rl.draw_rectangle(0, 33, width, 1, DECOY_DIM)
    let command = "root@localhost:~$ ./breach --target 10.0.0.1"
    rl.draw_text(command, 18, 10, 20, DECOY_GREEN)
    let cursor_x = 18 + rl.measure_text(command, 20) + 2
    if animation.cursor_on:
        rl.draw_rectangle(cursor_x, 12, 8, 16, DECOY_GREEN)
    let status = "SESSION 0x7F3A | AES-256 | INTRUSION IN PROGRESS"
    let status_width = rl.measure_text(status, 10)
    rl.draw_text(status, width - status_width - 18, 12, 10, DECOY_RED)


function draw_panel(rect: rl.Rectangle, title: str) -> void:
    rl.draw_rectangle_rec(rect, DECOY_PANEL)
    rl.draw_rectangle_lines_ex(rect, 1.0, DECOY_DIM)
    rl.draw_text(title, int<-rect.x + 10, int<-rect.y + 8, 10, DECOY_AMBER)
    rl.draw_rectangle(
        int<-rect.x + 10,
        int<-rect.y + 23,
        int<-rect.width - 20,
        1,
        DECOY_DIM,
    )


function draw_lines(
    rect: rl.Rectangle,
    lines: span[str],
    offset: int,
    color: rl.Color,
) -> void:
    if lines.len == 0:
        return
    rl.begin_scissor_mode(
        int<-rect.x + 1, int<-rect.y + 1, int<-rect.width - 2, int<-rect.height - 2
    )
    var y = int<-rect.y + 34
    let line_height = 16
    let max_lines = (int<-rect.height - 38) / line_height
    let length = int<-lines.len
    var start = offset % length
    if start < 0:
        start += length
    var row: int = 0
    while row < max_lines:
        let index = (start + row) % length
        rl.draw_text(lines[index], int<-rect.x + 12, y, 10, color)
        y += line_height
        row += 1
    rl.end_scissor_mode()


function draw_system(rect: rl.Rectangle) -> void:
    let x = int<-rect.x + 12
    var y = int<-rect.y + 38
    draw_bar(x, y, "CPU", animation.cpu)
    y += 28
    draw_bar(x, y, "MEM", animation.memory)
    y += 28
    draw_bar(x, y, "DISK", animation.disk)
    y += 28
    draw_bar(x, y, "NET", animation.network)
    y += 34
    rl.draw_text("HEX TRACE", x, y, 10, DECOY_DIM)
    y += 16
    var row: int = 0
    while row < HEX_LINES.as_span().len and y + 12 < int<-rect.y + int<-rect.height - 8:
        rl.draw_text(HEX_LINES[row], x, y, 10, DECOY_DIM)
        y += 15
        row += 1
    y += 10
    rl.draw_text("PROCESSES", x, y, 10, DECOY_DIM)
    y += 16
    row = 0
    while (
        row < PROCESS_LINES.as_span().len
        and y + 12 < int<-rect.y + int<-rect.height - 8
    ):
        rl.draw_text(PROCESS_LINES[row], x, y, 10, DECOY_SOFT)
        y += 15
        row += 1


function draw_bar(x: int, y: int, label: str, percent: int) -> void:
    rl.draw_text(label, x, y, 10, DECOY_SOFT)
    let bar_x = x + 48
    let bar_width = 180
    let bar_height = 10
    rl.draw_rectangle(bar_x, y, bar_width, bar_height, DECOY_DARK)
    let filled = bar_width * percent / 100
    rl.draw_rectangle(bar_x, y, filled, bar_height, DECOY_GREEN)
    rl.draw_rectangle_lines(bar_x, y, bar_width, bar_height, DECOY_DIM)
    var text: str_buffer[8]
    text.assign_format(f"#{percent}%")
    rl.draw_text(text.as_str(), bar_x + bar_width + 8, y, 10, DECOY_SOFT)


function draw_access(rect: rl.Rectangle) -> void:
    if ACCESS_LINES.as_span().len == 0:
        return
    rl.begin_scissor_mode(
        int<-rect.x + 1, int<-rect.y + 1, int<-rect.width - 2, int<-rect.height - 2
    )
    var y = int<-rect.y + 34
    let line_height = 16
    let max_lines = (int<-rect.height - 38) / line_height
    let length = int<-ACCESS_LINES.as_span().len
    var start = animation.access_offset % length
    if start < 0:
        start += length
    var row: int = 0
    while row < max_lines:
        let index = (start + row) % length
        let line = ACCESS_LINES[index]
        rl.draw_text(
            line,
            int<-rect.x + 12,
            y,
            10,
            access_color(line),
        )
        y += line_height
        row += 1
    rl.end_scissor_mode()


function access_color(line: str) -> rl.Color:
    if line.contains_substring("DENIED"):
        return DECOY_RED
    if line.contains_substring("GRANTED"):
        return DECOY_GREEN
    if line.contains_substring("WARN"):
        return DECOY_AMBER
    return DECOY_SOFT


function draw_bottom(width: int, height: int) -> void:
    let y = height - 40
    rl.draw_rectangle(0, y, width, 40, DECOY_PANEL)
    rl.draw_rectangle(0, y, width, 1, DECOY_DIM)
    rl.draw_text(
        "3 sessions | 12.4 MB/s | 0 errors | uptime 00:03:17",
        18,
        y + 10,
        10,
        DECOY_SOFT,
    )
    let percent = animation.progress
    let bar_width = width - 36
    rl.draw_rectangle(18, y + 28, bar_width, 4, DECOY_DARK)
    rl.draw_rectangle(18, y + 28, bar_width * percent / 100, 4, DECOY_GREEN)
    rl.draw_text("REC", width - 44, y + 8, 10, DECOY_RED)
    if animation.cursor_on:
        rl.draw_circle(width - 12, y + 13, 3.0, DECOY_RED)


function draw_scanlines(width: int, height: int) -> void:
    let color = rl.Color(r = 0, g = 0, b = 0, a = 36)
    var y: int = 0
    while y < height:
        rl.draw_rectangle(0, y, width, 1, color)
        y += 4

#!/usr/bin/env python3
"""Adaptive lsfg-vk multiplier for play-wine.sh --lsfg auto[:<target fps>].

Reads victory's log on stdin (the host's once-a-second line "<n> fps, <ms>
ms/frame") and keeps the multiplier of the lsfg-vk profile in <config> at
the whole number that brings the rendered frame rate closest to <target>
from below: lsfg-vk reloads the multiplier while the title runs. It never
asks for more frames than the display shows (<refresh>): lsfg-vk presents
with vsync and no pacing of its own, and frames beyond the refresh wait in
the swap chain's queue, which is input delay.

A change waits for three readings in a row that agree on it (a load hitch
or a cutscene cut does not flip it), and the frame rate is averaged over the
last five readings.

  lsfg-adapt.py <config> <dll> <target> <refresh> <flow> <perf> [<most> [<least>]]
(<most>: the largest multiplier, 5 unless given; <least>: the smallest, 2)
"""

import collections
import os
import re
import sys

LINE = re.compile(r"victory_gpu::host\S*\s+([0-9.]+) fps, ([0-9.]+) ms/frame")


def config(dll: str, multiplier: int, flow: str, perf: bool) -> str:
    # lsfg-vk 2 (lsfg-vk.dev/docs/configuration/configuration-options).
    return (
        "version = 2\n"
        "\n"
        "[global]\n"
        f"dll = {dll!r}\n"
        "\n"
        "[[profile]]\n"
        'name = "victory"\n'
        'active_in = ["victory.exe", "main"]\n'
        f"multiplier = {multiplier}\n"
        f"flow_scale = {flow}\n"
        f"performance_mode = {'true' if perf else 'false'}\n"
    ).replace("'", '"')


def write(path: str, text: str) -> None:
    # In place, in one write: the layer may watch the file itself.
    with open(path, "w") as f:
        f.write(text)


# The shown frames are spaced 1/target s apart by MangoHud, in the present the
# title waits on: N of them must take well under a rendered frame, or the
# spacing holds the title back, its frame rate falls, N rises, and so on (run
# GA: 9.2 fps at x5 down to 5.8 at x9, every frame 9 x 18 ms of waiting, the
# title in slow motion). N x (1/target) stays under this share of a frame.
HEADROOM = 0.75


def pick(fps: float, target: float, refresh: float, most: int, least: int = 2) -> int:
    if fps <= 0:
        return least
    want = int(HEADROOM * min(target, refresh) / fps)
    return max(least, min(most, want))


def main() -> int:
    path, dll, target, refresh, flow, perf = sys.argv[1:7]
    most = int(sys.argv[7]) if len(sys.argv) > 7 else 5
    least = min(most, int(sys.argv[8])) if len(sys.argv) > 8 else 2
    target_f, refresh_f, perf_b = float(target), float(refresh), perf == "1"
    current = int(os.environ.get("LSFG_ADAPT_START", "4"))
    write(path, config(dll, current, flow, perf_b))
    if os.environ.get("LSFG_ADAPT_INIT_ONLY") == "1":
        return 0
    readings: collections.deque[float] = collections.deque(maxlen=5)
    agree: tuple[int, int] = (current, 0)
    for line in sys.stdin:
        m = LINE.search(line)
        if not m:
            continue
        fps = float(m.group(1))
        if fps < 0.5:  # loading screens, a stall: say nothing
            continue
        readings.append(fps)
        # Down at once, from the latest reading (a slower scene must not be
        # held back by frames it has no room for); up only after three
        # readings of the average agree.
        down = pick(fps, target_f, refresh_f, most, least)
        want = pick(sum(readings) / len(readings), target_f, refresh_f, most, least)
        agree = (want, agree[1] + 1) if want == agree[0] else (want, 1)
        if down < current:
            want, agree = down, (down, 3)
        if want != current and agree[1] >= 3:
            current = want
            write(path, config(dll, current, flow, perf_b))
            print(f"lsfg-adapt: {readings[-1]:.1f} fps rendered -> x{current} "
                  f"(~{current * readings[-1]:.0f} shown)", file=sys.stderr, flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())

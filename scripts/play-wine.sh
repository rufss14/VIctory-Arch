#!/usr/bin/env bash
# Linux/Wine counterpart of scripts/play.ps1: same settings, plus what the title needs under Wine.
#   scripts/play-wine.sh [options] [--] <exe> [KEY=VALUE ...]
# --safe          without the newer, faster ways (the first thing to try when something is wrong)
# --ray-tracing   the title's own ray-traced indirect light (about a third slower)
# --series-x      the Series X profile (default here: Series S, about 8 GB less RAM, README "Where it stands")
# --no-port       without renderer patch 5 (VICTORY_PORT_CBV, README "Renderer patches")
# --build B       target/<triple>/B (release, the default, or diag: the diagnostics build, slower)
# --dry           prepare, map and bind only (no --execute): checks the config and the executable
# --no-hud        without the MangoHud overlay (fps, frame times, CPU/GPU load, RAM/VRAM)
# --no-shim       without the userptr shim renderer port 1 needs on RADV (scripts/linux-userptr-shim.sh)
# --framegen      AMD FSR 3 frame generation, on by default where it can run (Series S, not --safe, AMD's signed
#                 DLLs in ~/victory-data/fidelityfx with a SHA256SUMS file there: Wine may refuse their signature,
#                 the digests are pinned instead); --framegen makes it required, --no-framegen turns it off
# --fg-debug      with --framegen: FidelityFX's tear and pacing lines drawn over the picture
# --gamescope WxH run inside gamescope at WxH, upscaled by FSR 1 to PLAY_GAMESCOPE_OUT (default 1920x1080)
# --preload       before the title: every pipeline earlier runs met (VICTORY_PIPELINE_BOOK, on here) made
#                 by `victory warm`, so the driver's disk cache has them (no first-sight compile hitches);
#                 resumable, needed again after a translator or Mesa update
# --lsfg N|auto   Lossless Scaling frame generation through lsfg-vk 2 (a Vulkan layer: AUR lsfg-vk or built
#                 into ~/.local, and Lossless Scaling's "lsfg-vk" branch installed through Steam): N frames
#                 shown per rendered frame (2-20); auto: N follows the rendered frame rate so that rendered
#                 x N stays at or just under --lsfg-fps, between PLAY_LSFG_MIN (3) and PLAY_LSFG_MAX (5)
#                 (scripts/linux/lsfg-adapt.py). The default where lsfg-vk and the DLL are there (else FSR 3
#                 frame generation, below); --no-lsfg or --lsfg 0: off. Turns FSR 3 frame generation off
#                 unless --framegen asks for both. Flow scale PLAY_LSFG_FLOW (default 0.75),
#                 PLAY_LSFG_PERF=1 the lighter model, PLAY_LSFG_DLL the DLL.
# --lsfg-fps T    with --lsfg: MangoHud spaces the frames shown to T a second (default 55, PLAY_LSFG_FPS: a third of
#                 PLAY_REFRESH=165): lsfg-vk paces nothing itself and sent the generated frames back to back
#                 (run G4: median 0.6 ms apart). 0: no limit.
# --low-latency   the title's present returns only once its frame is sent (VICTORY_SUBMIT_FRAMES=0): a
#                 rendered frame less between input and picture, maybe some frame rate
# --fps N         (default 30, PLAY_FPS; empty: off) the world's frames begin every 1000/N ms (VICTORY_FRAME_INTERVAL_MS) once a frame runs
#                 2000 draws or more; videos and menus keep the title's own 30 (VICTORY_FRAME_INTERVAL_DRAWS)
# Extra KEY=VALUE pairs are passed like play.ps1's -More.
# Environment: WINEPREFIX (default ~/victory-data/wine), PLAY_CACHE (default ~/victory-data/cache),
# PLAY_WRAPPER (a command put in front of wine, e.g. a debugger; split on spaces).
set -euo pipefail

safe=0 rt=0 build=release dry=0 console=series-s port=1 hud=1 shim=1 framegen=auto fg_debug=0 res="" gamescope="" warm=0 fps="${PLAY_FPS:-30}" lsfg=default lsfg_fps="${PLAY_LSFG_FPS:-55}" lowlat=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-hud) hud=0 ;;
        --no-shim) shim=0 ;;
        --safe) safe=1 ;;
        --ray-tracing) rt=1 ;;
        --series-x) console=series-x ;;
        --no-port) port=0 ;;
        --build) build="$2"; shift ;;
        --dry) dry=1 ;;
        --framegen) framegen=1 ;;
        --no-framegen) framegen=0 ;;
        --fg-debug) fg_debug=1 ;;
        --res) res="$2"; shift ;;
        --gamescope) gamescope="$2"; shift ;;
        --preload) warm=1 ;;
        --fps) fps="$2"; shift ;;
        --lsfg) lsfg="$2"; shift ;;
        --no-lsfg) lsfg=0 ;;
        --lsfg-fps) lsfg_fps="$2"; shift ;;
        --low-latency) lowlat=1 ;;
        --) shift; break ;;
        -*) echo "unknown option $1" >&2; exit 2 ;;
        *) break ;;
    esac
    shift
done
[[ $# -ge 1 ]] || { echo "usage: $0 [--safe] [--ray-tracing] [--series-x] [--no-port] [--build diag|release] [--dry] <exe> [KEY=VALUE ...]" >&2; exit 2; }
exe="$1"; shift

repo="$(cd "$(dirname "$0")/.." && pwd)"
victory="$repo/target/x86_64-pc-windows-msvc/$build/victory.exe"
[[ -f "$victory" ]] || victory="$repo/target/$build/victory.exe"
[[ -f "$victory" ]] || { echo "No victory.exe for build '$build'. Build it first (README.md)." >&2; exit 1; }
[[ -f "$exe" ]] || { echo "No $exe." >&2; exit 1; }

# Settings left over in this shell go; where your files are stays.
for v in $(compgen -e | grep '^VICTORY_' || true); do
    case "$v" in VICTORY_CONFIG|VICTORY_GAME_DIR|VICTORY_CACHE_DIR|VICTORY_DATA_DIR) ;; *) unset "$v" ;; esac
done

export VICTORY_TEXTURE_NO_WAIT=1 VICTORY_RELAY=2 VICTORY_WIDE_BACK=1 VICTORY_CARD_REHASH_RUNS=1
export VICTORY_JOIN_COPIES=1 VICTORY_INDIRECT_WINDOW=1 VICTORY_RELAY_COPY=1 VICTORY_CARD_STEPS=2
export VICTORY_INDIRECT_BATCH=2 VICTORY_MAP_THREADS=1
# The title's thread priorities as it sets them (0; unset: idle and lowest below normal). Session 3c:
# below normal plus above-normal DirectStorage workers gave the sound more holes (run Q0 against Q3).
export VICTORY_TITLE_PRIORITIES="${VICTORY_TITLE_PRIORITIES:-0}"
export VICTORY_SHOW_AFTER=1 VICTORY_AMBIENT=0.8 VICTORY_D3D12_DRED=light
# No VICTORY_CARD_AWAKE here (play.ps1 sets it): its compute loop keeps a queue at 100 % to hold
# the clocks up, which on Linux is done by the driver's power level instead (amdgpu
# power_dpm_force_performance_level=high), and the loop only takes a compute queue.
# Under Wine the landing echo loses face skin (avatarmanz/VIctory-7900XTX#59), at no frame cost off.
export VICTORY_LAND_ECHO=0
# Relay stage 2 tears one or two fetched pieces of card copies a frame under vkd3d-proton and
# skinned meshes (faces) lose their skin; the fetch check fetches them again, at no measured cost
# (bordersky/victory-linux run.sh, anoyarou/VIctory-RDNA4-linux run 43, avatarmanz#138).
export VICTORY_FETCH_CHECK=1
# A frame waits at most 2 ms (not 500) for pipelines being made: a draw whose pipeline is not
# ready is left out of that frame instead of holding it. Compute dispatches the title issues once
# still wait for theirs (VICTORY_COMPUTE_WAIT, on under Wine, at most 10 s). With vkd3d-proton
# 3.2.0 (cae8353) six compute pipelines were never made (dxil-spirv recursed until the worker's
# stack overflowed: "(6 being made)") and every frame spent the whole 500 ms: 2.5 fps in the
# intro. Needs vkd3d-proton 71cae09 or later (dxil-spirv b540c8a2); avatarmanz#386: 3.4 -> 23.5 fps.
export VICTORY_PIPELINE_WAIT_MS="${VICTORY_PIPELINE_WAIT_MS:-2}"
# More of the title's buffers kept on the card (the defaults for a 12 GB budget are 16 MiB /
# 512 MiB; these are the 16 GB defaults): fewer copies up and back each frame. RX 6700 XT,
# intro cutscene, same build: 288.5 -> 197.0 ms a frame; VRAM 10.5 GB of the 10.9 GB budget, so
# no higher on a 12 GB card (bordersky/victory-linux uses 1 / 4096 on 20 GB).
export VICTORY_CARD_BUFFERS_MIN_MB="${VICTORY_CARD_BUFFERS_MIN_MB:-4}"
export VICTORY_CARD_BUFFERS_MB="${VICTORY_CARD_BUFFERS_MB:-2048}"
# Every title buffer from 256 KiB up on the card (overrides MIN_MB): a shader's loads and
# stores on buffers left in the PC's memory cross the bus. Intro cutscene, same 42 heavy
# frames: 169.4 -> 147.3 ms, VRAM unchanged at 10.57 GB (run S1a). 64 KiB was slower
# (222.8 ms, run S1b: more bytes copied up).
export VICTORY_CARD_BUFFERS_MIN_KB="${VICTORY_CARD_BUFFERS_MIN_KB:-256}"
# Holes in the runtime's placeholder reservations answered from its own records instead of
# a VirtualQuery each under Wine's address-space lock (jtrudeau1530 linux-amd-best):
# 169.4 -> 140.1 ms alone (run S1c).
export VICTORY_HOLE_SKIP="${VICTORY_HOLE_SKIP:-1}"
# Measured by other Linux forks, taken as is (avatarmanz#111): two frames of submissions in
# the air (+7% with HOLE_SKIP), the texture pass on a thread of its own (walking 19.3 ->
# 21.4 fps; needs the relay's late wait, on with VICTORY_RELAY).
# Session 3: no frame in the air (VICTORY_SUBMIT_FRAMES=0) measured the same: V1/V1b 128.3/122.6 ms
# against V0/V0b 116.0/133.9 with two, and the picture is two rendered frames (~250 ms) nearer the
# input. --low-latency is the default now; VICTORY_SUBMIT_FRAMES=2 brings back the old.
export VICTORY_SUBMIT_FRAMES="${VICTORY_SUBMIT_FRAMES:-0}" VICTORY_SUBMIT_DEPTH="${VICTORY_SUBMIT_DEPTH:-128}"
export VICTORY_HEAP_WORKER="${VICTORY_HEAP_WORKER:-1}"
if [[ $safe == 1 ]]; then
    export VICTORY_UNDER_WIDE=0
else
    export VICTORY_THIN=1 VICTORY_JOIN_PARTS=8 VICTORY_UPLOAD_AHEAD=1
fi
# Renderer patch 5 (README "Renderer patches"). Patches 1 and 2 stay off under Wine: patch 2's
# fallback misses records under Wine's memcpy (bordersky/victory-linux), and 1 goes with it
# there. Patches 6 and 7 stay off too: with the Wine fixes in place (holes, wineserver, guard
# rest) the guards' waits are small without 6, and the intro cutscene ran 196 -> 182 ms a frame
# with both off; others saw 6 cost frame time (avatarmanz#270) and plastic-looking uniforms, and 7
# waxy skin (anoyarou run 44). VICTORY_PORT_CBV changes the translations: run `victory shaders`
# with it set so the store has them.
if [[ $port == 1 ]]; then
    export VICTORY_PORT_CBV=1
    # Renderer port 1: the title's 185 MB graphics heap read by the card where the title writes it
    # (session 3c, run P1: preparing 72.6 -> 42.0 ms, 114.3 -> 107.4 ms a frame), its in-place
    # indirect executions clamped a run at a time (186 passes a frame, not 2,399 behind a wait each:
    # without the batch the card stood at 97 % busy and frames took 155-190 ms, run P2).
    export VICTORY_PORT_CONSTANTS="${VICTORY_PORT_CONSTANTS:-1}"
    export VICTORY_PORT_CONSTANTS_ORDER_BATCH="${VICTORY_PORT_CONSTANTS_ORDER_BATCH:-1}"
fi
# The sample variants with an offset word beside clamp/bias/level/compare/gradients
# translated instead of refused (jtrudeau1530 linux-amd-best; +5-10% there). Part of the
# translation key, like VICTORY_PORT_CBV: the store is translated with both set.
export VICTORY_AMD_PICKS="${VICTORY_AMD_PICKS:-1}"
# A write-guard fault costs ~100-200 us under Wine (signal, exception dispatch, the handler's
# VirtualProtect under Wine's one memory lock) against a few us on Windows; the title's threads
# took ~800 a frame in the intro. A block the title has just written rests open 30 ms instead of
# 3. A resting block is told as written at every asking, so nothing is missed: it costs a look
# at its bytes instead of a fault.
export VICTORY_GUARD_REST="${VICTORY_GUARD_REST:-30000}"
# One latch a loop in lane-reading programs (avatarmanz#440 via anoyarou a35d6065): 41 compute
# programs (traced shadows, lamps' light) dxil-spirv cannot build otherwise. The shader store keys
# on it: off until the store is translated with it (victory shaders, VICTORY_SINGLE_LATCH=1).
export VICTORY_SINGLE_LATCH="${VICTORY_SINGLE_LATCH:-0}"
# Clamp waits as named barriers (avatarmanz#440): on under Wine in code; free roam run B1 without it
# 155 ms against B0/B2's 193/169 with it (session 3): off until measured again.
export VICTORY_CLAMP_SYNC="${VICTORY_CLAMP_SYNC:-0}"
# New card memory is not waited for until it is mapped: vkd3d-proton binds memory when a resource
# is made (residency calls are no-ops), and the wait (a copy on a queue of ours, behind one lock)
# was 21.7 % of the list-translating threads' time in free roam (run P3: 575 new buffers a frame).
export VICTORY_WAIT_RESIDENT="${VICTORY_WAIT_RESIDENT:-0}"
# Write-combined title memory (what the title's CPU writes and does not read) keeps what
# shaders write on the card: no compare, fetch or merge back for copies of 1 MB or more
# (VIctory-NVIDIA 50c15a1, 2f81d0c; never without the minimum: cutscenes went near black).
# Run N2 (session 3): 113.2 -> 98.0 ms, copy-back 56 -> 30 ms.
export VICTORY_WC_NO_BACK="${VICTORY_WC_NO_BACK:-1}" VICTORY_WC_NO_BACK_MIN_KB="${VICTORY_WC_NO_BACK_MIN_KB:-1024}"
# With a resizable BAR (D3D12 GPU upload heaps; vkd3d-proton offers them once the BIOS has it on),
# a write-combined title buffer gets one copy in card memory the CPU writes through the bus: no
# second side, no hashes, compare or send. Runs B1/B1b against B0/B0b (session 3, 16 GB BAR):
# 133 -> 114 ms a frame, copy-back 34 -> 22 ms. Without the heaps it does nothing.
export VICTORY_WC_BAR="${VICTORY_WC_BAR:-1}"
[[ $rt == 1 ]] && export VICTORY_BVH_BUILDER=1
# Frame generation by default (session 3, run F1: 10 -> 24 fps shown, ~3 % on the rendered frame):
# where it cannot run it stays off quietly unless --framegen asked for it.
fgdir="${PLAY_FIDELITYFX:-$HOME/victory-data/fidelityfx}"
# lsfg-vk: the layer (system or ~/.local) and Lossless Scaling's DLL.
lsfg_dll="${PLAY_LSFG_DLL:-}"
if [[ -z "$lsfg_dll" ]]; then
    for d in "$HOME/.local/share/Steam/steamapps/common/Lossless Scaling" \
             "$HOME/.steam/steam/steamapps/common/Lossless Scaling"; do
        for n in lsfg-vk.dll Lossless.dll; do [[ -f "$d/$n" ]] && { lsfg_dll="$d/$n"; break 2; }; done
    done
fi
lsfg_layer=0
compgen -G '/usr/share/vulkan/implicit_layer.d/*[Ll][Ss][Ff][Gg]*' >/dev/null && lsfg_layer=1
compgen -G "$HOME/.local/share/vulkan/implicit_layer.d/*[Ll][Ss][Ff][Gg]*" >/dev/null && lsfg_layer=1
# The default: adaptive x3-x5 where it can run (not with --safe, not when --framegen asks for FSR 3).
if [[ $lsfg == default ]]; then
    lsfg=0
    [[ $lsfg_layer == 1 && -n "$lsfg_dll" && $safe == 0 && $framegen != 1 ]] && lsfg=auto
fi
[[ $lsfg == auto || ( $lsfg =~ ^[0-9]+$ && $lsfg != 1 && $lsfg -le 20 ) ]] || { echo "--lsfg: 2 to 20, or auto (0: off)" >&2; exit 2; }
[[ $lsfg_fps =~ ^[0-9]+$ && $lsfg_fps -le 1000 ]] || { echo "--lsfg-fps: 0 to 1000" >&2; exit 2; }
[[ $lowlat == 1 ]] && export VICTORY_SUBMIT_FRAMES=0
# lsfg-vk on top of FSR 3 frame generation interpolates interpolated frames: one of them unless asked.
[[ $lsfg != 0 && $framegen == auto ]] && framegen=0
if [[ $framegen == auto ]]; then
    framegen=0
    if [[ $console == series-s && $safe == 0 && -f "$fgdir/amd_fidelityfx_framegeneration_dx12.dll" \
          && ( -z "$res" || $res == 1920x1080 ) ]]; then
        framegen=1
    fi
fi
# The output size patch is title-specific and not part of the public tree (docs/clean-room.md).
[[ -z "$res" ]] || { echo "--res needs a title profile this build does not include" >&2; exit 2; }
# FSR 3 frame generation (crates/victory-gpu/src/framegen.rs): Series S and the line of
# submissions only. AMD's DLLs are untrusted files outside the repository; under Wine the
# Authenticode check may fail, so their SHA-256 digests (SHA256SUMS beside them) are pinned.
if [[ $framegen == 1 ]]; then
    [[ $console == series-s ]] || { echo "--framegen needs the Series S profile" >&2; exit 2; }
    [[ $safe == 0 ]] || { echo "--framegen needs the line of submissions (not with --safe)" >&2; exit 2; }
    export VICTORY_FSR_FRAMEGEN=1
    export VICTORY_FIDELITYFX_DIR="$(winepath -w "$fgdir" 2>/dev/null)"
    if [[ -f "$fgdir/SHA256SUMS" ]]; then
        export VICTORY_FSR_FRAMEGEN_SHA256="$(awk '{print $1}' "$fgdir/SHA256SUMS" | paste -sd,)"
    fi
    [[ $fg_debug == 1 ]] && export VICTORY_FSR_FRAMEGEN_DEBUG=1
fi
# Every pipeline the title creates is written down (pipeline/known.rs) for --preload; once per
# pipeline, at its creation (loading), never per frame.
export VICTORY_PIPELINE_BOOK="${VICTORY_PIPELINE_BOOK:-1}"
# Pipelines left out (pipeline.rs, VIctory-NVIDIA 672442b7): 02384a60fda6f2d0 the decal heap's
# defragmentation (a 32-lane translation that meets by spinning), 731a39171b568298 the heat haze.
export VICTORY_LEAVE_OUT="${VICTORY_LEAVE_OUT:-}"
if [[ -n "$fps" ]]; then
    [[ "$fps" =~ ^[0-9]+$ && $fps -ge 1 && $fps -le 1000 ]] || { echo "--fps: 1 to 1000" >&2; exit 2; }
    export VICTORY_FRAME_INTERVAL_MS="$(awk -v f="$fps" 'BEGIN{printf "%.3f", 1000/f}')"
    export VICTORY_FRAME_INTERVAL_DRAWS="${VICTORY_FRAME_INTERVAL_DRAWS:-2000}"
fi
for kv in "$@"; do export "${kv?}"; done

# Wine passes the Unix environment through; victory.toml is looked for in the working directory.
# The prefix needs vkd3d-proton and DXVK: Wine's own D3D12 gives no Shader Model 6.6 device,
# and the title then draws nothing (a white window). Once: WINEPREFIX=<prefix> winetricks -q dxvk vkd3d
export WINEPREFIX="${WINEPREFIX:-$HOME/victory-data/wine}"
# Wine's errors stay on (an unhandled exception is reported under them); its fixmes go.
export WINEDEBUG="${WINEDEBUG:-fixme-all}"
export VKD3D_DEBUG="${VKD3D_DEBUG:-warn}"
[[ -f "$WINEPREFIX/drive_c/windows/system32/d3d12core.dll" ]] \
    || { echo "No vkd3d-proton in $WINEPREFIX. Run: WINEPREFIX=$WINEPREFIX winetricks -q dxvk vkd3d" >&2; exit 1; }
# vkd3d-proton 3.1 (what winetricks installs) makes invalid SPIR-V for some of the title's
# shaders and RADV crashes on it (Marvisak/VIctory#752: "vkCreateGraphicsPipelines Exception
# 0xc0000005 in Unix call", exit 3, a minute or so in). Fixed from dxil-spirv 34f0ff84 (vkd3d-proton cae8353).
if strings "$WINEPREFIX/drive_c/windows/system32/d3d12core.dll" 2>/dev/null | grep -qx '3\.1\.[0-9]*'; then
    echo "warning: vkd3d-proton 3.1 in $WINEPREFIX crashes in the driver ~1 minute in; install a build from cae8353 or later" >&2
fi

# Caches outside the repository (rule #1: nothing derived from the game in the source tree).
cache_root="${PLAY_CACHE:-$HOME/victory-data/cache}"
mkdir -p "$cache_root/vkd3d" "$cache_root/mesa"
export VKD3D_SHADER_CACHE_PATH="${VKD3D_SHADER_CACHE_PATH:-$cache_root/vkd3d}"
# The title has ~26,000 shaders: Mesa's default 1 GB disk cache evicts them between runs.
export MESA_SHADER_CACHE_DIR="${MESA_SHADER_CACHE_DIR:-$cache_root/mesa}"
export MESA_SHADER_CACHE_MAX_SIZE="${MESA_SHADER_CACHE_MAX_SIZE:-8G}"

# A wineserver with Wine's per-process views in an rbtree (bug 60868, upstream 3217449 on
# 11.22): the title maps hundreds of thousands of views and the stock server walks them all on
# each map and unmap (a whole core busy). Built by scripts/linux-wineserver.sh; same protocol as
# the stock 11.22 client. The client always tries its own bin directory's server first
# (WINESERVER is only a fallback), so this one is started for the prefix beforehand and the
# client connects to it. PLAY_SERVER overrides the path; PLAY_SERVER=none uses the stock one.
server="${PLAY_SERVER:-$HOME/victory-data/wine-server/wineserver}"
if [[ "$server" != none && -x "$server" ]]; then
    running=""
    for pid in $(pgrep -x wineserver || true); do
        prefix=$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | sed -n 's/^WINEPREFIX=//p')
        [[ "$prefix" == "$WINEPREFIX" ]] || continue
        if [[ "$(readlink -f "/proc/$pid/exe")" == "$(readlink -f "$server")" ]]; then
            running=$pid
        elif ps -eo comm=,args= | awk '$1=="main" && /victory\.exe run/ {found=1} END {exit !found}'; then
            echo "warning: the title already runs on the stock wineserver; this run shares it" >&2
            running=$pid
        else
            # A stock server left over (winetricks, an earlier run): stopped so ours starts.
            kill "$pid"
            while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
        fi
    done
    # -p10: it stays 10 s after the last process, so the client finds it.
    [[ -n "$running" ]] || "$server" -p10
fi

# Sony pads (DualShock 4, DualSense; vendor 054c) through SDL, so XInput sees them: Wine's winebus
# gives them to hidraw by default (winebus.sys/main.c is_hidraw_enabled), where XInput (what
# victory's gameinput reads) does not find them. Set once in the prefix (wineserver writes
# system.reg when it exits; adding it again is harmless).
if ! grep -qi 'WineBus\\\\Devices\\\\054c' "$WINEPREFIX/system.reg" 2>/dev/null; then
    WINEDEBUG=-all wine reg add 'HKLM\System\CurrentControlSet\Services\WineBus\Devices\054c' /v Hidraw /t REG_DWORD /d 0 /f >/dev/null 2>&1 || true
fi

# Audio: an XMA voice that ran out goes on when the title gives it input again, and only whole
# blocks are published (codec-d/cool_fox fabb872a; VIctory-NVIDIA and CGBJ have it unconditionally).
# Without it streamed voices (dialogue, music) stop and stay silent: the cutting audio.
export VICTORY_XMA_REFILL="${VICTORY_XMA_REFILL:-1}"
# The game's PipeWire stream: winepulse takes its period from the graph's quantum when the stream is
# made (256 frames, 5.3 ms) and asks the server for three periods: 16 ms of sound, which Wine's timer
# thread missed beside ~40 busy threads (2-6 xruns a second, the stutter and cutting; session 3). A
# client property raises the stream's quantum (pulse.min.quantum, pipewire-pulse): 1024 frames is a
# 21 ms period and 64 ms held by the server. PLAY_AUDIO_QUANTUM=<frames> changes it; PULSE_PROP wins.
export PULSE_PROP="${PULSE_PROP:-pulse.min.quantum=${PLAY_AUDIO_QUANTUM:-1024}/48000}"

# MangoHud (a Vulkan layer; vkd3d-proton presents through Vulkan, so it sees every frame). What it
# shows follows the shell's MangoHud switch: quickshell's Gaming panel writes its preset into
# ~/.config/MangoHud/MangoHud.conf (off = no_display=1), and that file is used as it is, with only
# lsfg's frame spacing added in a copy of ours. A MANGOHUD_CONFIG given by the caller (the A/B
# harness's logging) wins, as before; --no-hud: hidden.
# With lsfg-vk, MangoHud (below it: it sees each generated present) spaces the frames shown; "late"
# sleeps after the present, the method with the least delay. Hidden or not, it does that.
limit=""; [[ $lsfg != 0 && $lsfg_fps != 0 ]] && limit="fps_limit=$lsfg_fps,fps_limit_method=late"
user_hud="${XDG_CONFIG_HOME:-$HOME/.config}/MangoHud/MangoHud.conf"
if command -v mangohud >/dev/null && [[ $hud == 1 || -n $limit ]]; then
    export MANGOHUD=1
    if [[ -n "${MANGOHUD_CONFIG:-}" ]]; then
        [[ -n $limit ]] && export MANGOHUD_CONFIG="$MANGOHUD_CONFIG,$limit"
    elif [[ $hud == 1 && -f $user_hud ]]; then
        mkdir -p "$cache_root"
        { grep -v -E '^[[:space:]]*(fps_limit|fps_limit_method)[[:space:]]*=' "$user_hud"
          [[ -n $limit ]] && printf 'fps_limit=%s\nfps_limit_method=late\n' "$lsfg_fps"; } > "$cache_root/mangohud.conf"
        export MANGOHUD_CONFIGFILE="$cache_root/mangohud.conf"
        unset MANGOHUD_CONFIG
    elif [[ $hud == 1 ]]; then
        export MANGOHUD_CONFIG="fps,frametime,frame_timing,cpu_stats,gpu_stats,ram,vram,position=top-left,font_size=20${limit:+,$limit}"
    else
        export MANGOHUD_CONFIG="no_display,$limit"
    fi
fi
# Renderer port 1 (VICTORY_PORT_CONSTANTS) opens the title's memory as a host heap; RADV
# imports it through libdrm, which asks the kernel for anonymous memory only, and Wine's
# sections are memfd-backed: refused, and vkd3d-proton hands out other memory (black world,
# avatarmanz/VIctory-7900XTX#163). The shim clears that flag on the one ioctl. Set on the
# wine command only. victory checks the import itself and keeps port 1 off if it fails.
preload=()
shim_so="${PLAY_SHIM:-$HOME/victory-data/lib/userptr-anyshim.so}"
if [[ $shim == 1 ]]; then
    if [[ -f "$shim_so" ]]; then
        preload=(env "LD_PRELOAD=$shim_so${LD_PRELOAD:+:$LD_PRELOAD}")
    else
        echo "note: no $shim_so (scripts/linux-userptr-shim.sh builds it); renderer port 1 will stay off" >&2
    fi
fi
cd "$repo"
win_exe="$(winepath -w "$(realpath "$exe")" 2>/dev/null)"
args=(run "$win_exe" --console "$console")
[[ $dry == 1 ]] || args+=(--execute)
# gamescope (nested, FSR 1 upscaling to the output) goes in front of the preload, which is for wine only.
scope=()
if [[ -n "$gamescope" ]]; then
    out="${PLAY_GAMESCOPE_OUT:-1920x1080}"
    scope=(gamescope -w "${gamescope%x*}" -h "${gamescope#*x}" -W "${out%x*}" -H "${out#*x}" -r 165 -F fsr -f --)
fi
# lsfg-vk (an implicit Vulkan layer, active for every Vulkan program once installed): a config file
# of ours (the user's ~/.config/lsfg-vk is left as it is), on the title's wine command only;
# DISABLE_LSFGVK otherwise, so a profile of the user's never catches it. Its multiplier is reloaded
# while the title runs, which --lsfg auto uses.
lsfg_env=(env DISABLE_LSFGVK=1) adapt=()
if [[ $lsfg != 0 ]]; then
    dll="$lsfg_dll"
    [[ $lsfg_layer == 1 ]] || { echo "--lsfg: lsfg-vk is not installed (AUR: lsfg-vk)" >&2; exit 2; }
    [[ -n "$dll" ]] || { echo "--lsfg: no lsfg-vk.dll/Lossless.dll (install Lossless Scaling's lsfg-vk branch in Steam, or set PLAY_LSFG_DLL)" >&2; exit 2; }
    conf="$cache_root/lsfg/conf.toml"
    mkdir -p "${conf%/*}"
    refresh="${PLAY_REFRESH:-165}" flow="${PLAY_LSFG_FLOW:-0.75}" perf="${PLAY_LSFG_PERF:-0}"
    target=$lsfg_fps; [[ $target == 0 ]] && target=$refresh
    start=$lsfg; [[ $lsfg == auto ]] && start=3
    LSFG_ADAPT_INIT_ONLY=1 LSFG_ADAPT_START=$start python3 -I "$repo/scripts/linux/lsfg-adapt.py" "$conf" "$dll" "$target" "$refresh" "$flow" "$perf"
    lsfg_env=(env "LSFGVK_CONFIG=$conf" LSFGVK_PROFILE=victory)
    [[ $lsfg == auto ]] && adapt=(env LSFG_ADAPT_START=$start python3 -I "$repo/scripts/linux/lsfg-adapt.py" "$conf" "$dll" "$target" "$refresh" "$flow" "$perf" "${PLAY_LSFG_MAX:-5}" "${PLAY_LSFG_MIN:-3}")
    echo "lsfg-vk: x$lsfg (start x$start), shown frames limited to $lsfg_fps/s, flow scale $flow, $dll" >&2
fi
if [[ $warm == 1 ]]; then
    # The pipelines earlier runs drew with (~4,700) unless PLAY_PRELOAD_ALL=1 (all ~84,000 the title
    # creates: hours). Wanted again after anything that empties vkd3d-proton's cache (a driver or
    # Mesa update; turning on resizable BAR did: run W2, 0.2 fps while ~3,500 were rebuilt).
    used=(--used); [[ "${PLAY_PRELOAD_ALL:-0}" == 1 ]] && used=()
    echo "Preloading pipelines (victory warm ${used[*]}). Stop it with Ctrl+C at any time; it goes on where it was next time." >&2
    "${preload[@]}" wine "$victory" warm "${used[@]}" || echo "warning: victory warm ended with an error; starting the title anyway" >&2
fi
# The title's log also goes to ~/victory-data/logs/play-<time>.log (the last 5 kept; PLAY_LOG=0: not)
# and with --lsfg auto to the adapter, which reads its once-a-second frame rate.
logf=/dev/null
if [[ "${PLAY_LOG:-1}" != 0 && "${PLAY_WRAPPER:-}" != echo ]]; then
    logs="$HOME/victory-data/logs"; mkdir -p "$logs"
    { ls -1t "$logs"/play-*.log 2>/dev/null || true; } | tail -n +5 | xargs -r rm -f
    logf="$logs/play-$(date +%Y%m%d-%H%M%S).log"
fi
if [[ ${#adapt[@]} -gt 0 ]]; then exec > >(tee -a "$logf" >("${adapt[@]}")) 2>&1
elif [[ $logf != /dev/null ]]; then exec > >(tee -a "$logf") 2>&1; fi
exec "${scope[@]}" "${lsfg_env[@]}" "${preload[@]}" ${PLAY_WRAPPER:-} wine "$victory" "${args[@]}"

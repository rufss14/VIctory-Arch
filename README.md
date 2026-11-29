# VIctory-Arch

A Linux fork of [VIctory](https://github.com/Marvisak/VIctory), a compatibility
layer that runs an Xbox Series title from files the user supplies. This fork
targets **Arch Linux under Wine + vkd3d-proton + DXVK** on AMD (RADV) graphics.

> [!IMPORTANT]
> **This repository contains no game files, code or assets, and no keys or
> firmware.** You need your own, legally obtained copy of the game you run.
> VIctory-Arch is an independent project. It is not affiliated with, endorsed
> by or sponsored by Microsoft or any game developer or publisher. All
> trademarks belong to their owners. Do not ask for, link to or share game
> files: such issues, pull requests and comments are deleted.

## What it is

The title's x86-64 code runs natively. VIctory supplies what it expects from
the console around it:

- **Loader**: maps the title's executable and DLLs and binds their imports.
- **Runtime services**: our own implementations of the console APIs
  (memory, files, input, audio, storage, the game runtime).
- **Graphics**: the console's Direct3D 12 calls and GPU memory, turned into
  standard Direct3D 12 for the host (here vkd3d-proton on Vulkan).
- **Shader recompiler**: the console GPU's shaders translated to host shaders,
  cached between runs.

This is written from public documentation, standard APIs and observed
behaviour. See [docs/architecture.md](docs/architecture.md) and the
[clean-room policy](docs/clean-room.md).

### What this fork adds

- Runs under Wine 11.22+ with vkd3d-proton and DXVK (`scripts/play-wine.sh`).
- A backport of Wine's per-process view tree for wineserver
  (`scripts/linux-wineserver.sh`): wineserver CPU went from ~95 % to ~8 %.
- A userptr shim so RADV can import Wine's memory sections
  (`scripts/linux-userptr-shim.sh`), needed for renderer patch 1.
- Thread, memory-watch and submission changes for Wine.
- Frame generation through AMD FidelityFX or lsfg-vk, and a MangoHud overlay.

### What the public tree leaves out

Code tied to one commercial title (patches to its executable, its archive
and shader formats, its build identities, changes to its in-game assets) is
**not** published here. The switches that depended on it (`--res`, title
frame-rate patching, renderer patch 2, the 4K FidelityFX profile, the
button-prompt patcher) are gone or do nothing. Everything platform-level
stays.

## Status

Work in progress, tested on one PC: Arch Linux (zen kernel), Ryzen 5 5600X,
24 GB RAM, Radeon RX 6700 XT, Mesa RADV, Wine 11.22. Expect bugs, high RAM use
(24 GB is the minimum; more helps) and low frame rates. NVIDIA and Intel GPUs
are untested here.

## Requirements

- x86-64 CPU with AVX2
- A Vulkan GPU on which vkd3d-proton offers Shader Model 6.6 and mesh shaders
- Wine 11.22 or newer, in a dedicated prefix
- vkd3d-proton (a build newer than 3.1; 3.1 crashes in the driver) and DXVK
- `winetricks d3dcompiler_47` in that prefix
- Rust (the version is pinned in `rust-toolchain.toml`) and
  [cargo-xwin](https://github.com/rust-cross/cargo-xwin) to build the Windows
  executable on Linux
- Your own dump of the game

## Build and run (Linux)

```sh
git clone https://github.com/rufss14/VIctory-Arch
cd VIctory-Arch
cp victory.example.toml victory.toml      # set your paths, outside this folder
cargo xwin build --locked --release --target x86_64-pc-windows-msvc -p victory

# Once: the prefix, the patched wineserver and the userptr shim
WINEPREFIX=~/victory-data/wine winetricks -q dxvk d3dcompiler_47   # then install vkd3d-proton
scripts/linux-wineserver.sh
scripts/linux-userptr-shim.sh

scripts/play-wine.sh --build release <path to your copy's executable>
```

The launcher's options are listed at the top of `scripts/play-wine.sh`.
`--safe` leaves out the newer, faster paths: try it first when something is
wrong. cargo-xwin downloads the Microsoft CRT and Windows SDK, and asks you to
accept Microsoft's licence for them.

## Build and run (Windows)

```powershell
copy victory.example.toml victory.toml
cargo build --locked --profile diag -p victory --features diagnostics
scripts\play.ps1 -Exe <path to your copy's executable>
```

Commands, debugging switches and upstream's description:
[docs/README-fxceless.md](docs/README-fxceless.md). Every `VICTORY_...`
switch is described in a comment where the code reads it.

## Contributing

Contributions are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md): it
covers how to send a change, what CI checks, and the clean-room rules every
change must follow. Please read the [Code of Conduct](CODE_OF_CONDUCT.md).

## Credits

This project stands on other people's work. [CREDITS.md](CREDITS.md) lists
the projects, forks and people it draws on, and the third-party tools it uses.

## License

[GPL-3.0-or-later](LICENSE), as upstream VIctory. One data file is not covered
by it: `crates/victory-formats/src/bcpack-tables.bin`, the constant tables of
the BCPack texture format (see [docs/asset-policy.md](docs/asset-policy.md)).

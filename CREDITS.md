# Credits

VIctory-Arch is a tree of other people's work with more on top. This public
repository starts from a fresh history, so per-commit authorship is recorded
here instead. Copyright in each contribution stays with its author; the whole
is distributed under the GPL-3.0-or-later ([LICENSE](LICENSE)).

If your work is here and you are missing or named wrongly, open an issue or a
pull request against this file.

## Upstream

- **[VIctory](https://github.com/Marvisak/VIctory)** by Marvisak and its
  contributors: the loader, the runtime services, the Direct3D 12 back end and
  the shader recompiler. Almost everything here starts from it.
- **[fxceless/victory-fork](https://github.com/fxceless/victory-fork)**: the
  fork the 7900 XTX line started from, and the pull requests it carries.
- **avatarmanz/VIctory-7900XTX** (no longer on GitHub): the direct parent of
  this fork. Renderer patches 1-7, the submission thread, write-guard work,
  frame record and replay, and most of the measurements.

## Forks work was taken from

Commits taken from elsewhere named the source commit and its author in the
original history.

- **[DexNom/VIctory](https://github.com/DexNom/VIctory)**: ray tracing fixes,
  cube gradients, sparse textures, the PC FidelityFX bridge.
- **Belobug/VIctory-Belobug-AMD** (no longer on GitHub): the ambient light
  idea, pipeline workers, a compiler guard and texture prelude, and work by
  romainhedouin.
- **[myokex/victory-amd](https://github.com/myokex/victory-amd)**: the guard
  over every view of a page (with Spexivus, joroyt and tightfall), and Joshua
  Odom's reads into title memory.
- **[anoyarou/VIctory-RDNA4-linux](https://github.com/anoyarou/VIctory-RDNA4-linux)**:
  DSP convolution, the Wine placeholder-hole fix, Linux work on RDNA4.
- **[jtrudeau1530/VIctory-7900XTX](https://github.com/jtrudeau1530/VIctory-7900XTX)**:
  the Wine write-watch path and placeholder holes answered from records
  (`linux-amd-best`).
- **[trustno1-coder/VIctory-NVIDIA](https://github.com/trustno1-coder/VIctory-NVIDIA)**:
  FSR 3 frame generation, heap sync switches, early depth, pipelines left out.
- **codec-d's `cool_fox` branch** (Graham): two-plane compose, TablePlan,
  residency and fallback heaps, XMA refill.
- **[FQY55kai/ZJOU-VICTORY](https://github.com/FQY55kai/ZJOU-VICTORY)**.
- **Geckomacabre** and **cxy0072019-sketch**: the texture read-back ("boats
  float").
- The CGBJ build (bake fixes).

## Contributors

Everyone with a commit in the history this repository was made from, besides
the maintainer:

9hvn9yt2vk-netizen, Abdellah K., Adika713, Advait Palve, AgneyaK, AlanQiang0418, alessiodeia, Andrea Casale, AnoHunted, Anoyarou, artor410, ashrafsdrop, avatarmanz, Aws, BaggyALPHA, BastienRdz, beloooo, Bloxive, borntofrag, broccolize, bvtterbroot, Calvix2k, Carlos Sant'Anna, cxccxc, Dathinel, David Palacios, Devin, Diego, Diogo Sousa, divyeshganta, DocBlack89, DoubleD17, Duff, EatCodeSleep2, Eduardo Bertozzi, Enzo Souza Duarte, ESAT, Exorion, feanorsun, fever308, FictionHub, FIocker, fluffyflattershy-afk, FrancescoGelosoEterea, Fuzeofficial, fxceless, Giuseppe Rainone, gomeaw, HailLucifer666, Henrique Bueno, heromike405-arch, hophaver, ifBars, imjustprism, Indy2l, ismailchaka1, itsRevela, Jake, jaschinski97-ops, Jeremy Goldberg, julio, justrealyme, KoLolX3, lameloball2813-ui, LaunchDoesntCode, LF2000 Builder, lloyd, lordon1a, Louis Faust, LUIS LARIOS, Luiz Gustavo Benicio Neves, Luiz Neves, Luiz Otavio Mello de Campos, Lux-Designs, Lyrnc, Maledetto, Manuel Pérez, Maraco91, marquezini, Marvis, mattkajorinc, meower, mgunes1311-lab, moe-miau, Mumogg, nathanbzrr, nino-exe, Nixitov, Noname0202, Nostyxx, NuraadGit, oddiums, Omeya Sawant, Oğuz Akın, Pedro Fortunato, pes7, pgm1207, quaternion, r4., raffclar, readmet3xt-lab, ryotdev, Saitken91, sawetco, Serph91P, sharan104, slatefield, SlopComp, spacede, tedin7, Tex, TG0000, Thomas Askharoun, UwUCammie, Vanthys, Vax, Vyacheslav Venglovsky, warmooff-ops, Yaekai, Yoshi-233, ZazaJr24, zocram4cc, 给伊莉雅补魔.

## Third-party software

Used at build or run time; none of it is copied into this repository except
where noted.

| Project | Licence | How it is used |
|---|---|---|
| [Wine](https://www.winehq.org/) | LGPL-2.1-or-later | Runs the layer on Linux. `scripts/linux/wine-11.22-server-views-rbtree.patch` is a backport of Wine's own commits 6a4b432 and 3217449 (Wine bug 60868) and stays under Wine's licence. |
| [vkd3d-proton](https://github.com/HansKristian-Work/vkd3d-proton) | LGPL-2.1 | Direct3D 12 on Vulkan |
| [DXVK](https://github.com/doitsujin/dxvk) | Zlib | DXGI on Vulkan |
| [Mesa / RADV](https://mesa3d.org/) | MIT | Vulkan driver |
| [lsfg-vk](https://github.com/PancakeTAS/lsfg-vk) | see project | Optional frame generation layer; needs the user's own copy of Lossless Scaling |
| [MangoHud](https://github.com/flightlessmango/MangoHud) | MIT | Optional overlay |
| [AMD FidelityFX SDK](https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK) | see project | Optional; the user supplies AMD's signed DLLs |
| [cargo-xwin](https://github.com/rust-cross/cargo-xwin) | MIT | Cross-builds the Windows executable on Linux |
| Rust crates | see `Cargo.lock` | anyhow, thiserror, clap, tracing, serde, toml, object, windows-rs, blake3, memchr, zlib-rs, walkdir, tempfile, opus-pure, png, zopfli and their dependencies |

**For reference only, no code taken:** [XCL](https://github.com/ivall/xcl)
(GPL-2.0-only) was read for how the same kind of title behaves under another
layer.

## Tools

Much of this fork's code was written with
[Claude Code](https://claude.com/claude-code).

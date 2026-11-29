## What this changes

<!-- One topic per pull request. What does it do, and why? -->

## How it was tested

<!-- Hardware (GPU, CPU, RAM), Mesa / Wine / vkd3d-proton versions, the
launcher command. Frame times before and after if it is about speed. -->

## Checklist

- [ ] I read [docs/clean-room.md](../docs/clean-room.md). This contains no
      game files, decompiled code, title offsets or byte signatures, keys or
      leaked SDK material, and does not name the game or its publisher.
- [ ] `scripts/clean-room-check.sh` passes.
- [ ] Clippy is clean (`-D warnings`) and the code is formatted (`cargo fmt`).
- [ ] New behaviour is behind a `VICTORY_...` switch, documented where it is
      read, or the default change is measured above.
- [ ] Every commit is signed off (`git commit -s`).

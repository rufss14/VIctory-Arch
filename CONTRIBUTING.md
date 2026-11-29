# Contributing to VIctory-Arch

Thanks for helping. Every kind of help counts: bug reports with good logs,
testing on other hardware, documentation, and code.

## Before anything else: the clean-room rules

Read [docs/clean-room.md](docs/clean-room.md). In short:

- No game files, dumps, decompiled code, keys or leaked SDK material, ever.
- Do not name the commercial game, its publisher or engine: write "the title".
- No title-specific patches (offsets, byte signatures, one game's formats).
- Do not link to places that share game files.

Pull requests and issues that break these rules are closed and may be
deleted. This keeps the project online for everyone.

## Reporting a bug

1. Search the [issues](../../issues) first.
2. Open a new issue with the **Bug report** form. Give your GPU, driver
   (Mesa version), Wine and vkd3d-proton versions, the launcher command and
   what you saw.
3. Attach the log as a file. Remove paths with your user name if you like.
   Do not attach screenshots of the game or anything from its files.

## Your first code contribution

If you are new to GitHub, this is the whole flow:

1. **Fork** this repository (the "Fork" button at the top right). You get
   your own copy under your account.
2. **Clone** your fork and make a branch:
   ```sh
   git clone https://github.com/<you>/VIctory-Arch
   cd VIctory-Arch
   git checkout -b fix/short-description
   cargo xtask install-hooks          # the asset-policy check runs before each commit
   ```
3. **Change** the code. Keep one pull request to one topic.
4. **Check** it:
   ```sh
   scripts/clean-room-check.sh
   cargo xwin clippy --locked --target x86_64-pc-windows-msvc --workspace --all-targets -- -D warnings
   cargo fmt --all
   ```
   On Windows: `cargo clippy --workspace --all-targets --locked -- -D warnings`
   and `cargo test --workspace --locked`.
5. **Commit with a sign-off** (`-s` adds the `Signed-off-by:` line, see
   below), then push to your fork:
   ```sh
   git commit -s -m "gpu: what changed and why"
   git push -u origin fix/short-description
   ```
6. **Open a pull request** on GitHub from your branch to `main` here. Fill
   in the template. CI runs the checks; a maintainer reviews it and may ask
   for changes. Push more commits to the same branch to update it.

Issues labelled `good first issue` are a good place to start.

## Sign-off (DCO)

Every commit needs a line like this at the end of its message:

```
Signed-off-by: Your Name <your-email-or-github-noreply-address>
```

`git commit -s` adds it. With it you certify the
[Developer Certificate of Origin](https://developercertificate.org/): that
you wrote the change, or otherwise have the right to submit it under the
project's licence. You may use your GitHub no-reply address.

## Code style

- Rust, formatted by `cargo fmt` (`rustfmt.toml`); clippy clean with
  `-D warnings`.
- Every `VICTORY_...` switch is documented in a comment where the code
  reads it. New behaviour is off by default until it is measured.
- Say in the pull request what you measured and on what hardware: frame
  times, before and after.
- Comments explain why. Describe a title's behaviour in your own words,
  without offsets into its code.

## Licence

By contributing you agree that your work is distributed under the
[GPL-3.0-or-later](LICENSE). You keep the copyright in your contribution.
Contributors are listed in [CREDITS.md](CREDITS.md) and in the history.

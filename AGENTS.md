# Working with this repository

This is laputa-systems/rattle, a diverged fork of anthropics/rattle that publishes a prebuilt toolchain. Read the [Fleet Creed](https://github.com/laputa-systems/stuff/blob/main/docs/charter.md) before design or steering decisions, and the fork's [charter](docs/charter.md) for what it owns and will not become. The [release procedure](docs/release.md) says how a build becomes a release.

## Fork rules

- `antt/`, `rattle/`, `skills/` and `x86-model/` are upstream's and stay byte for byte equal to it. `upstream.lock.json` records the commit and its trees, and `make lint` fails on drift. A change to them is a deliberate fork patch with its own review.
- Everything the fork adds lives at the repository root, in `scripts/`, `docs/` and `.github/`. Fleet automation is XSH, run through the pinned launcher `scripts/xsh/run`. `scripts/verify-static-elf` is Stuff's verifier, copied unchanged and run with `python3 -I`.
- Never open an issue or a pull request upstream. Upstream is not maintained.
- Target x86-64 Linux with a static musl link and nothing else. A build for aarch64 or macOS cannot exist: see [release](docs/release.md#targets).

## Commands

Run everything from the repository root.

| Command | What it does |
|---|---|
| `make test` | The fork layer's unit checks, in under a second: names, checksums, release notes, the lock, and the parts of the proof pipeline that need no compiler (reading the logic's libraries from `rattle/bazel/BUILD.bazel`, hashing one, and ordering the standard library's crates). It does not build the compiler or prove anything. |
| `make lint` | Fails if `antt/`, `rattle/`, `skills/` or `x86-model/` differ from the commit in `upstream.lock.json`. |
| `make clean` | Removes `dist/`, the packaging output. `make distclean` also removes `rattle/build`, the bootstrap's output. |
| `make package`, `make verify`, `make publish` | The release steps. They need a bootstrapped compiler and a build host, so no workflow runs them. See [release](docs/release.md). |

CI runs `make test` and `make lint` and nothing heavier: the bootstrap takes four to six hours and the proof check of the standard library takes longer, so both run on a build host.

Rattle is a Rust-like language whose contracts and proofs are written in AnTT, a proof assistant. Neither is Rust, Lean or Agda, so read the matching skill before you write any.

| To write | Read |
|---|---|
| Rattle code, contracts or proofs (`.rt` files, `specs/`, `proofs/`) | [skills/rattle/SKILL.md](skills/rattle/SKILL.md), then the one below |
| AnTT definitions or proofs (`.antt` files) | [skills/antt/SKILL.md](skills/antt/SKILL.md) |

The compiler has to be [built from source](rattle/README.md#building-from-source) first, which takes hours. Check for `rattle/build/rattle` before you start that.

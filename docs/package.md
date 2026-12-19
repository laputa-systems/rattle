# Rattle toolchain, x86-64 Linux

This archive holds Rattle's compiler built from upstream's source (anthropics/rattle) with a static musl link, and the trees it reads to check and compile a program. It runs on x86-64 Linux only. Rattle is a research preview that upstream does not maintain, and it is not security audited.

- `bin/rattle`: the compiler. It is statically linked and needs nothing installed.
- `share/rattle/`: the standard library's crates, the logic that proofs are checked against, the generated call table, and the example program `rattle/tests/programs/cat`.
- `licenses/`: the licenses and notices of everything in the compiler.

The release's receipt names the source commit, the toolchain that built it, and the check that its last two bootstrap stages were byte for byte equal.

## Checking and compiling a program

`rattle` takes one step per invocation. A program is built from its crates' interfaces, contracts and theorems, which `rattle` checks against the logic. Every step takes `--library-crates core,os,access,heap,global,alloc,std`, `--crate-name NAME`, `--threads N` and `--output FILE`. The steps that prove also take `--untracked`, `--logic-hashes share/rattle/logic.hashes`, one `--logic NAME=share/rattle/FOLDER` for each entry of `share/rattle/logic.json`, and `--checked-logic DIR`, the output of the `logic` step.

For each crate, in dependency order, run `interface` and `codegen-interface` on its sources and the interfaces of its dependencies, then `contracts`, `theorem` and `typing` for a library, or `theorem` for a program. The `verdict` step takes the typing outputs of every crate below the program and the program's theorem, and writes the executable only if all of it checks. The order and the options are those of upstream's `rattle/tests/programs/variants.sh`, and the fork's `scripts/prove.xsh` runs them for the standard library and the example. Checking the standard library once takes a long time and a few gigabytes per step.

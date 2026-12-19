# Rattle feasibility

This page records the measured evidence behind the decision to invest further in Rattle, or not. The decision turns on one question: can agents improve Rattle faster than the cost of maintaining its proofs accumulates? It is a research record. It is not a support statement: the fork's `main` distributes upstream's toolchain unchanged (see the [charter](charter.md)).

## Phase I: distribution (2026-12-19)

- The self-hosted bootstrap converged: the stage 4 and stage 5 compilers are byte-identical.
- The prebuilt x86-64 Linux toolchain is published as [release-89219c7a](https://github.com/laputa-systems/rattle/releases/tag/release-89219c7a3c973fe91df6983f9f4420112890830e): 38 MB, static musl, with the musl provenance caveat tracked as RATL-1.
- From the unpacked archive, proving the standard library and the `cat` example and running the compiled `cat` took 487 s cold, at an 11.5 GB peak. That number covers only a cold check of the whole logic and standard library, and says nothing about interactive development.

## Phase II: open questions

Three lanes work from the published toolchain and the pinned upstream commit, each on its own `exp/` branch:

| Lane | Question | Evidence it records |
| --- | --- | --- |
| A, dogfood | How hard is porting real Rust code, and how much effort does functional verification take? | `stuff-cargo-shard`, then `stuff-url`, proved functionally equivalent to the original Rust. Dialect changes, proof volume, agent cost and unsupported operations. |
| B, performance | How fast is the warm verified edit-to-executable loop, alone and with four concurrent agents? | Proof generation, proof checking, compilation and linking timed separately, against the fleet's Forge and rustc baselines. AnTT cache correctness. |
| C, evolution | Is extending the compiler itself economically feasible? | A standard-library operation with its contract, a frontend fix with a regression test, a backend optimization with its proof, and a later change that forces a proof update, all rechecked through AnTT. Tokens, time, failed attempts and rebuild cost. |

## Phase II, lane B: performance (work in progress, 2026-12-19)

Status: interrupted by the campaign pause. No verdict yet. All numbers come from a shared host (Threadripper, 32 CPUs, load 45 to 127) in an 8-CPU slot. They are provisional.

The driver is `scripts/loop.xsh`, on this branch only. It runs prove.xsh's steps for a workspace on the standard library. It skips a step only when a key matches: the key covers the compiler, the step's arguments, the content of every file and folder they name, each crate's whole folder and the digests recorded for earlier outputs. In `sound` mode it deletes antt's `.cache` beside a step's output before running the step, as the Bazel rules do. Run it as `XSH_MODULE_PATH=scripts sh scripts/xsh/xsh-run x86_64-unknown-linux-musl scripts/xsh/xsh-runtime.lock scripts/loop.xsh -- RATTLE TREE OUT 8 sound roots=rattle/tests/programs/quadratic/roots solve=rattle/tests/programs/quadratic/solve=roots`. TREE is the release's `share/rattle` with `rattle/tests/programs/quadratic` copied in.

- **Clean verification**: proving the standard library and cat took 987 s, and the library plus quadratic's roots and solve took 824 s. Most of it is four steps: theorem core (275 to 372 s), theorem std (227 to 275 s), contracts core (75 to 89 s) and contracts std (46 to 58 s). The verdict (link and compile) took 36 to 44 s and the logic step 24 to 31 s. Peak RSS was 8.2 GB, in theorem std.
- **No-op**: every step was skipped and the existing verdict ran correctly. Its wall time was not captured, because BusyBox `date` lacks `%N`.
- **Small function edit** (solve's `a != 0.0`): 59 to 61 s, of which the verdict is 34 to 54 s and theorem solve 4 to 6 s. Target ≤1 s: missed.
- **Contract-preserving edit in roots**: 39 to 49 s. The roots contracts were byte-identical, so the dependent theorem of solve was skipped, but the verdict reran. Target ≤2 s: missed.
- **Contract change in the small crate roots** (a requires added to `root_or_nan`): 52 to 55 s, including theorem solve. Target ≤5 s: missed.
- **Contract-preserving edit in the standard library** (a private function added to os): 50 to 53 s. std was not reproved, because its inputs from os were unchanged.
- **The floor**: every edit pays for a whole-program verdict, 34 to 54 s and about 76 s of CPU. The proofs themselves take 3 to 6 s per small crate.
- **Cache correctness**: so far, no stale proof has been accepted. A broken callee contract (`& 2047` changed to `& 4095`) fails at theorem roots in both modes. A strengthened callee requires fails at theorem solve in both modes, sound and with antt's caches kept. The standard-library negative case (N3) and the keep-cache S1 case have not run.
- **Not done**: the standard-library negative case; the run with four concurrent agents; the rustc and Forge baselines for stuff-cargo-shard (archives downloaded and checked); a perf split of proof generation against antt checking; the verdict.

Each lane adds its findings here. The verdict comes last, from these measurements.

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

Each lane adds its findings here. The verdict comes last, from these measurements.

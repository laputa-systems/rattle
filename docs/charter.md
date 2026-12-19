# Rattle Fork Charter

**Publish the toolchain, not a new compiler. Keep upstream's trees byte for byte.**

This fork exists because upstream anthropics/rattle ships source only: a first build takes four to six hours on twelve cores. The fork owns the prebuilt toolchain, the proof that it is what upstream's source builds, and the fleet layer that keeps that cheap to maintain. Rattle itself stays upstream's: a research preview that is no longer maintained and takes no contributions.

- **Own the publication.** Build upstream's `bootstrap.sh` on a host, check that its last two stages match byte for byte, package the result, prove a program with it from an empty directory, and publish the archive with a receipt that names the source commit, the toolchain identities and the self-check. A release says what it is and what it does not prove.
- **Keep upstream's trees unchanged.** `antt/`, `rattle/`, `skills/` and `x86-model/` equal upstream's trees, and `upstream.lock.json` records them. A change to one is a deliberate fork patch with its own review, not a side effect of the fleet layer. Do not add features, fix soundness holes or port the compiler to other targets here: upstream's threat model lists its known holes, and a fork that quietly changes the compiler owns every one of them.
- **Do not claim more than x86-64 Linux.** The compiler and its backend target x86-64 Linux only, so the fork builds one static musl target and no others. It does not fake an aarch64 or macOS build.
- **Spend CI minutes on the fleet layer.** A pull request runs the checks that guard the fork's own files and its relation to upstream. The hours-long bootstrap and the proof of the standard library run on a build host under a slot, never on every change.

Read the [release procedure](release.md) for how a build becomes a release. This is the fork's part of the [Fleet Creed](https://github.com/laputa-systems/stuff/blob/main/docs/charter.md).

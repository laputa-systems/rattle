Prefix: RATL
Next: 3
### RATL-1 · P2 · The released toolchain links rustup's GCC-built musl objects and waives the fleet static check

- **Area:** Release
- **Where:** scripts/build.xsh:155-163 (static check and GCC caveat); docs/release.md; release-89219c7a3c973fe91df6983f9f4420112890830e receipt
- **Problem:** rattle-x86_64-unknown-linux-musl is static (no PT_INTERP, no DT_NEEDED) but its musl libc.a and crt1.o come from the rustup toolchain, built with GCC 9.4.0. Stuff's verify-static-elf rejects that, and build.xsh accepts exactly that one failure and records it as a receipt caveat. The fleet rule requires pinned musl link provenance, so the archive is not a compliant owned Linux deliverable.
- **Recommendation:** Link the bootstrap's final compiler against the fleet musl (docker/musl image or buildlib's pinned musl sysroot), rebuild the prerelease, and delete the GCC-caveat acceptance from build.xsh so the static check passes unmodified.
- **Fix with:** none
- **Effort:** M

### RATL-2 · P3 · A toolchain release takes about eight hours and cannot finish in one build slot

- **Area:** Release
- **Where:** rattle/bootstrap.sh (upstream); scripts/build.xsh; docs/release.md
- **Problem:** The prerelease bootstrap took 6h16m for stages 0–1 and 1h45m for stages 2–5 on an 8-CPU, 16 GiB slot, so it had to be split across two runs to stay under the 10-hour cpu-slot limit. It also needed GNU coreutils, findutils, grep, sed and gawk ahead of BusyBox on PATH, and stage 2 once failed with `wait: pid N is not a child of this shell` (unproven: PID reuse at pid_max 32768; a private PID namespace avoided it).
- **Recommendation:** Make scripts/build.xsh run the bootstrap as resumable stages with verified stage outputs kept between runs, require the GNU tools it needs explicitly, and run stage 2 in a private PID namespace; then measure whether stage 0–1 can reuse the previous release's stage-1 compiler.
- **Fix with:** none
- **Effort:** L


##! Names, checksums and trees of the Rattle toolchain release.

## The only target the compiler and its backend support.
export const target = "x86_64-unknown-linux-musl"

## The archive that carries the toolchain.
export const archive = "rattle-x86_64-unknown-linux-musl.tar.xz"

## The release asset that records how the archive was built.
export const receipt = "rattle-x86_64-unknown-linux-musl.receipt.json"

## The trees that the fork takes from upstream and never edits.
export const upstream_trees = ["antt", "rattle", "skills", "x86-model"]

## The tag of a release built from a commit.
export pure release_tag(sha: Str) -> Str { "release-" + sha }

pure is_hex(value: Str, length: Int) -> Bool {
  value.count_chars() == length and rx"^[0-9a-f]+$".matches(value)
}

## A commit or tree object name.
export pure is_object_name(value: Str) -> Bool { is_hex(value, 40) }

## A SHA-256 digest.
export pure is_digest(value: Str) -> Bool { is_hex(value, 64) }

## The lines of a SHA256SUMS file, sorted by name.
export pure render_sums(entries: Map[Str]) -> Str {
  [f"{entries.get(name) ?? ""}  {name}\n" for name in entries.keys() |> sort |> collect()].join("")
}

## The digests that a SHA256SUMS file lists, by file name.
export pure parse_sums(text: Str) -> Result[Map[Str], Error] {
  var entries: Map[Str] = {}
  for line in text.split("\n") {
    continue when line == ""
    let digest = line[0..64]
    fail f"not a SHA256SUMS line: {line}" unless is_digest(digest) and line[64..66] == "  "
    let name = line[66..]
    fail f"unsafe file name in SHA256SUMS: {name}" when name == "" or "/" in name
    fail f"duplicate file name in SHA256SUMS: {name}" when name in entries
    entries = entries.set(name, digest)
  }

  Ok(entries)
}

## What differs between the trees that the lock records and the trees that a commit has.
export pure tree_drift(locked: Map[Str], actual: Map[Str]) -> List[Str] {
  var rows: List[Str] = []
  for name in upstream_trees {
    let want = locked.get(name) ?? ""
    let have = actual.get(name) ?? ""
    rows += [f"{name}: the lock has {want}, the commit has {have}"] when want != have
  }

  rows
}

## A target of the fleet's platform floor that has no build, with the reason.
export type Skipped = {target: Str, reason: Str}

## The targets of the fleet's platform floor that the toolchain cannot be built for, as the receipt records them.
export pure skipped() -> List[Skipped] {
  [
    Skipped(
      target: "aarch64-unknown-linux-musl",
      reason: "The compiler's backend, its proof logic and the model that the proofs rest on describe x86-64 only (compiler/backend/x86, x86-model/x86-user), so it has no aarch64 code generator and cannot compile for or run on aarch64. Its stated assumptions are an x86-64-v3 processor and Linux 6.18 (docs/THREAT_MODEL.md).",
    ),
    Skipped(
      target: "aarch64-apple-darwin",
      reason: "The compiler emits x86-64 Linux executables that call the Linux kernel directly, and its proofs assume that kernel (docs/THREAT_MODEL.md). It has no Mach-O backend and no Darwin system-call model, and the bootstrap builds its image for x86_64-unknown-linux-musl only.",
    ),
  ]
}

## The release notes: what built the archive, and where its source is.
export pure notes(sha: Str, upstream: Str, bootstrap: Str, archive_digest: Str) -> Str {
  [
    f"Prebuilt Rattle toolchain for x86_64 Linux with a static musl link, built from {sha}.",
    "",
    f"- Source: https://github.com/laputa-systems/rattle/tree/{sha}, with antt, rattle, skills and x86-model identical to upstream anthropics/rattle at {upstream}.",
    f"- The compiler is build/rattle of upstream's bootstrap.sh, whose stages 4 and 5 were byte for byte equal: sha256 {bootstrap}.",
    f"- {archive}: sha256 {archive_digest}. SHA256SUMS lists every asset, and {receipt} records the build.",
    "- Rattle is a research preview that upstream no longer maintains. It supports only x86-64 Linux, so there is no aarch64 or macOS build.",
    "",
  ].join("\n")
}

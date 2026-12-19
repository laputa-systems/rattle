##! The fast checks of the fork layer: names, checksums, release notes and the trees that upstream owns.

use fork
use logic
use package
use prove
use toolchain

pure repeat(text: Str, count: Int) -> Str { [text for _ in range(count)].join("") }

let zeros = repeat("0", 64)
let ones = repeat("1", 64)
let commit = repeat("a", 40)

assert toolchain.release_tag(commit) == f"release-{commit}"
assert toolchain.archive == "rattle-x86_64-unknown-linux-musl.tar.xz"
assert toolchain.is_digest(zeros) and ! toolchain.is_digest(zeros + "0") and ! toolchain.is_digest(repeat("G", 64))
assert toolchain.is_object_name(commit) and ! toolchain.is_object_name(zeros)

let rendered = toolchain.render_sums({"b.tar.xz": ones, "a.json": zeros})
assert rendered == f"{zeros}  a.json\n{ones}  b.tar.xz\n"
let parsed = toolchain.parse_sums(rendered)?
assert (parsed.get("a.json") ?? "") == zeros and (parsed.get("b.tar.xz") ?? "") == ones and parsed.len() == 2
assert toolchain.parse_sums("")?.len() == 0
assert toolchain.parse_sums(f"{zeros} a\n") is Err(_)
assert toolchain.parse_sums(f"{zeros}  dir/a\n") is Err(_)
assert toolchain.parse_sums(f"{zeros}  a\n{ones}  a\n") is Err(_)

let trees: Map[Str] = {antt: "1", rattle: "2", skills: "3", "x86-model": "4"}
assert toolchain.tree_drift(trees, trees).is_empty()
assert toolchain.tree_drift(trees, trees.set("rattle", "5")) == ["rattle: the lock has 2, the commit has 5"]
assert toolchain.tree_drift(trees, {antt: "1"}).len() == 3

let notes = toolchain.notes(commit, ones[0..40], zeros, ones)
assert commit in notes and zeros in notes and "x86-64 Linux" in notes and toolchain.receipt in notes

let root = path.absolute(p".")?
let lock = fork.read_lock(root)?
assert lock.upstream == "anthropics/rattle"
let drift = fork.drift(root, "HEAD")?
assert drift.is_empty() ?? false

let libraries = logic.read_libraries(root, "linux_logic", "call-table/src")?
assert libraries.len() > 30
assert libraries[libraries.len() - 1].name == "RattleLinuxHost" and libraries[libraries.len() - 1].folder == "rattle/logic/linux/host/src"
assert libraries[0].name == "std" and libraries[0].folder == "antt/lib/src"
for library in libraries {
  if library.folder != "call-table/src" {
    assert (root / library.folder).is_dir() ?? false
  }
}

let std_hash = logic.hash_lines(root, [libraries[0]], root / "rattle/bazel/hash_library.sh")?
assert rx"^std [0-9a-f]{64} Algebra.antt ".matches(std_hash)

var deps: Map[List[Str]] = {}
for crate in package.library_crates {
  let build = (root / f"rattle/library/{crate}/BUILD.bazel").read_text()?
  let own = if crate == "core" { [] } else { ["core"] + prove.refs(build) }
  for dependency in own {
    assert dependency in package.library_crates
  }

  deps = deps.set(crate, own)
}

assert prove.below("core", deps).is_empty()
assert prove.below("std", deps)[0] == "core"
assert prove.below("std", deps).len() == package.library_crates.len() - 1
assert prove.refs("deps = [\"//library/b\", \"//library/a\", \"//library/b\"]") == ["a", "b"]
assert prove.unproved_modules("  unproved = [\n    \"x\",\n    \"y\",\n  ],\n") == ["x", "y"]
assert prove.unproved_modules("  unproved = [\"z\"],\n") == ["z"]
assert prove.unproved_modules("name = \"p\",\n").is_empty()
assert ! prove.unproved_modules((root / "rattle/library/std/BUILD.bazel").read_text()?).is_empty()

let example = root / package.example
assert (example / "src/main.rt").exists()? and (example / "proofs/Lib.antt").exists()? and (example / "specs/Lib.antt").exists()?

print "selftest: ok"

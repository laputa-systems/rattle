##! Assembles the files of the Rattle toolchain package: the compiler, and what it needs to check and compile a program.

use logic

## The standard library's crates, which a program's proofs and code build on.
export const library_crates = ["core", "os", "access", "heap", "global", "alloc", "std"]

## The example program that the package ships, and that its verification proves and runs.
export const example = "rattle/tests/programs/cat"

proc copy_folder(source: Path, tree: Path, folder: Str) [fs, process, error] -> Result[Unit, Error] {
  let from = source / folder
  let to = tree / folder
  run mkdir -p $to
  run cp -RL $from/. $to
  Ok(())
}

## A file of the checkout and its name in the package's licenses folder.
export type Notice = {source: Str, name: Str}

## The licenses and notices that the package carries, besides those of the third-party crates.
export pure notices() -> List[Notice] {
  [
    Notice(source: "LICENSE", name: "LICENSE"),
    Notice(source: "NOTICE", name: "NOTICE"),
    Notice(source: "rattle/LICENSE", name: "rattle-LICENSE"),
    Notice(source: "rattle/NOTICE", name: "rattle-NOTICE"),
    Notice(source: "antt/LICENSE", name: "antt-LICENSE"),
    Notice(source: "antt/NOTICE.md", name: "antt-NOTICE.md"),
  ]
}

## Lays out the package's tree below `tree`, from a checkout whose compiler has been bootstrapped: its checked logic,
## its library, the call table that the bootstrap wrote, and the example. Writes logic.json and logic.hashes.
export proc stage(checkout: Path, tree: Path) [fs, process, error] -> Result[Unit, Error] {
  let call_table = "call-table/src"
  let libraries = logic.read_libraries(checkout, "linux_logic", call_table)?
  let generated = checkout / "rattle/build/call-table"
  fail "the bootstrap has not written rattle/build/call-table" unless generated.is_dir() ?? false

  for library in libraries {
    if library.folder != call_table {
      copy_folder(checkout, tree, library.folder)?
    }
  }

  copy_folder(checkout, tree, "rattle/build/call-table")?
  run mv $tree/rattle/build/call-table $tree/call-table
  run rmdir $tree/rattle/build
  for crate in library_crates {
    copy_folder(checkout, tree, f"rattle/library/{crate}")?
    run rm -rf $tree/rattle/library/$crate/tests
  }

  copy_folder(checkout, tree, example)?
  run rm -rf $tree/$example/vectored
  (tree / "logic.json").write(json.encode(libraries)?)?
  let hashes = logic.hash_lines(tree, libraries, checkout / "rattle/bazel/hash_library.sh")?
  (tree / "logic.hashes").write(hashes)?
  Ok(())
}

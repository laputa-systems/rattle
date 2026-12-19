##! Proves a Rattle program and compiles it with the compiler's own steps, as rattle/tests/programs/variants.sh does, but with no Bazel.
##! The tree holds the library, the logic and the program, laid out as in upstream's repository, with logic.json and logic.hashes.

use logic

const standard = ["core", "os", "access", "heap", "global", "alloc", "std"]

type Context = {rattle: Path, tree: Path, out: Path, threads: Int, hashes: Path, libraries: List[logic.Library], deps: Map[List[Str]], unproved: Map[List[Str]]}

## The crates that a build file names below //library/, in order and once each.
export pure refs(build: Str) -> List[Str] {
  let pieces = build.split("\"//library/")
  var found: List[Str] = []
  for piece in pieces[1..] {
    let name = piece.split("\"")[0]
    found += [name] unless name in found
  }

  found |> sort |> collect()
}

## The modules that a build file's `unproved` leaves out of a crate's theorem.
export pure unproved_modules(build: Str) -> List[Str] {
  var found: List[Str] = []
  var inside = false
  for line in build.split("\n") {
    let text = line.trim()
    if inside {
      if text.starts_with("]") {
        inside = false
      } else {
        found += logic.quoted(text)
      }
    } else if text.starts_with("unproved = [") {
      if text.ends_with("],") {
        found += logic.quoted(text)
      } else {
        inside = true
      }
    }
  }

  found
}

## The crates below one, in link order, each once.
export pure below(name: Str, deps: Map[List[Str]]) -> List[Str] {
  var found: List[Str] = []
  for next in deps.get(name) ?? [] {
    for item in below(next, deps) + [next] {
      found += [item] unless item in found
    }
  }

  found
}

proc crate_deps(tree: Path, folder: Str, name: Str) [fs, error] -> Result[List[Str], Error] {
  let build = (tree / folder / "BUILD.bazel").read_text()?
  Ok(if name == "core" { [] } else { ["core"] + refs(build) })
}

proc files(tree: Path, folder: Str, option: Str) [fs, error] -> Result[List[Str], Error] {
  let root = tree / folder
  var words: List[Str] = []
  if root.is_dir() ?? false {
    let found = [f"{entry.path.relative_to(root)}" for entry in fs.walk(root, gitignore: false, hidden: true, stat: false)? if entry.ext == "antt"] |> sort |> collect()
    for name in found {
      let path = root / name
      words += [option, f"{name}={path}"]
    }
  }

  Ok(words)
}

proc step(context: Context, kind: Str, name: Str, proving: Bool, rest: List[Str]) [process, error] -> Result[Unit, Error] {
  let output = context.out / f"{name}.{kind}"
  let threads = f"{context.threads}"
  var argv = [kind, "--library-crates", standard.join(","), "--crate-name", name, "--threads", threads, "--output", f"{output}"]
  for module in context.unproved.get(name) ?? [] {
    argv += ["--unproved-module", module]
  }

  argv += ["--untracked", "--logic-hashes", f"{context.hashes}"] when proving or kind == "logic"
  if proving or kind == "logic" {
    for library in context.libraries {
      let folder = context.tree / library.folder
      argv += ["--logic", f"{library.name}={folder}"]
    }
  }

  if proving and kind != "logic" {
    argv += ["--checked-logic", f"{context.out / "core.logic"}"]
  }

  argv += rest
  let rattle = context.rattle
  let done = run.capture --text $rattle @argv
  fail f"rattle {kind} {name} exited with {done.status.exit_code()?}\n{done.stderr}" unless done.status.ok
  Ok(())
}

proc outputs(context: Context, kind: Str, option: Str, names: List[Str]) [] -> List[Str] {
  var words: List[Str] = []
  for name in names {
    let path = context.out / f"{name}.{kind}"
    words += [option] when option != ""
    words += [f"{path}"]
  }

  words
}

proc build_crate(context: Context, name: Str, folder: Str, is_program: Bool) [fs, process, error] -> Result[Unit, Error] {
  let tree = context.tree
  let direct = context.deps.get(name) ?? []
  let main = tree / folder / "src/main.rt"
  let root = if is_program { main } else { tree / folder / "src/lib.rt" }
  let source = outputs(context, "interface", "--interface", direct) + outputs(context, "codegen-interface", "--codegen-interface", direct) + [f"{root}"]
  step(context, "interface", name, false, source)?
  step(context, "codegen-interface", name, false, source)?

  let lower = below(name, context.deps)
  var read: List[Str] = []
  for item in [item for item in lower if item in standard] + direct {
    read += [item] unless item in read
  }

  let contracts = outputs(context, "contracts", "--contracts", read)
  let proofs = files(tree, f"{folder}/proofs", "--antt")?
  if is_program {
    let specs = files(tree, f"{folder}/specs", "--spec")?
    step(context, "theorem", name, true, source + contracts + specs + proofs)?
    return Ok(())
  }

  let specs = files(tree, f"{folder}/specs", "--antt")?
  var impls: List[Str] = []
  for index in range(proofs.len()) {
    if index % 2 == 1 and proofs[index].starts_with("Impls") {
      impls += ["--antt", f"../proofs/{proofs[index]}"]
    }
  }

  step(context, "contracts", name, true, source + contracts + specs + impls)?
  let own = outputs(context, "contracts", "--contracts", [name])
  step(context, "theorem", name, true, source + contracts + own + proofs)?
  let theorem = f"{context.out / f"{name}.theorem"}"
  step(context, "typing", name, true, outputs(context, "contracts", "--contracts", lower) + [theorem])?
  Ok(())
}

## Proves the standard library and the program in the folder below the tree, and writes its verdict, an executable, to `out/NAME.verdict`.
export proc prove(rattle: Path, tree: Path, out: Path, program: Str, threads: Int) [fs, process, error] -> Result[Path, Error] {
  let parts = program.split("/")
  let name = parts[parts.len() - 1]
  fail f"{program} is not a folder of the tree" unless (tree / program).is_dir() ?? false
  let libraries = json.read(tree / "logic.json")?.require(List[logic.Library])?
  var deps: Map[List[Str]] = {}
  var unproved: Map[List[Str]] = {}
  var folders: Map[Str] = {}
  for item in standard + [name] {
    let folder = if item == name { program } else { f"rattle/library/{item}" }
    folders = folders.set(item, folder)
    deps = deps.set(item, crate_deps(tree, folder, item)?)
    unproved = unproved.set(item, unproved_modules((tree / folder / "BUILD.bazel").read_text()?))
  }

  run mkdir -p $out
  let context = Context(rattle:, tree:, out:, threads:, hashes: tree / "logic.hashes", libraries:, deps:, unproved:)
  step(context, "logic", "core", false, [])?
  for item in below("std", deps) + ["std"] {
    build_crate(context, item, folders.get(item)?, false)?
  }

  build_crate(context, name, program, true)?
  let lower = below(name, deps)
  step(context, "verdict", name, true, outputs(context, "typing", "", lower) + [f"{out / f"{name}.theorem"}"])?
  Ok(out / f"{name}.verdict")
}

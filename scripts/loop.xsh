##! Proves a workspace on the standard library with the steps of prove.xsh, and reruns only the steps whose inputs changed.
##! Each step's key is the compiler, its arguments and the content of every file and folder that they name, with an
##! earlier step's output standing for the digest recorded when it was written. A step whose key matches the one
##! recorded beside its output is not run. Unless --keep-cache is given, antt's cache beside a step's output is removed
##! before the step runs, as the Bazel rules do, so no verdict rests on that cache.
##! usage: loop.xsh RATTLE TREE OUT THREADS (sound|keep-cache) CRATE... where CRATE is NAME=FOLDER[=DEP,DEP]; the last is the program.

use logic
use prove

const standard = ["core", "os", "access", "heap", "global", "alloc", "std"]

type Context = {rattle: Path, compiler: Str, tree: Path, out: Path, threads: Int, keep: Bool, hashes: Path, libraries: List[logic.Library], deps: Map[List[Str]], unproved: Map[List[Str]]}

var digests: Map[Str] = {}
var timings = ""

proc text_digest(text: Str) [] -> Str {
  hash.sha256(bytes.from_text(text)).hex()
}

proc recorded(path: Path) [fs, error] -> Result[Str?, Error] {
  let record = Path(f"{path}.key")
  return Ok(null) unless record.exists()?
  let lines = record.read_text()?.split("\n")
  Ok(if lines.len() >= 2 { lines[1] } else { null })
}

proc digest_of(path: Path) [fs, error] -> Result[Str, Error] {
  let name = f"{path}"
  return Ok(digests.get(name) ?? "") when name in digests
  let made = recorded(path)?
  var found = ""
  if made != null {
    found = made
  } else if path.is_dir()? {
    let entries = [f"{entry.path.relative_to(path)}" for entry in fs.walk(path, gitignore: false, hidden: true, stat: false)? if entry.kind == "file"] |> sort |> collect()
    var listing = ""
    for entry in entries {
      let sum = hash.sha256(path / entry)?.hex()
      listing += f"{entry} {sum}\n"
    }
    found = text_digest(listing)
  } else {
    found = hash.sha256(path)?.hex()
  }
  digests = digests.set(name, found)
  Ok(found)
}

proc word_digest(word: Str) [fs, error] -> Result[Str, Error] {
  let pieces = word.split("=")
  let candidate = if pieces.len() == 2 { pieces[1] } else { word }
  return Ok("") unless candidate.starts_with("/")
  let path = Path(candidate)
  return Ok("") unless path.exists()?
  return digest_of(path.parent().parent()) when candidate.ends_with("/src/lib.rt") or candidate.ends_with("/src/main.rt")
  digest_of(path)
}

## The digest of what a step wrote: its output and the files beside it, but not antt's cache or the keys.
proc output_digest(output: Path) [fs, error] -> Result[Str, Error] {
  let base = output.name()
  let names = [entry.name for entry in fs.children(output.parent())? if entry.kind == "file" and (entry.name == base or entry.name.starts_with(base + ".")) and !entry.name.ends_with(".key")] |> sort |> collect()
  var listing = ""
  for name in names {
    let sum = hash.sha256(output.parent() / name)?.hex()
    listing += f"{name} {sum}\n"
  }
  Ok(text_digest(listing))
}

proc step(context: Context, kind: Str, name: Str, proving: Bool, rest: List[Str]) [fs, process, time, error] -> Result[Unit, Error] {
  let started = time.now()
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

  var manifest = f"compiler {context.compiler}\n"
  var after_output = false
  for word in argv {
    let sum = if after_output { "" } else { word_digest(word)? }
    manifest += f"{word} {sum}\n"
    after_output = word == "--output"
  }
  let key = text_digest(manifest)
  let record = Path(f"{output}.key")
  let before = if record.exists()? { record.read_text()?.split("\n")[0] } else { "" }
  if before == key and output.exists()? {
    timings += f"{kind} {name} skipped {time.now() - started}\n"
    return Ok(())
  }

  record.remove()? when record.exists()?
  let cache = Path(f"{output}.cache")
  run rm -rf $cache unless context.keep
  let rattle = context.rattle
  let done = run.capture --text $rattle @argv
  fail f"rattle {kind} {name} exited with {done.status.exit_code()?}\n{done.stderr}" unless done.status.ok
  let made = if output.is_dir()? { digest_of(output)? } else { output_digest(output)? }
  record.write(f"{key}\n{made}\n")?
  digests = digests.set(f"{output}", made)
  timings += f"{kind} {name} ran {time.now() - started}\n"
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

proc build_crate(context: Context, name: Str, folder: Str) [fs, process, time, error] -> Result[Unit, Error] {
  let tree = context.tree
  let direct = context.deps.get(name) ?? []
  let main = tree / folder / "src/main.rt"
  let is_program = main.exists()?
  let root = if is_program { main } else { tree / folder / "src/lib.rt" }
  let source = outputs(context, "interface", "--interface", direct) + outputs(context, "codegen-interface", "--codegen-interface", direct) + [f"{root}"]
  step(context, "interface", name, false, source)?
  step(context, "codegen-interface", name, false, source)?

  let lower = prove.below(name, context.deps)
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

proc crate_deps(tree: Path, folder: Str, name: Str, extra: List[Str]) [fs, error] -> Result[List[Str], Error] {
  let build = (tree / folder / "BUILD.bazel").read_text()?
  Ok(if name == "core" { [] } else { ["core"] + prove.refs(build) + extra })
}

let started = time.now()
let rattle = Path(args[0])
let tree = Path(args[1])
let out = Path(args[2])
let threads = args[3] as Int
let keep = args[4] == "keep-cache"
if !keep and args[4] != "sound" {
  eprint "the mode is sound or keep-cache"
  exit 2
}
let crates = args[5..]
if crates.is_empty() {
  eprint "name at least the program"
  exit 2
}

run mkdir -p $out
let compiler_stamp = out / "compiler.stamp"
let stat = fs.stat(rattle)?
let stamp = f"{rattle} {stat.size} {stat.mtime_ns} {stat.ino}"
var compiler = ""
if compiler_stamp.exists()? and compiler_stamp.read_text()?.split("\n")[0] == stamp {
  compiler = compiler_stamp.read_text()?.split("\n")[1]
} else {
  compiler = hash.sha256(rattle)?.hex()
  compiler_stamp.write(f"{stamp}\n{compiler}\n")?
}

let libraries = json.read(tree / "logic.json")?.require(List[logic.Library])?
var deps: Map[List[Str]] = {}
var unproved: Map[List[Str]] = {}
var folders: Map[Str] = {}
var order: List[Str] = []
for item in standard {
  let folder = f"rattle/library/{item}"
  folders = folders.set(item, folder)
  deps = deps.set(item, crate_deps(tree, folder, item, [])?)
  unproved = unproved.set(item, prove.unproved_modules((tree / folder / "BUILD.bazel").read_text()?))
}
for word in crates {
  let parts = word.split("=")
  let name = parts[0]
  let folder = parts[1]
  let extra = if parts.len() > 2 { parts[2].split(",") } else { [] }
  folders = folders.set(name, folder)
  deps = deps.set(name, crate_deps(tree, folder, name, extra)?)
  unproved = unproved.set(name, prove.unproved_modules((tree / folder / "BUILD.bazel").read_text()?))
  order += [name]
}
let times = out / "times"
let context = Context(rattle:, compiler:, tree:, out:, threads:, keep:, hashes: tree / "logic.hashes", libraries:, deps:, unproved:)
step(context, "logic", "core", false, [])?
for item in prove.below("std", deps) + ["std"] + order {
  build_crate(context, item, folders.get(item)?)?
}
let program = order[order.len() - 1]
let lower = prove.below(program, deps)
step(context, "verdict", program, true, outputs(context, "typing", "", lower) + [f"{out / f"{program}.theorem"}"])?
let total = time.now() - started
timings += f"total - - {total}\n"
times.write(timings)?
print f"verdict {out / f"{program}.verdict"} in {total} ms"

##! Proves a ported library crate and a program that uses it on top of a standard library that scripts/prove.xsh already proved.
##! port.xsh TOOLCHAIN STD_OUT OUT LIB=FOLDER [PROGRAM=FOLDER] [--trial] [--only PREFIX]
##! TOOLCHAIN is the unpacked release (bin/rattle, share/rattle). STD_OUT holds the outputs of scripts/prove.xsh for the
##! standard library. With --trial it only reports what the library leaves unproved. Each step prints its seconds and peak RSS.

use logic

const standard = ["core", "os", "access", "heap", "global", "alloc", "std"]

type Ctx = {rattle: Path, tree: Path, std: Path, out: Path, libraries: List[logic.Library]}

pure option(words: List[Str], flag: Str, fallback: Str) -> Str {
  return fallback when words.len() < 2
  for index in range(words.len() - 1) {
    return words[index + 1] when words[index] == flag
  }

  fallback
}

proc art(ctx: Ctx, name: Str, kind: Str) [] -> Str {
  let dir = if name in standard { ctx.std } else { ctx.out }
  f"{dir / f"{name}.{kind}"}"
}

proc arts(ctx: Ctx, kind: Str, option: Str, names: List[Str]) [] -> List[Str] {
  var words: List[Str] = []
  for name in names {
    words += [option] when option != ""
    words += [art(ctx, name, kind)]
  }

  words
}

proc antt(folder: Path, option: Str) [fs, error] -> Result[List[Str], Error] {
  var words: List[Str] = []
  if folder.is_dir() ?? false {
    let found = [f"{entry.path.relative_to(folder)}" for entry in fs.walk(folder, gitignore: false, hidden: true, stat: false)? if entry.ext == "antt"] |> sort |> collect()
    for name in found {
      let path = folder / name
      words += [option, f"{name}={path}"]
    }
  }

  Ok(words)
}

proc step(ctx: Ctx, kind: Str, name: Str, proving: Bool, rest: List[Str]) [process, time, error] -> Result[Unit, Error] {
  var argv = [kind, "--library-crates", standard.join(","), "--crate-name", name, "--threads", "8", "--output", art(ctx, name, kind)]
  if proving {
    argv += ["--untracked", "--logic-hashes", f"{ctx.tree / "logic.hashes"}"]
    for library in ctx.libraries {
      let folder = ctx.tree / library.folder
      argv += ["--logic", f"{library.name}={folder}"]
    }
    argv += ["--checked-logic", f"{ctx.std / "core.logic"}"]
  }

  argv += rest
  let rattle = ctx.rattle
  let started = time.now()
  let done = run.capture --text /usr/bin/time -f "rusage %e s %M KiB" $rattle @argv
  let ms = time.now() - started
  let lines = done.stderr.trim().split("\n")
  let usage = lines[lines.len() - 1]
  print f"step {kind} {name}: {ms} ms ({usage})"
  fail f"rattle {kind} {name} exited with {done.status.exit_code()?}\n{done.stdout}\n{done.stderr}" unless done.status.ok
  print $done.stdout when done.stdout.trim() != ""
  print $done.stderr when kind == "theorem" or kind == "verdict"
  Ok(())
}

proc build_crate(ctx: Ctx, name: Str, folder: Path, direct: List[Str], lower: List[Str], is_program: Bool, extra: List[Str]) [fs, process, time, error] -> Result[Unit, Error] {
  let root = if is_program { folder / "src/main.rt" } else { folder / "src/lib.rt" }
  let source = arts(ctx, "interface", "--interface", direct) + arts(ctx, "codegen-interface", "--codegen-interface", direct) + [f"{root}"]
  step(ctx, "interface", name, false, source)?
  step(ctx, "codegen-interface", name, false, source)?
  let contracts = arts(ctx, "contracts", "--contracts", lower)
  let proofs = antt(folder / "proofs", "--antt")?
  if is_program {
    step(ctx, "theorem", name, true, extra + source + contracts + antt(folder / "specs", "--spec")? + proofs)?
    return Ok(())
  }

  step(ctx, "contracts", name, true, source + contracts + antt(folder / "specs", "--antt")?)?
  step(ctx, "theorem", name, true, extra + source + contracts + arts(ctx, "contracts", "--contracts", [name]) + proofs)?
  return Ok(()) when "--trial" in extra
  step(ctx, "typing", name, true, contracts + [art(ctx, name, "theorem")])?
  Ok(())
}

if args.len() < 4 {
  eprint "usage: port.xsh TOOLCHAIN STD_OUT OUT LIB=FOLDER [PROGRAM=FOLDER] [--trial] [--only PREFIX]"
  exit 2
}

let toolchain = path.absolute(fp"{args[0]}")?
let tree = toolchain / "share/rattle"
let out = path.absolute(fp"{args[2]}")?
run mkdir -p $out
let libraries = json.read(tree / "logic.json")?.require(List[logic.Library])?
let ctx = Ctx(rattle: toolchain / "bin/rattle", tree:, std: path.absolute(fp"{args[1]}")?, out:, libraries:)
let lib = args[3].split("=")
let lib_name = lib[0]
let lib_folder = path.absolute(fp"{lib[1]}")?
let rest = args[4..]
var extra: List[Str] = []
extra += ["--trial"] when "--trial" in rest
let only = option(rest, "--only", "")
extra += ["--only", only] when only != ""
let lower = standard
build_crate(ctx, lib_name, lib_folder, ["core", "std"], lower, false, extra)?
let programs = [word for word in rest if "=" in word]
if programs.len() == 1 and !("--trial" in rest) {
  let program = programs[0].split("=")
  let prog_name = program[0]
  build_crate(ctx, prog_name, path.absolute(fp"{program[1]}")?, ["core", "std", lib_name], lower + [lib_name], true, [])?
  step(ctx, "verdict", prog_name, true, arts(ctx, "typing", "", lower + [lib_name]) + [art(ctx, prog_name, "theorem")])?
  print f"verdict: {out / f"{prog_name}.verdict"}"
}

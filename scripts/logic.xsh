##! The libraries of Rattle's logic, in the order that its Bazel rules check them.

type Entry = {label: Str, name: Str}

type Block = {name: Str, base: Str, libraries: List[Entry]}

## One library of the logic: its name, and the folder of its sources below the tree.
export type Library = {name: Str, folder: Str}

## The words between double quotes in a line.
export pure quoted(line: Str) -> List[Str] {
  let parts = line.split("\"")
  [parts[index] for index in range(parts.len()) if index % 2 == 1]
}

## The `logic(...)` rules of a BUILD file.
export pure blocks(text: Str) -> List[Block] {
  var found: List[Block] = []
  var open = false
  var listing = false
  var name = ""
  var base = ""
  var libraries: List[Entry] = []
  for line in text.split("\n") {
    if ! open {
      open = true when line == "logic("
      continue
    }

    if listing {
      if line.trim() == "}," {
        listing = false
      } else {
        let words = quoted(line)
        libraries += [Entry(label: words[0], name: words[1])] when words.len() == 2
      }
    } else if line.trim().starts_with("name = ") {
      name = quoted(line)[0]
    } else if line.trim().starts_with("base = ") {
      base = quoted(line)[0].replace(":", with: "")
    } else if line.trim() == "libraries = {" {
      listing = true
    } else if line.trim().starts_with("libraries = {\"") {
      let words = quoted(line)
      libraries += [Entry(label: words[0], name: words[1])] when words.len() == 2
    } else if line == ")" {
      found += [Block(name:, base:, libraries:)]
      open = false
      name = ""
      base = ""
      libraries = []
    }
  }

  found
}

## The `antt_own_library` rules of antt/BUILD.bazel: each library's name with its folder below antt/.
export pure antt_folders(text: Str) -> Map[Str] {
  var folders: Map[Str] = {}
  var name = ""
  for line in text.split("\n") {
    if line.trim().starts_with("name = ") {
      name = quoted(line)[0]
    } else if line.trim().starts_with("folder = ") {
      folders = folders.set(name, quoted(line)[0])
    }
  }

  folders
}

## The folder of a library's sources below the tree, given the label of its Bazel target.
export pure folder_of(label: Str, antt: Map[Str], call_table: Str) -> Result[Str, Error] {
  if label.starts_with("//antt:") {
    let folder = antt.get(label[7..])?
    return Ok(f"antt/{folder}/src")
  }

  return Ok(call_table) when label == "//logic/linux/table"
  fail f"{label} is not a library of rattle/logic or rattle/antt" unless label.starts_with("//logic/")
  Ok(f"rattle{label[1..]}/src")
}

## The libraries of a logic rule, those of its bases first.
export pure libraries(rules: List[Block], target: Str, antt: Map[Str], call_table: Str) -> Result[List[Library], Error] {
  let matching = [rule for rule in rules if rule.name == target]
  fail f"no logic rule named {target}" unless matching.len() == 1
  let rule = matching[0]
  var found: List[Library] = if rule.base == "" { [] } else { libraries(rules, rule.base, antt, call_table)? }
  for entry in rule.libraries {
    found += [Library(name: entry.name, folder: folder_of(entry.label, antt, call_table)?)]
  }

  Ok(found)
}

## The libraries of one of the logic rules in rattle/bazel/BUILD.bazel, read from the tree that holds rattle/ and antt/.
export proc read_libraries(tree: Path, target: Str, call_table: Str) [fs, error] -> Result[List[Library], Error] {
  let rules = blocks((tree / "rattle/bazel/BUILD.bazel").read_text()?)
  let antt = antt_folders((tree / "rattle/antt/BUILD.bazel").read_text()?)
  libraries(rules, target, antt, call_table)
}

## Each library's line for --logic-hashes, as bootstrap/steps.sh and the Bazel rules write it. The libraries' folders lie below the tree, and the script is rattle/bazel/hash_library.sh.
export proc hash_lines(tree: Path, libraries: List[Library], script: Path) [fs, process, error] -> Result[Str, Error] {
  var text = ""
  for library in libraries {
    let folder = tree / library.folder
    let files = [f"{entry.path.relative_to(folder)}" for entry in fs.walk(folder, gitignore: false, hidden: true, stat: false)? if entry.ext == "antt"] |> sort |> collect()
    fail f"{library.name} has no .antt file in {library.folder}" when files.is_empty()
    let name = library.name
    text += run.text bash $script $name $folder @files
  }

  Ok(text)
}

##! Checks that the fork still carries upstream's trees unchanged.

use toolchain

type Lock = {upstream: Str, commit: Str, trees: Map[Str]}

## Reads upstream.lock.json at the repository root.
export proc read_lock(root: Path) [fs, error] -> Result[Lock, Error] {
  let lock = json.read(root / "upstream.lock.json")?.require(Lock)?
  fail "upstream.lock.json: commit is not a Git object name" unless toolchain.is_object_name(lock.commit)
  for name in toolchain.upstream_trees {
    fail f"upstream.lock.json: no tree for {name}" unless name in lock.trees
    fail f"upstream.lock.json: {name} is not a Git object name" unless toolchain.is_object_name(lock.trees.get(name) ?? "")
  }

  Ok(lock)
}

## The tree object names that a commit holds for each tree that upstream owns.
export proc commit_trees(root: Path, commit: Str) [process, error] -> Result[Map[Str], Error] {
  var trees: Map[Str] = {}
  for name in toolchain.upstream_trees {
    let spec = f"{commit}:{name}"
    let found = run.text git -C $root rev-parse --verify --quiet $spec
    trees = trees.set(name, found.trim())
  }

  Ok(trees)
}

## The ways the commit differs from upstream's trees, as lines to print.
export proc drift(root: Path, commit: Str) [fs, process, error] -> Result[List[Str], Error] {
  let lock = read_lock(root)?
  Ok(toolchain.tree_drift(lock.trees, commit_trees(root, commit)?))
}

##! Packages the bootstrapped toolchain, verifies the package in a fresh directory, and publishes it as a prerelease.

use fork
use package
use prove
use toolchain

## What one file of the release is.
export type Artifact = {name: Str, sha256: Str, bytes: Int}

type Musl = {sysroot: Str, libc: Str, crt1: Str}

type Resources = {memory_peak: Int?, memory_events: Str?}

## The facts of the build that the package step records in dist/build.json.
export type Build = {
  commit: Str,
  upstream: Str,
  upstream_commit: Str,
  trees: Map[Str],
  archive: Artifact,
  compiler: Artifact,
  stage4: Str,
  stage5: Str,
  bootstrap_log: List[Str],
  rustc: Str,
  antt_lock: Str,
  xsh_runtime: Str,
  musl: Musl,
  resources: Resources,
}

## One command that the verification ran, and what it printed.
export type Check = {name: Str, command: Str, status: Int, output: Str}

## What the verification found, from a fresh directory that holds only the unpacked package.
export type Verification = {passed: Bool, caveats: List[Str], directory: Str, program: Str, input_bytes: Int, output_bytes: Int, seconds: Int, checks: List[Check], resources: Resources}

## The receipt that the release carries: how the archive was built, and that it was checked.
export type Receipt = {schema: Int, build: Build, not_built: List[toolchain.Skipped], verification: Verification}

const name = "rattle-x86_64-unknown-linux-musl"

proc digest(path: Path) [fs, error] -> Result[Str, Error] {
  Ok(hash.sha256(path)?.hex())
}

proc artifact(path: Path) [fs, error] -> Result[Artifact, Error] {
  Ok(Artifact(name: path.name(), sha256: digest(path)?, bytes: fs.stat(path)?.size))
}

proc resources(cgroup: Str) [fs, error] -> Result[Resources, Error] {
  return Ok(Resources(memory_peak: null, memory_events: null)) when cgroup == ""
  let folder = fp"{cgroup}"
  let peak = (folder / "memory.peak").read_text()?.trim().parse_int()?
  Ok(Resources(memory_peak: peak, memory_events: (folder / "memory.events").read_text()?))
}

proc git_text(checkout: Path, words: List[Str]) [process, error] -> Result[Str, Error] {
  let out = run.text git -C $checkout @words
  Ok(out.trim())
}

## Writes dist/build.json and the archive below dist/assets, from a checkout whose upstream bootstrap has finished and whose log is `log`.
## `cgroup` names the cgroup that held the bootstrap, or is empty.
export proc package_toolchain(checkout: Path, dist: Path, log: Path, cgroup: Str) [fs, process, env, error] -> Result[Unit, Error] {
  let commit = git_text(checkout, ["rev-parse", "HEAD"])?
  let dirty = git_text(checkout, ["status", "--porcelain"])?
  fail f"the checkout has uncommitted changes:\n{dirty}" unless dirty == ""
  let drift = fork.drift(checkout, commit)?
  fail f"the commit's trees differ from upstream's:\n{drift.join("\n")}" unless drift.is_empty()
  let lock = fork.read_lock(checkout)?

  let compiler = checkout / "rattle/build/rattle"
  let stage4 = digest(checkout / "rattle/build/stage4/rattle")?
  let stage5 = digest(checkout / "rattle/build/stage5/rattle")?
  let built = digest(compiler)?
  fail f"stages 4 and 5 differ: {stage4} and {stage5}" unless stage4 == stage5
  fail f"build/rattle ({built}) is not stage 5 ({stage5})" unless built == stage5

  let lines = log.read_text()?.split("\n")
  let equal = [line for line in lines if line.starts_with("Stages 4 and 5 are equal.")]
  fail "the bootstrap log has no line that says that stages 4 and 5 are equal" unless equal.len() == 1
  let hashed = [line for line in lines if line == f"{built}  build/rattle"]
  fail f"the bootstrap log does not end with the sha256 of build/rattle, {built}" unless hashed.len() == 1

  let notices = checkout / "rattle/build/notices"
  fail "rattle/build/notices is missing: run rattle/bootstrap/notices.sh" unless notices.is_dir() ?? false

  let antt = checkout / "antt"
  let rustc = cd (antt) { run.text rustc -vV }
  let sysroot = cd (antt) { run.text rustc --print sysroot }
  let base = sysroot.trim()
  let libraries = fp"{base}/lib/rustlib/{toolchain.target}/lib/self-contained"
  let musl = Musl(sysroot: sysroot.trim(), libc: digest(libraries / "libc.a")?, crt1: digest(libraries / "crt1.o")?)

  run rm -rf $dist
  let root = dist / "stage" / name
  let assets = dist / "assets"
  run mkdir -p $root/bin $root/licenses $assets
  run cp $compiler $root/bin/rattle
  run chmod 755 $root/bin/rattle
  package.stage(checkout, root / "share/rattle")?
  run cp -R $notices $root/licenses/third-party
  for item in package.notices() {
    let from = checkout / item.source
    let to = root / "licenses" / item.name
    run cp $from $to
  }

  run cp $checkout/docs/package.md $root/README.md
  let tarball = assets / toolchain.archive
  archive.create(tarball, dist / "stage", [fp"{name}"], .Tar, collision: .Replace)?

  let build = Build(
    commit:,
    upstream: lock.upstream,
    upstream_commit: lock.commit,
    trees: lock.trees,
    archive: artifact(tarball)?,
    compiler: artifact(compiler)?,
    stage4:,
    stage5:,
    bootstrap_log: equal + hashed,
    rustc: rustc.trim(),
    antt_lock: digest(antt / "Cargo.lock")?,
    xsh_runtime: digest(checkout / "scripts/xsh/xsh-runtime.lock")?,
    musl:,
    resources: resources(cgroup)?,
  )
  (dist / "build.json").write(json.encode(build)?)?
  Ok(())
}

const share = "share/rattle"

## Unpacks the archive into a fresh directory, and there checks that the compiler is static, proves the example program and runs it.
## Only the unpacked package takes part: `checkout` supplies the scripts, and the static check's verifier.
## Writes dist/assets/ the receipt and SHA256SUMS.
export proc verify_package(checkout: Path, dist: Path, threads: Int, cgroup: Str) [fs, process, env, time, error] -> Result[Unit, Error] {
  let build = json.read(dist / "build.json")?.require(Build)?
  let tarball = dist / "assets" / toolchain.archive
  let actual = digest(tarball)?
  fail f"{tarball} has sha256 {actual}, and build.json says {build.archive.sha256}" unless actual == build.archive.sha256

  let fresh = dist / "verify"
  run rm -rf $fresh
  run mkdir -p $fresh
  archive.extract(tarball, fresh, .Tar)?
  let root = fresh / name
  let compiler = root / "bin/rattle"
  let tree = root / share
  var checks: List[Check] = []

  let verifier = checkout / "scripts/verify-static-elf"
  let sum = build.compiler.sha256
  let static_run = cd (root) { run.capture --text python3 -I $verifier --machine x86_64 --sha256 $sum $compiler }
  checks += [Check(name: "static", command: f"python3 -I verify-static-elf --machine x86_64 --sha256 {sum} bin/rattle", status: static_run.status.exit_code()?, output: static_run.stdout + static_run.stderr)]
  let gcc_objects = rx"^verify-static-elf: [^\n]*: links GCC-built objects: \.comment contains GCC: \(GNU\) [0-9.]+\n?$".matches(static_run.stderr)
  fail f"the compiler is not a static x86-64 executable:\n{static_run.stderr}" unless static_run.status.ok or gcc_objects
  var caveats: List[Str] = []
  if gcc_objects {
    caveats += [f"Stuff's static ELF verifier passes every check of a static x86-64 executable (no PT_INTERP, no DT_NEEDED, no glibc versions, an entry in a file-backed executable segment) and rejects only the last one, GCC-built objects, because the toolchain's own musl objects are built with GCC: {static_run.stderr.trim()}"]
  }

  let program = package.example
  let started = time.now()
  let out = fresh / "out"
  let verdict = cd (root) { prove.prove(compiler, tree, out, program, threads)? }?
  let seconds = (time.now() - started) / 1000
  checks += [Check(name: "prove", command: f"rattle logic, interface, contracts, theorem, typing and verdict steps for the standard library and {program}", status: 0, output: f"the verdict is {verdict}")]

  let input = tree / program / "src/main.rt"
  let wanted = input.read_bytes()?
  let ran = cd (root) { run.capture --bytes $verdict < $input }
  checks += [Check(name: "run", command: f"{verdict.name()} < {program}/src/main.rt", status: ran.status.exit_code()?, output: f"{ran.stdout.len()} bytes")]
  fail f"the proved program exited with {ran.status.exit_code()?}" unless ran.status.ok
  fail "the proved program's output is not its input" unless ran.stdout == wanted

  let verification = Verification(passed: true, caveats:, directory: f"{root}", program:, input_bytes: wanted.len(), output_bytes: ran.stdout.len(), seconds:, checks:, resources: resources(cgroup)?)
  let receipt = Receipt(schema: 1, build:, not_built: toolchain.skipped(), verification:)
  let receipt_path = dist / "assets" / toolchain.receipt
  receipt_path.write(json.encode(receipt)?)?
  let sums: Map[Str] = {}
  let listed = sums.set(toolchain.archive, build.archive.sha256).set(toolchain.receipt, digest(receipt_path)?)
  (dist / "assets" / "SHA256SUMS").write(toolchain.render_sums(listed))?
  Ok(())
}

type Asset = {name: Str, size: Int}

type Published = {tagName: Str, isPrerelease: Bool, url: Str, assets: List[Asset]}

## Creates the tag release-COMMIT at the receipt's commit through the API, publishes the verified assets as a prerelease on it, and reads the release back.
## Returns the release's URL. It never replaces an existing tag or release.
export proc publish_release(dist: Path, repo: Str) [fs, process, error] -> Result[Str, Error] {
  let assets = dist / "assets"
  let receipt = json.read(assets / toolchain.receipt)?.require(Receipt)?
  fail "the receipt does not record a passed verification" unless receipt.verification.passed
  let listed = toolchain.parse_sums((assets / "SHA256SUMS").read_text()?)?
  let files = [toolchain.archive, toolchain.receipt]
  fail "SHA256SUMS does not list exactly the archive and the receipt" unless listed.len() == files.len()
  for file in files {
    fail f"{file} does not match SHA256SUMS" unless (listed.get(file) ?? "") == digest(assets / file)?
  }

  fail "the archive is not the one that the receipt names" unless (listed.get(toolchain.archive) ?? "") == receipt.build.archive.sha256
  let commit = receipt.build.commit
  let tag = toolchain.release_tag(commit)
  let refs = f"repos/{repo}/git/refs"
  let tag_ref = f"repos/{repo}/git/ref/tags/{tag}"
  let commit_ref = f"repos/{repo}/commits/{commit}"
  let known = run.text gh api $commit_ref --jq .sha
  fail f"{repo} has no commit {commit}: push the branch first" unless known.trim() == commit
  let existing = run.capture --text gh api $tag_ref
  fail f"{repo} already has the tag {tag}" when existing.status.ok

  let notes = dist / "notes.md"
  notes.write(toolchain.notes(commit, receipt.build.upstream_commit, receipt.build.compiler.sha256, receipt.build.archive.sha256))?
  let title = f"Rattle toolchain {commit[0..12]} (x86_64 Linux, static musl)"
  let ref = f"refs/tags/{tag}"
  run gh api -X POST $refs -f ref=$ref -f sha=$commit
  let tarball = assets / toolchain.archive
  let receipt_file = assets / toolchain.receipt
  let sums_file = assets / "SHA256SUMS"
  run gh release create $tag $tarball $receipt_file $sums_file --repo $repo --verify-tag --prerelease --title $title --notes-file $notes

  let view = run.text gh release view $tag --repo $repo --json tagName,isPrerelease,url,assets
  let published = json.decode(view)?.require(Published)?
  fail "the release is not a prerelease of its tag" unless published.isPrerelease and published.tagName == tag
  let names = [asset.name for asset in published.assets] |> sort |> collect()
  let expected = ["SHA256SUMS", toolchain.archive, toolchain.receipt] |> sort |> collect()
  fail f"the release has the assets {names.join(", ")}" unless names == expected
  let tagged = run.text gh api $tag_ref --jq .object.sha
  fail f"the tag points at {tagged.trim()}, not {commit}" unless tagged.trim() == commit

  let back = dist / "published"
  run rm -rf $back
  run mkdir -p $back
  run gh release download $tag --repo $repo --dir $back
  for file in files {
    fail f"the published {file} differs from the verified one" unless digest(back / file)? == (listed.get(file) ?? "")
  }

  fail "the published SHA256SUMS differs from the verified one" unless digest(back / "SHA256SUMS")? == digest(sums_file)?
  Ok(published.url)
}

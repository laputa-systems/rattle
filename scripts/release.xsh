##! Packages, verifies and publishes the Rattle toolchain: release.xsh package|verify|publish [--NAME VALUE]...
##! package takes --log FILE, the bootstrap's output, and optionally --cgroup DIR; verify takes --threads N and --cgroup DIR;
##! publish takes --repo OWNER/NAME. All take --dist DIR, which defaults to ./dist.

use build

pure option(words: List[Str], flag: Str, fallback: Str) -> Str {
  return fallback when words.len() < 2
  for index in range(words.len() - 1) {
    return words[index + 1] when words[index] == flag
  }

  fallback
}

var command = ""
var words: List[Str] = []
if ! args.is_empty() {
  command = args[0]
  words = args[1..]
}

let dist_name = option(words, "--dist", "dist")
let dist = path.absolute(fp"{dist_name}")?
let checkout = path.absolute(p".")?
let cgroup = option(words, "--cgroup", "")

match command {
  "package" => {
    let log = option(words, "--log", "")
    if log == "" {
      eprint "package needs --log FILE, the output of rattle/bootstrap.sh"
      exit 2
    }

    build.package_toolchain(checkout, dist, path.absolute(fp"{log}")?, cgroup)?
    print f"packaged into {dist}"
  }
  "verify" => {
    let threads = option(words, "--threads", "8").parse_int()?
    build.verify_package(checkout, dist, threads, cgroup)?
    print f"verified: the receipt and SHA256SUMS are in {dist}/assets"
  }
  "publish" => {
    let url = build.publish_release(dist, option(words, "--repo", "laputa-systems/rattle"))?
    print $url
  }
  else => {
    eprint "usage: release.xsh package|verify|publish [--dist DIR] [--log FILE] [--cgroup DIR] [--threads N] [--repo OWNER/NAME]"
    exit 2
  }
}

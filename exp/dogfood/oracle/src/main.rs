//! Differential oracle for the Rattle ports of stuff-cargo-shard and stuff-url.
//!
//! shard.rs and url.rs are byte-for-byte copies of the originals; docs/feasibility.md names their commit and digests.
//! Each case is one line of lowercase hex. `gen shard|url N SEED` writes the cases; `run shard|url` reads them and
//! writes one result line per case, in the format that the Rattle harness writes too.

#![forbid(unsafe_code)]

#[allow(dead_code)]
mod shard;
#[allow(dead_code)]
mod url;

use std::io::{self, BufRead, Write};

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn unhex(line: &str) -> Vec<u8> {
    (0..line.len() / 2).map(|i| u8::from_str_radix(&line[2 * i..2 * i + 2], 16).expect("hex")).collect()
}

struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        // xorshift64*
        self.0 ^= self.0 >> 12;
        self.0 ^= self.0 << 25;
        self.0 ^= self.0 >> 27;
        self.0.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }
    fn below(&mut self, n: usize) -> usize {
        (self.next() % n as u64) as usize
    }
    fn pick<'a>(&mut self, items: &[&'a str]) -> &'a str {
        items[self.below(items.len())]
    }
}

const SHARD_EDGES: &[&str] = &[
    "", "a", "ab", "abc", "abcd", "serde_json", "café", "日本語", "é", "ab\u{e9}", "abc\u{e9}", "\u{7f}", "\u{80}",
    "a-b", "_", "0", "--", "tokio", "a\nb", "\u{0}", "\u{0}\u{0}\u{0}\u{0}\u{0}", "\u{10ffff}", "ß", "abcdefghijklmnopqrstuvwxyz0123456789",
];

const SHARD_ALPHABET: &[&str] = &["a", "z", "0", "9", "-", "_", ".", "/", " ", "\u{0}", "\u{7f}", "é", "ß", "日", "😀", "\u{80}"];

fn gen_shard(count: usize, rng: &mut Rng) -> Vec<String> {
    let mut cases: Vec<String> = SHARD_EDGES.iter().map(|s| s.to_string()).collect();
    while cases.len() < count {
        let len = rng.below(12);
        let ascii_only = rng.below(4) != 0;
        let mut s = String::new();
        for _ in 0..len {
            if ascii_only {
                s.push(char::from(rng.below(128) as u8));
            } else {
                s.push_str(rng.pick(SHARD_ALPHABET));
            }
        }
        cases.push(s);
    }
    cases
}

fn run_shard(input: &str) -> String {
    match shard::shard_for_name(input) {
        Some(path) => format!("S {}", hex(path.as_bytes())),
        None => "N".to_string(),
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let out = io::stdout();
    let mut out = out.lock();
    match (args.get(1).map(String::as_str), args.get(2).map(String::as_str)) {
        (Some("gen"), Some(kind)) => {
            let count: usize = args[3].parse().expect("count");
            let mut rng = Rng(args[4].parse::<u64>().expect("seed") | 1);
            let cases = match kind {
                "shard" => gen_shard(count, &mut rng),
                "url" => gen_url(count, &mut rng),
                _ => panic!("unknown kind"),
            };
            for case in cases {
                // Shard cases are hex lines; URL cases are already `P HEX` or `J HEX HEX`.
                let line = if kind == "shard" { hex(case.as_bytes()) } else { case };
                writeln!(out, "{line}").unwrap();
            }
        }
        (Some("run"), Some(kind)) => {
            for line in io::stdin().lock().lines() {
                let line = line.unwrap();
                let result = match kind {
                    "shard" => run_shard(&String::from_utf8(unhex(&line)).expect("cases are UTF-8")),
                    "url" => run_url(&line),
                    _ => panic!("unknown kind"),
                };
                writeln!(out, "{result}").unwrap();
            }
        }
        _ => {
            eprintln!("usage: oracle gen shard|url COUNT SEED | oracle run shard|url < cases");
            std::process::exit(2);
        }
    }
}

const SCHEMES: &[&str] = &[
    "http", "https", "HTTPS", "Http", "ws", "wss", "ftp", "file", "FILE", "git+ssh", "foo", "a.b-c+d", "mailto", "1bad", "", "h t", "ü",
];
const SEPARATORS: &[&str] = &["://", "://", "://", ":/", ":", ":\\\\", ":/\\", "//", ":///"];
const USERINFO: &[&str] = &["", "", "", "u@", "u:p@", "u:@", ":p@", "us%40er:p@", "a b:c d@", "u:p:q@", "@", "u@v@", "ü:é@", "x/y@"];
const HOSTS: &[&str] = &[
    "h.test", "Registry.NPMJS.org", "localhost", "LOCALHOST", "127.0.0.1", "127.1", "0x7f.0.0.1", "1.2.3.256", "1.2.3.4.",
    "256.0.0.1", "01.2.3.4", "1.2.3", "a.1", "a.0x1f", "a.0x", "a.0xg", "x.123.", "[::1]", "[1:0:0:0:0:0:0:1]", "[::]",
    "[0:0:1:0:0:1:0:0]", "[1:0:0:2:0:0:0:3]", "[::ffff:1.2.3.4]", "[1::2::3]", "[::1", "[fe80::1%25eth0]", "[ABCD::EF]",
    "[1:2:3:4:5:6:7:8]", "[1:2:3:4:5:6:7:8:9]", "", "exa mple.com", "ü.test", "a%62c", "a<b", "a^b", "a|b", "xn--nxasmq6b",
    "a..b", ".", "..", "a.", "UPPER.Case", "h_t", "h-t", "[::1]x", "[::1]:", "\u{7f}",
];
const PORTS: &[&str] = &["", "", "", ":", ":0", ":80", ":443", ":21", ":8080", ":65535", ":65536", ":99999", ":abc", ":+1", ":08", ":1:2"];
const PATHS: &[&str] = &[
    "", "/", "/a", "/a/b/c.tgz", "/a/../b/./c/%2E%2e/d", "/a b", "/./", "/../..", "/a/..", "/a/.", "/%2e/x", "/.%2E/x",
    "/%2e%2E", "/x/ü", "/\\x\\y", "/a?b", "/a#b", "/`{}", "/a/b/../../../c", "/%41", "//", "/a//b", "/\"<>",
];
const QUERIES: &[&str] = &["", "", "?", "?q=1", "?q 1", "?'x'", "?a#b", "?\"<>", "?ü", "??"];
const FRAGMENTS: &[&str] = &["", "", "#", "#f", "#f g", "#`x`", "#a#b", "#\"<>", "#ü"];
const NOISE: &[&str] = &[" ", "\t", "\n", "\r", "\u{0}", "\u{1f}", "\u{7f}", "\\", "/", ":", "@", "[", "]", "%", "#", "?", ".", "ü", "😀", "A"];
const LOCATIONS: &[&str] = &[
    "", "#f", "?q", "/abs", "rel?q#f", "../up", "../../../x", "//other.test/p", "http://abs.test/z", "c", "./d", ".", "..",
    "\\x", "\\\\h.test\\p", "  ?q\t", "a b", "?", "#", "/", "//", "///x", "mailto:x", "1x:y", "x:y", "%2e%2e/z", "ü",
];
const BASES: &[&str] = &[
    "https://registry.npmjs.org/a/b/c.tgz?x=1#frag", "https://u:p@h.test:8443/a/b", "https://h.test", "file:///tmp/x",
    "git+ssh://git@github.com/a/b.git#abc", "foo://", "foo://h/a/b", "http://[::1]:8080/p/q/", "ws://h.test/a?b",
];

const TEST_URLS: &[&str] = &[
    "HTTPS://Registry.NPMJS.org:443", "http://[1:0:0:0:0:0:0:1]:8080/p", "https://h.test/a/../b/./c/%2E%2e/d",
    "https://h.test/a b?q 1#f g", "https://us%40er:p@h.test:8443/a?q=1#f", "https://u:@h.test/", "https://h.test/?",
    "file:///tmp/x", "file://localhost/tmp/x", "http://127.0.0.1:8080/x", "https://h.test:443/x", "file:///x",
    "git+ssh://git@h.test/r", "git+ssh://git@github.com/a/b.git#abc", "foo://", "not a url", "mailto:a@b", "//h/x",
    "https:///x", "https://h.test:99999/", "https://h.test:abc/", "https://exa mple.com/", "https://\u{fc}.test/",
    "https://127.1/", "https://0x7f.0.0.1/", "https://1.2.3.256/", "https://[::1/", "https://u:p@h.test/a?q=1#f",
];

fn url_case(rng: &mut Rng) -> String {
    let mut s = String::new();
    s.push_str(rng.pick(SCHEMES));
    s.push_str(rng.pick(SEPARATORS));
    s.push_str(rng.pick(USERINFO));
    s.push_str(rng.pick(HOSTS));
    s.push_str(rng.pick(PORTS));
    s.push_str(rng.pick(PATHS));
    s.push_str(rng.pick(QUERIES));
    s.push_str(rng.pick(FRAGMENTS));
    s
}

fn noisy(mut s: String, rng: &mut Rng) -> String {
    for _ in 0..rng.below(4) {
        let mut at = rng.below(s.len() + 1);
        while !s.is_char_boundary(at) {
            at -= 1;
        }
        s.insert_str(at, rng.pick(NOISE));
    }
    s
}

fn gen_url(count: usize, rng: &mut Rng) -> Vec<String> {
    let mut cases: Vec<String> = Vec::new();
    for url in TEST_URLS {
        cases.push(format!("P {}", hex(url.as_bytes())));
    }
    for base in BASES {
        for location in LOCATIONS {
            cases.push(format!("J {} {}", hex(base.as_bytes()), hex(location.as_bytes())));
        }
    }
    while cases.len() < count {
        let choice = rng.below(10);
        if choice < 6 {
            let mut s = url_case(rng);
            if rng.below(3) == 0 {
                s = noisy(s, rng);
            }
            cases.push(format!("P {}", hex(s.as_bytes())));
        } else {
            let base = if rng.below(2) == 0 { rng.pick(BASES).to_string() } else { url_case(rng) };
            let mut location = if rng.below(2) == 0 { rng.pick(LOCATIONS).to_string() } else { url_case(rng) };
            if rng.below(3) == 0 {
                location = noisy(location, rng);
            }
            cases.push(format!("J {} {}", hex(base.as_bytes()), hex(location.as_bytes())));
        }
    }
    cases
}

fn opt(value: Option<&str>) -> String {
    match value {
        Some(text) => format!("s{}", hex(text.as_bytes())),
        None => "n".to_string(),
    }
}

fn describe(result: Result<url::Url, url::UrlError>) -> String {
    match result {
        Err(error) => format!("E {:?} {}", error, hex(error.to_string().as_bytes())),
        Ok(url) => {
            let port = match url.port() {
                Some(port) => format!("s{port}"),
                None => "n".to_string(),
            };
            let mut fields = vec![
                hex(url.as_str().as_bytes()),
                hex(url.to_string().as_bytes()),
                hex(url.scheme().as_bytes()),
                hex(url.username().as_bytes()),
                opt(url.password()),
                opt(url.host_str()),
                port,
                hex(url.path().as_bytes()),
                opt(url.query()),
                opt(url.fragment()),
                hex(url.origin_ascii().as_bytes()),
            ];
            let mut cleared = url.clone();
            cleared.clear_credentials();
            fields.push(hex(cleared.as_str().as_bytes()));
            cleared.clear_query();
            fields.push(hex(cleared.as_str().as_bytes()));
            cleared.clear_fragment();
            fields.push(hex(cleared.as_str().as_bytes()));
            format!("O {}", fields.join(" "))
        }
    }
}

/// A case is `P INPUT` or `J BASE LOCATION`, each part in hex. A join whose base does not parse says so.
fn run_url(case: &str) -> String {
    let words: Vec<&str> = case.split(' ').collect();
    let text = |word: &str| String::from_utf8(unhex(word)).expect("cases are UTF-8");
    match words[0] {
        "P" => describe(text(words[1]).parse::<url::Url>()),
        "J" => match url::Url::parse(&text(words[1])) {
            Ok(base) => describe(base.join(&text(words[2]))),
            Err(_) => "B".to_string(),
        },
        _ => panic!("unknown case"),
    }
}

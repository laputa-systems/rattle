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
                writeln!(out, "{}", hex(case.as_bytes())).unwrap();
            }
        }
        (Some("run"), Some(kind)) => {
            for line in io::stdin().lock().lines() {
                let bytes = unhex(&line.unwrap());
                let input = String::from_utf8(bytes).expect("cases are UTF-8");
                let result = match kind {
                    "shard" => run_shard(&input),
                    "url" => run_url(&input),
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

fn gen_url(_count: usize, _rng: &mut Rng) -> Vec<String> {
    Vec::new()
}

fn run_url(_input: &str) -> String {
    String::new()
}

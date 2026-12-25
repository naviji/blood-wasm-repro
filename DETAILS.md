# Blood vs Rust: wasm32 size, reproduced

This reproduces the size comparison in [`bench/wasm`](https://github.com/anomalyco/blood/tree/ab18ee01f3da3f569239cd52f31cf7c3fd12e5ab/bench/wasm)
of the Blood repository at commit `ab18ee01f3da3f569239cd52f31cf7c3fd12e5ab`. Six workloads
(CSV parse, CSV count, regex, NDJSON, BLAKE3, SHA-256) are built once in Blood and once in Rust,
with the same ABI. Each build is checked to return the same pinned checksum. Then we compare the
`.wasm` sizes, raw and gzip-compressed.

**Short version:** the repo's own Rust build is 22% larger than Blood (gzip). Most of that gap
comes from the regex workload's matcher, `aho-corasick`. With `regex-lite` in that one workload,
stock Blood is 5% smaller. With Rust's size tricks applied on both sides, Rust is smaller. Details below.

Run everything with `./repro.sh`.

## What is compared

- **Blood side:** the six kernels in `bench/wasm/blood/bench.blood`, built with `blood build`
  (stock, and with `--opt z`). Blood's own standard library and its `csv`, `regex` and `json`
  packages are used. Blood has no panic machinery to trim, so the build-std rows use the same
  Blood modules as their baseline.
- **Rust side, as in the repo:** the six kernels in `bench/wasm/rust/src/lib.rs`, built with the
  repo's `Cargo.toml` and `.cargo/config.toml`. Rust uses the crates `aho-corasick` (regex
  workload), `serde_json`, `blake3` and `sha2`, and hand-written CSV code.
- **Rust side, regex-lite variant:** `rust-regexlite/`, a copy of the repo's Rust crate in which
  only the regex kernel changes. It uses `regex-lite` 0.1.9 instead of `aho-corasick`. Everything
  else is byte-identical to the repo source (checked with `diff`). The pinned checksum is the same.
- **Rust trims** (the things the Rust community usually reaches for):
  - `opt-level = "z"`
  - `build-std` with `panic = "immediate-abort"`, a nightly build that rebuilds `std` without
    panic-message formatting
  - `wasm-opt -Oz` on top of either
- **Checks:** every module must return the pinned checksum for every workload, import nothing,
  and carry no name section. The repo's `run.mjs` harness enforces these. Timing is not measured.

### The regex row is a library comparison

The repo's regex workload compares Rust's `aho-corasick` crate (a general automaton with no wasm
SIMD prefilter) with Blood's own Teddy matcher in `pkg/regex` (a SIMD prefilter). The repo marks
this row as asymmetric. Because the comparison is between two libraries, we report three views:

1. the repo's configuration (`aho-corasick`), as the full table
2. the same workloads without the regex workload at all, as the no-regex table
3. the regex-lite variant, where the Rust regex workload uses a slim matcher from the same
   authors as the `regex` crate

Blood does not lack regex: `pkg/regex` is the matcher that runs this workload.

## Exact versions

| Tool | Version |
|---|---|
| Blood repo | `anomalyco/blood` at `ab18ee01f3da3f569239cd52f31cf7c3fd12e5ab` (checked by the script; a mismatch stops it) |
| Blood compiler | 0.0.22 (the release, installed by the repo's `tools/install/install.sh`) |
| Rust, stock builds | 1.97.0 (stable) |
| Rust, build-std builds | `nightly-2026-12-24` = rustc 1.103.0-nightly `9431e4e32` (checked by the script) |
| `aho-corasick` | 1.1.5 (from the repo's `Cargo.lock`) |
| `regex-lite` | 0.1.9 (in `rust-regexlite/Cargo.lock`) |
| wasm-opt | binaryen 132, tarball SHA-256 `195ddc94f9bc89f45abdabb0b9eea86023d727ba90eac8b35b80f2544fc30572` |
| gzip | GNU gzip 1.12, `gzip -9 -n` |
| Node | v22.24.0 (runs the checksum harness) |
| Machine | Linux x86-64, 4 cores, shared container |

Cargo builds use `--locked`, except the no-regex builds, which must change `Cargo.lock` to drop
`aho-corasick`.

## How to run

Requirements: Linux x86-64, `git`, `curl`, `tar`, `sha256sum`, `gzip`, `python3`, `node` (18 or
newer), `rustup`, and `clang` with `wasm-ld` (Blood links with them).

```sh
./repro.sh
```

The script runs these steps and stops on the first failure:

1. installs Rust 1.97.0 and `nightly-2026-12-24` (with `rust-src`)
2. clones the Blood repo at the pinned commit into `work/blood` and installs Blood 0.0.22
3. downloads binaryen 132 into `work/binaryen` and checks its SHA-256
4. builds Blood and Rust for every variant, then applies `wasm-opt -Oz`:
   - the repo's six-workload Rust crate
   - the regex-lite variant in `rust-regexlite/`
   - the no-regex variants, built by temporarily removing the regex kernel from the build copy;
     the sources are restored from git afterwards, and the restore is verified
5. runs the repo's checksum and anti-cheat gates on every pair of modules
6. writes the tables in `results/`

Outputs: `results/table.md`, `results/table-no-regex.md`, `results/table-regex-lite.md`,
`results/modules/*.wasm`, `results/duel-*.log` and `.json`. `run.log` is the complete output of
the last clean run.

**Where it writes:** the toolchains go to `~/.rustup` and `~/.cargo`. Blood 0.0.22 goes to
`~/.blood`, where it becomes the default Blood version. Blood's build cache is in `~/.cache/blood`.
Everything else stays in this folder. Delete `work/` when you are done; it holds about 1.7 GB of
Rust build cache. `results/` is about 2 MB.

The full run took about an hour here. The regex-lite pairs are most of that, because regex-lite
is much slower on this input (see the caveats).

## Results

Sizes are bytes. Gzip is `gzip -9 -n` on the exact module bytes.

### All six workloads (repo's Rust crate, `aho-corasick` regex)

| build | Blood raw | Blood gzip | Rust raw | Rust gzip | Blood vs Rust (gzip) |
|---|---:|---:|---:|---:|---:|
| stock | 231,761 | 74,366 | 253,561 | 95,432 | Blood 22.1% smaller |
| stock + wasm-opt -Oz | 204,938 | 66,866 | 223,631 | 92,387 | Blood 27.6% smaller |
| opt-level 3 + build-std + immediate-abort | 231,761 | 74,366 | 210,478 | 82,703 | Blood 10.1% smaller |
| opt-level z | 190,068 | 64,506 | 199,452 | 74,940 | Blood 13.9% smaller |
| opt-level z + wasm-opt -Oz | 171,142 | 59,177 | 174,564 | 71,258 | Blood 17.0% smaller |
| opt-level z + build-std + immediate-abort | 190,068 | 64,506 | 154,146 | 61,265 | Blood 5.3% larger |
| opt-level z + build-std + immediate-abort + wasm-opt -Oz | 171,142 | 59,177 | 137,983 | 58,949 | Blood 0.4% larger |

### Regex row uses regex-lite (`rust-regexlite/`, six workloads)

| build | Blood raw | Blood gzip | Rust raw | Rust gzip | Blood vs Rust (gzip) |
|---|---:|---:|---:|---:|---:|
| stock | 231,761 | 74,366 | 189,244 | 78,240 | Blood 5.0% smaller |
| stock + wasm-opt -Oz | 204,938 | 66,866 | 172,614 | 76,103 | Blood 12.1% smaller |
| opt-level 3 + build-std + immediate-abort | 231,761 | 74,366 | 176,552 | 72,663 | Blood 2.3% larger |
| opt-level z | 190,068 | 64,506 | 147,703 | 59,817 | Blood 7.8% larger |
| opt-level z + wasm-opt -Oz | 171,142 | 59,177 | 132,591 | 57,965 | Blood 2.1% larger |
| opt-level z + build-std + immediate-abort | 190,068 | 64,506 | 116,911 | 49,389 | Blood 30.6% larger |
| opt-level z + build-std + immediate-abort + wasm-opt -Oz | 171,142 | 59,177 | 105,843 | 47,505 | Blood 24.6% larger |

The Blood columns are the same modules as the first table. Only the Rust regex kernel differs.

### Without the regex workload (five workloads)

| build | Blood raw | Blood gzip | Rust raw | Rust gzip | Blood vs Rust (gzip) |
|---|---:|---:|---:|---:|---:|
| stock | 195,257 | 60,970 | 112,605 | 48,044 | Blood 26.9% larger |
| stock + wasm-opt -Oz | 178,190 | 57,904 | 105,156 | 46,920 | Blood 23.4% larger |
| opt-level 3 + build-std + immediate-abort | 195,257 | 60,970 | 109,250 | 46,611 | Blood 30.8% larger |
| opt-level z | 164,062 | 54,573 | 88,161 | 35,290 | Blood 54.6% larger |
| opt-level z + wasm-opt -Oz | 151,549 | 51,648 | 79,547 | 34,336 | Blood 50.4% larger |
| opt-level z + build-std + immediate-abort | 164,062 | 54,573 | 69,536 | 28,796 | Blood 89.5% larger |
| opt-level z + build-std + immediate-abort + wasm-opt -Oz | 151,549 | 51,648 | 63,157 | 28,111 | Blood 83.7% larger |

### What the numbers say

- **The regex matcher drives the stock headline.** With the repo's `aho-corasick`, stock Blood is
  22.1% smaller (74,366 vs 95,432 gzip). With `regex-lite` in the same workload, it is 5.0% smaller
  (74,366 vs 78,240). The regex part of the Rust module drops from about 47 KB gzip (repo's
  crate: 95,432 − 48,044) to about 30 KB gzip (78,240 − 48,044). Blood's own regex part is about
  13 KB gzip (74,366 − 60,970).
- **Once Rust takes its trims, Rust is smaller.** With regex-lite, Blood is 2.3% larger at
  opt-level 3 with build-std and immediate-abort, 2.1% larger at `opt-level z` with `wasm-opt -Oz`,
  and 24.6% larger with all of the trims (opt-level z, build-std, immediate-abort, `wasm-opt -Oz`).
- **Without the regex workload, Blood's modules are larger in every row.** Blood's own CSV, JSON,
  BLAKE3 and SHA-256 code comes out bigger than the Rust crates doing the same jobs. This table
  does not show why.
- **`panic = "immediate-abort"` is the Rust trim that matters.** Rebuilding `std` alone with the
  same settings changes almost nothing. The saving comes from removing panic-message formatting
  from `std` and the dependencies.
- **Blood has no equivalent panic trim to apply.** Its binaries are built freestanding, so the
  build-std rows use the same Blood modules as their baseline.

### Twiggy: what changed with regex-lite

Unstripped stock builds, code section only (`twiggy top -n 100000`, summed by crate). Both
are built with the same toolchain and flags, differing only in the regex dependency.

| item | repo (`aho-corasick`) | regex-lite |
|---|---:|---:|
| `aho_corasick` code | 85,081 B | 0 |
| `regex_lite` code | 0 | 51,069 B |
| `core::fmt` | 41,655 B | 13,037 B |

The `core::fmt` drop is not traced to a cause. The fmt code that remains is dependency Debug and
Display code; which dependencies contribute to it is not broken down here. The other crates (`serde_json`, `blake3`, `sha2`) and
the kernel glue are unchanged. Reproduce the table with `twiggy top` on unstripped copies
(`CARGO_PROFILE_RELEASE_STRIP=none`); twiggy is not part of `repro.sh`.

## Caveats

- **Regex-lite is much slower on this input.** On this machine one regex call over the 4.6 MB
  fixture takes about 1.3 s with regex-lite, against about 20 ms with `aho-corasick`. Both
  compile their patterns on every call. The checksum harness uses fewer timed samples for the
  regex-lite pairs (1 warmup and 3 samples, against 5 and 21). The checksum and anti-cheat gates
  are unchanged. Speed is not measured or claimed here.
- **Blood `--opt z` grew about 23% compared with the repo's README** (154,361 to 190,068 bytes raw).
  Stock Blood grew 1.4% (228,558 to 231,761). I could not isolate the cause. The release the README
  was measured with (0.0.18) is not installable here, and 0.0.19 does not parse the current source.
  Treat the README's Blood `--opt z` row as out of date for Blood 0.0.22.
- **One 4-core shared container.** Builds were deterministic here (repeated builds gave identical
  bytes), but other machines and other toolchain patch versions may differ.
- **The liveness gate is not enforced.** The harness checks that timing scales linearly with the
  iteration count. That check fails intermittently on small shared machines. `repro.sh` runs copies
  of `run.mjs` that print those ratios and continue. Every other gate is enforced, including
  checksums, imports, name sections and the pinned fixtures.
- **Source changes during the run.** The no-regex builds edit the build copy in `work/blood`, and
  the script restores those files from git, verifying the restore. The full-workload sources are
  never changed. The regex-lite crate lives in `rust-regexlite/` and is not edited by the script.
- **Blood's workspace is patched locally.** The repo's `workspace.blood` does not yet list
  `bench/wasm/blood`, so the script adds it inside `work/blood`.
- **Library choice still matters.** Each side uses its own libraries (Blood's csv, json, hash and
  regex; Rust's serde_json, blake3, sha2, the regex matcher and hand-written CSV). This compares
  six workloads, not every program, and says nothing about runtime speed.
- **Other commits are refused.** The script stops if `work/blood` is not at the pinned commit.
  Delete `work/` and rerun to measure a different commit, and expect different numbers.

## Files

- `repro.sh`: the whole reproduction (steps 01–06)
- `README.md`: the short overview with the chart
- `DETAILS.md`: this file, with all tables and caveats
- `make_chart.py` and `chart.png`: the chart, drawn from `results/table*.md`
- `rust-regexlite/`: the regex-lite variant of the repo's Rust crate (`src/lib.rs`, `Cargo.toml`,
  `Cargo.lock`, `.cargo/config.toml`)
- `run.log`: output of the last clean pinned run (exit 0)
- `work/`: created by the script; Blood clone, binaryen, build output (delete when done)
- `results/`: created by the script; `table*.md`, `modules/`, `duel-*.log`, `duel-*.json`

# Blood vs Rust: wasm32 size, reproduced

![Blood vs Rust gzip size, stock and with Rust's size settings](chart.png)

**The claim:** Blood's wasm is 25–27% smaller than Rust's (gzip), per Blood's own benchmark in
[`bench/wasm`](https://github.com/anomalyco/blood/tree/ab18ee01f3da3f569239cd52f31cf7c3fd12e5ab/bench/wasm).

**What I found** (six workloads, gzip bytes):

- **Stock settings:** Blood is 22% smaller than Rust's crate as the repo builds it. Most of that
  gap is the regex matcher. Swap in `regex-lite` and Blood is 5% smaller.
- **With Rust's size settings on both sides:** Rust is level or smaller. Blood is 0.4% larger with
  the repo's crate, and 25% larger with `regex-lite`.
- **Without the regex workload,** Blood's modules are larger in every row. Blood's own CSV, JSON,
  hash and SHA-256 code is bigger than the Rust crates doing the same jobs.

**Rerun:** `./repro.sh`. It pins Blood 0.0.22 at commit `ab18ee0`, Rust 1.97.0, and
`nightly-2026-12-24`. It needs Linux x86-64, `rustup`, `clang` with `wasm-ld`, `node`, and `python3`.
The full run takes about an hour.

**Caveats:**

- One 4-core shared container. Blood's `--opt z` build is about 23% larger than the upstream README
  reports. I could not explain that.
- `regex-lite` is much slower on this input, so the regex-lite runs use fewer timing samples.
  Speed is not measured or claimed here.

All tables, the Twiggy comparison and the full caveats are in [DETAILS.md](DETAILS.md).

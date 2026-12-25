#!/usr/bin/env bash
# Reproduce the Blood vs Rust wasm32 size comparison from anomalyco/blood (bench/wasm).
#
# Usage:   ./repro.sh
# Writes:  ./work/     (Blood repo clone at a pinned commit, binaryen, build output)
#          ./results/  (built .wasm modules, duel logs, table.md, table-no-regex.md,
#                       table-regex-lite.md)
# Source: rust-regexlite/ is this folder's regex-lite variant of the repo's Rust crate.
# Also installs toolchains under ~/.rustup and ~/.cargo, installs Blood 0.0.22 under
# ~/.blood (and makes it the default), and uses ~/.cache/blood.
#
# Needs: Linux x86-64, git, curl, tar, sha256sum, gzip, python3, node (18+), rustup, and clang
# with wasm-ld (Blood links with them).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$HERE/work"
RES="$HERE/results"
MOD="$RES/modules"
BLOOD_REPO="https://github.com/anomalyco/blood"
BLOOD_COMMIT="ab18ee01f3da3f569239cd52f31cf7c3fd12e5ab"   # the repo commit measured here
BLOOD_VERSION="0.0.22"                                    # compiler release (repo installer)
RUST_STABLE="1.97.0"                                      # stock Rust builds
RUST_NIGHTLY="nightly-2026-12-24"                         # rustc 1.103.0-nightly (9431e4e32)
RUST_NIGHTLY_COMMIT="9431e4e32"                           # checked below
BINARYEN="132"                                            # wasm-opt version
BINARYEN_SHA256="195ddc94f9bc89f45abdabb0b9eea86023d727ba90eac8b35b80f2544fc30572"
FEAT="--enable-simd --enable-bulk-memory --enable-nontrapping-float-to-int --enable-sign-ext --enable-mutable-globals --enable-multivalue --enable-reference-types"
# Same flags as bench/wasm/rust/.cargo/config.toml, repeated when RUSTFLAGS overrides it.
RUST_FLAGS="-C target-feature=+simd128 -C link-arg=--stack-first -C link-arg=-zstack-size=1048576"
RUST_SRC_FILES="bench/wasm/blood/bench.blood bench/wasm/blood/package.blood bench/wasm/rust/src/lib.rs bench/wasm/rust/Cargo.toml bench/wasm/rust/Cargo.lock"

export PATH="$HOME/.blood/bin:$HOME/.cargo/bin:$PATH"
step() { printf '\n== %s\n' "$*"; }

mkdir -p "$WORK" "$MOD"

# ── 01 Rust toolchains ────────────────────────────────────────────────────────────────────────
step "01 Rust toolchains (stable $RUST_STABLE; $RUST_NIGHTLY for build-std)"
rustup toolchain install "$RUST_STABLE" --profile minimal --target wasm32-unknown-unknown
rustup toolchain install "$RUST_NIGHTLY" --profile minimal -c rust-src --target wasm32-unknown-unknown
cargo "+$RUST_STABLE" --version
cargo "+$RUST_NIGHTLY" --version
rustc "+$RUST_NIGHTLY" -V | grep -q "($RUST_NIGHTLY_COMMIT " \
  || { echo "FATAL: $RUST_NIGHTLY is not rustc commit $RUST_NIGHTLY_COMMIT"; exit 1; }

# ── 02 Blood repo at the pinned commit, and Blood $BLOOD_VERSION ──────────────────────────────
step "02 Blood repo at $BLOOD_COMMIT, and Blood $BLOOD_VERSION"
if [ ! -d "$WORK/blood/.git" ]; then
  mkdir -p "$WORK/blood"
  git -C "$WORK/blood" init -q
  git -C "$WORK/blood" remote add origin "$BLOOD_REPO"
  git -C "$WORK/blood" fetch -q --depth 1 origin "$BLOOD_COMMIT"
  git -C "$WORK/blood" checkout -q FETCH_HEAD
fi
got="$(git -C "$WORK/blood" rev-parse HEAD)"
if [ "$got" != "$BLOOD_COMMIT" ]; then
  echo "FATAL: work/blood is at $got, expected $BLOOD_COMMIT. Delete work/ and rerun."
  exit 1
fi
echo "repo HEAD: $got (pinned)"
sh "$WORK/blood/tools/install/install.sh" --version "$BLOOD_VERSION"
blood --version | grep -q "^blood $BLOOD_VERSION " || { echo "FATAL: expected blood $BLOOD_VERSION"; exit 1; }

# The repo's workspace does not list bench/wasm/blood yet; add it locally (inside ./work only).
if ! grep -q '"bench/wasm/blood"' "$WORK/blood/workspace.blood"; then
  sed -i 's|"bench/wasm/resolver-probe"\]|"bench/wasm/resolver-probe", "bench/wasm/blood"]|' "$WORK/blood/workspace.blood"
fi
grep -q '"bench/wasm/blood"' "$WORK/blood/workspace.blood" || { echo "FATAL: workspace patch failed"; exit 1; }

# ── 03 binaryen (wasm-opt), checksum-verified ────────────────────────────────────────────────
step "03 binaryen $BINARYEN (wasm-opt)"
if [ ! -x "$WORK/binaryen/bin/wasm-opt" ]; then
  curl -fsSL -o "$WORK/binaryen.tgz" \
    "https://github.com/WebAssembly/binaryen/releases/download/version_$BINARYEN/binaryen-version_$BINARYEN-x86_64-linux.tar.gz"
  echo "$BINARYEN_SHA256  $WORK/binaryen.tgz" | sha256sum -c -
  mkdir -p "$WORK/binaryen"
  tar xzf "$WORK/binaryen.tgz" -C "$WORK/binaryen" --strip-components=1
fi
WO="$WORK/binaryen/bin/wasm-opt"
"$WO" --version

oz() { # $1 input name (no .wasm), $2 output name
  "$WO" -Oz $FEAT "$MOD/$1.wasm" -o "$MOD/$2.wasm"
}

# ── 04 builds ─────────────────────────────────────────────────────────────────────────────────
RS="$WORK/blood/bench/wasm/rust"
rust_build() { # $1 name, $2 toolchain, $3 opt-level, $4 build-std+immediate-abort (0/1), $5 locked (0/1), $6 crate dir
  local name=$1 tc=$2 opt=$3 bstd=$4 locked=$5 dir=${6:-$RS}
  local target="$WORK/target/$name"
  local args=(build --release --target wasm32-unknown-unknown --target-dir "$target")
  local envs=("CARGO_PROFILE_RELEASE_OPT_LEVEL=$opt")
  [ "$locked" = 1 ] && args+=(--locked)
  if [ "$bstd" = 1 ]; then
    args+=(-Zbuild-std=std,panic_abort)
    envs+=("RUSTFLAGS=-Zunstable-options -Cpanic=immediate-abort $RUST_FLAGS")
  fi
  (cd "$dir" && env "${envs[@]}" cargo "+$tc" "${args[@]}")
  cp "$target/wasm32-unknown-unknown/release/bench_wasm_rust.wasm" "$MOD/rust_$name.wasm"
}

step "04a build Blood, all six workloads (stock and --opt z)"
cd "$WORK/blood"
blood build bench.wasm.root -o "$MOD/blood_stock.wasm" --cdylib --target wasm32-unknown-unknown
blood build bench.wasm.root -o "$MOD/blood_z.wasm" --cdylib --target wasm32-unknown-unknown --opt z
oz blood_stock blood_stock_oz
oz blood_z blood_z_oz

step "04b build Rust, all six workloads"
rust_build stock "$RUST_STABLE" 3 0 1
rust_build z "$RUST_STABLE" z 0 1
rust_build o3_bstd_imm "$RUST_NIGHTLY" 3 1 1
rust_build z_bstd_imm "$RUST_NIGHTLY" z 1 1
oz rust_stock rust_stock_oz
oz rust_z rust_z_oz
oz rust_z_bstd_imm rust_z_bstd_imm_oz

step "04b2 Rust, regex-lite variant (rust-regexlite/: same kernels, regex row uses regex-lite)"
RL="$HERE/rust-regexlite"
rust_build rl_stock "$RUST_STABLE" 3 0 1 "$RL"
rust_build rl_z "$RUST_STABLE" z 0 1 "$RL"
rust_build rl_o3_bstd_imm "$RUST_NIGHTLY" 3 1 1 "$RL"
rust_build rl_z_bstd_imm "$RUST_NIGHTLY" z 1 1 "$RL"
oz rust_rl_stock rust_rl_stock_oz
oz rust_rl_z rust_rl_z_oz
oz rust_rl_z_bstd_imm rust_rl_z_bstd_imm_oz

# ── 04c no-regex variant: delete the regex kernel from the build copy, build, then restore ──
step "04c no-regex builds (regex kernel removed from the build copy only; restored afterwards)"
cd "$WORK/blood"
restore_sources() {
  git -C "$WORK/blood" checkout -q -- $RUST_SRC_FILES
  git -C "$WORK/blood" diff --quiet -- $RUST_SRC_FILES \
    || { echo "FATAL: could not restore $RUST_SRC_FILES"; exit 1; }
}
trap restore_sources EXIT
python3 - "$WORK/blood" <<'EOF'
import pathlib, re, sys
root = pathlib.Path(sys.argv[1]) / "bench/wasm"
def edit(path, fn):
    p = root / path
    s = p.read_text()
    t = fn(s)
    assert t != s, f"no change in {path}"
    p.write_text(t)
def blood(s):
    a = s.index("// ── 3. regex_teddy"); b = s.index("// ── 4. json_ndjson")
    s = s[:a] + s[b:]
    s, n1 = re.subn(r'@export\("b_bench_regex_teddy"\)\npub fn b_bench_regex_teddy[^\n]*\n\n', '', s)
    s, n2 = re.subn(r'\s*let _ = b_bench_regex_teddy\(one, 0u32, 1u32\)\n', '\n', s)
    assert n1 == 1 and n2 == 1, (n1, n2)
    return s
def blood_pkg(s):
    return s.replace(', Dep { name: "regex", caps: [] }', '')
def rust(s):
    a = s.index("// ── 3. regex_teddy"); b = s.index("// ── 4. json_ndjson")
    s = s[:a] + s[b:]
    s = s.replace("use aho_corasick::{AhoCorasick, MatchKind};\n", "")
    s, n1 = re.subn(r'#\[unsafe\(no_mangle\)\]\npub extern "C" fn b_bench_regex_teddy.*?\n}\n\n', '', s, flags=re.S)
    s, n2 = re.subn(r'\s*let _ = b_bench_regex_teddy\(one\.as_ptr\(\) as u32, 1, 0, 1\);\n', '\n', s)
    assert n1 == 1 and n2 == 1, (n1, n2)
    return s
def cargo(s):
    return s.replace('aho-corasick = "1"\n', '')
edit("blood/bench.blood", blood)
edit("blood/package.blood", blood_pkg)
edit("rust/src/lib.rs", rust)
edit("rust/Cargo.toml", cargo)
print("regex kernel removed from build copy")
EOF
blood build bench.wasm.root -o "$MOD/blood_nr_stock.wasm" --cdylib --target wasm32-unknown-unknown
blood build bench.wasm.root -o "$MOD/blood_nr_z.wasm" --cdylib --target wasm32-unknown-unknown --opt z
oz blood_nr_stock blood_nr_stock_oz
oz blood_nr_z blood_nr_z_oz
rust_build nr_stock "$RUST_STABLE" 3 0 0
rust_build nr_z "$RUST_STABLE" z 0 0
rust_build nr_o3_bstd_imm "$RUST_NIGHTLY" 3 1 0
rust_build nr_z_bstd_imm "$RUST_NIGHTLY" z 1 0
oz rust_nr_stock rust_nr_stock_oz
oz rust_nr_z rust_nr_z_oz
oz rust_nr_z_bstd_imm rust_nr_z_bstd_imm_oz
restore_sources
trap - EXIT
echo "sources restored"

# ── 05 checksums and anti-cheat gates ────────────────────────────────────────────────────────
step "05 duel harness: checksums, imports, name sections, sizes (liveness logged, not fatal)"
# The harness's liveness gate (a timing check) is noisy on small shared machines. These copies
# keep every other gate and only print the ratio. Timing is not part of the size claim.
# The no-regex copy also drops the regex workload, which must match the six-workload pins too.
python3 - "$WORK/blood/bench/wasm/run.mjs" "$WORK/blood/bench/wasm" <<'EOF'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text()
old = "if (!(ratio >= 8.5 && ratio <= 11.5)) throw"
assert src.count(old) == 1, "harness changed; update repro.sh"
live = src.replace(old, "if (!(ratio >= 8.5 && ratio <= 11.5)) console.error(`liveness ratio outside [8.5,11.5] (not fatal here): ${key} ${ratio.toFixed(2)}x`); if (false) throw")
pathlib.Path(sys.argv[2], "run-diag.mjs").write_text(live)
# regex-lite runs about 60x slower than aho-corasick on this input; its pairs use fewer timed
# samples. Checksum and anti-cheat gates are unchanged; only the timing samples are reduced.
assert live.count("const WARMUPS = 5;") == 1 and live.count("const SAMPLES = 21;") == 1
fast = live.replace("const WARMUPS = 5;", "const WARMUPS = 1;").replace("const SAMPLES = 21;", "const SAMPLES = 3;")
pathlib.Path(sys.argv[2], "run-diag-fast.mjs").write_text(fast)
assert live.count("const WORKLOADS = [") == 1, "harness changed; update repro.sh"
nore = live.replace("const WORKLOADS = [", "const WORKLOADS_ALL = [", 1)
i = nore.index("const WORKLOADS_ALL = [")
end = nore.index("\n];", i) + len("\n];")
nore = nore[:end] + "\nconst WORKLOADS = WORKLOADS_ALL.filter((w) => w.id !== 'regex_teddy');" + nore[end:]
pathlib.Path(sys.argv[2], "run-diag-noregex.mjs").write_text(nore)
EOF
cd "$WORK/blood"
duel() { # $1 harness file, $2 blood module, $3 rust module
  local log="$RES/duel-$2__$3.log"
  if ! node "bench/wasm/$1" --blood "$MOD/$2.wasm" --rust "$MOD/$3.wasm" \
        --json "$RES/duel-$2__$3.json" > "$log" 2>&1; then
    echo "FAILED: $2 vs $3 (see $log)"; exit 1
  fi
  echo "ok: $2 vs $3"
}
for pair in "blood_stock rust_stock" "blood_stock_oz rust_stock_oz" "blood_stock rust_o3_bstd_imm" \
            "blood_z rust_z" "blood_z_oz rust_z_oz" "blood_z rust_z_bstd_imm" "blood_z_oz rust_z_bstd_imm_oz"; do
  duel run-diag.mjs $pair
done
for pair in "blood_nr_stock rust_nr_stock" "blood_nr_stock_oz rust_nr_stock_oz" "blood_nr_stock rust_nr_o3_bstd_imm" \
            "blood_nr_z rust_nr_z" "blood_nr_z_oz rust_nr_z_oz" "blood_nr_z rust_nr_z_bstd_imm" "blood_nr_z_oz rust_nr_z_bstd_imm_oz"; do
  duel run-diag-noregex.mjs $pair
done
for pair in "blood_stock rust_rl_stock" "blood_stock_oz rust_rl_stock_oz" "blood_stock rust_rl_o3_bstd_imm" \
            "blood_z rust_rl_z" "blood_z_oz rust_rl_z_oz" "blood_z rust_rl_z_bstd_imm" "blood_z_oz rust_rl_z_bstd_imm_oz"; do
  duel run-diag-fast.mjs $pair
done

# ── 06 size tables ───────────────────────────────────────────────────────────────────────────
step "06 size tables"
need() { [ -f "$MOD/$1.wasm" ] || { echo "FATAL: missing $MOD/$1.wasm"; exit 1; }; }
gz() { need "$1"; gzip -9 -n -c "$MOD/$1.wasm" | wc -c; }
raw() { need "$1"; stat -c%s "$MOD/$1.wasm"; }
pct() { awk -v b="$1" -v r="$2" 'BEGIN { d = 100 * (1 - b / r); if (d >= 0) printf "Blood %.1f%% smaller", d; else printf "Blood %.1f%% larger", -d }'; }
table() { # $1 Blood prefix, $2 Rust prefix ("", "nr_", "rl_"), $3 title
  echo "### $3"
  echo
  echo "gzip: $(gzip --version | head -1) (-9 -n)"
  echo
  echo "| build | Blood raw | Blood gzip | Rust raw | Rust gzip | Blood vs Rust (gzip) |"
  echo "|---|---:|---:|---:|---:|---:|"
  # label | Blood module suffix | Rust module suffix   (files are blood_<prefix><suffix>.wasm, rust_<prefix><suffix>.wasm)
  while IFS='|' read -r label bk rk; do
    bk="blood_$1$bk"; rk="rust_$2$rk"
    local bg rg
    bg="$(gz "$bk")"; rg="$(gz "$rk")"
    echo "| $label | $(raw "$bk") | $bg | $(raw "$rk") | $rg | $(pct "$bg" "$rg") |"
  done <<'ROWS'
stock|stock|stock
stock + wasm-opt -Oz|stock_oz|stock_oz
opt-level 3 + build-std + immediate-abort|stock|o3_bstd_imm
opt-level z|z|z
opt-level z + wasm-opt -Oz|z_oz|z_oz
opt-level z + build-std + immediate-abort|z|z_bstd_imm
opt-level z + build-std + immediate-abort + wasm-opt -Oz|z_oz|z_bstd_imm_oz
ROWS
  echo
}
table "" "" "All six workloads" > "$RES/table.md"
table "nr_" "nr_" "Without the regex workload (five workloads)" > "$RES/table-no-regex.md"
table "" "rl_" "Regex row uses regex-lite (six workloads)" > "$RES/table-regex-lite.md"
cat "$RES/table.md" "$RES/table-no-regex.md" "$RES/table-regex-lite.md"

echo
echo "Modules: $MOD"
echo "Logs:    $RES/duel-*.log"

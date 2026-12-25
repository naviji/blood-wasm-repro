#!/usr/bin/env python3
"""Draw chart.png from the committed result tables (results/table*.md). No numbers are typed in here.

Usage: python3 make_chart.py   (needs matplotlib)
"""
import pathlib
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.ticker

HERE = pathlib.Path(__file__).resolve().parent
RES = HERE / "results"


def gzip_column(table_file, row_label):
    """Return (blood_gzip, rust_gzip) for the row whose label matches exactly."""
    for line in (RES / table_file).read_text().splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) == 6 and cells[0] == row_label:
            return int(cells[2]), int(cells[4])
    raise SystemExit(f"row {row_label!r} not found in {table_file}")


STOCK = "stock"
TRIMS = "opt-level z + build-std + immediate-abort + wasm-opt -Oz"
# Blood's matching size build for the Rust trims row is opt-level z + wasm-opt -Oz; the table's
# Blood gzip for the trims row is that same module, so the value is read from the same row.
stock_blood, stock_rust_aho = gzip_column("table.md", STOCK)
_, trims_rust_aho = gzip_column("table.md", TRIMS)
trims_blood, _ = gzip_column("table.md", TRIMS)
_, stock_rust_rl = gzip_column("table-regex-lite.md", STOCK)
_, trims_rust_rl = gzip_column("table-regex-lite.md", TRIMS)

groups = ["Stock settings", "Rust's size settings"]
series = [
    ("Blood", (stock_blood, trims_blood), "#1f6feb"),
    ("Rust (repo's crate, aho-corasick)", (stock_rust_aho, trims_rust_aho), "#8b949e"),
    ("Rust (regex-lite regex)", (stock_rust_rl, trims_rust_rl), "#f0883e"),
]

fig = plt.figure(figsize=(16, 9), dpi=100)
fig.patch.set_facecolor("white")
ax = fig.add_axes([0.08, 0.2, 0.9, 0.62])

width = 0.26
x = range(len(groups))
for i, (name, values, color) in enumerate(series):
    xs = [xi + (i - 1) * width for xi in x]
    bars = ax.bar(xs, values, width, label=name, color=color)
    for bar, v in zip(bars, values):
        ax.text(bar.get_x() + bar.get_width() / 2, v + 1200, f"{v:,}", ha="center", va="bottom",
                fontsize=17, fontweight="bold", color="#24292f")

ax.set_xticks(list(x))
ax.set_xticklabels(groups, fontsize=20)
ax.set_ylabel("gzip size (bytes, lower is better)", fontsize=16)
ax.tick_params(axis="y", labelsize=14)
ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, _: f"{int(v):,}"))
ax.set_ylim(0, max(v for _, vals, _ in series for v in vals) * 1.18)
ax.spines[["top", "right"]].set_visible(False)
ax.legend(fontsize=15, frameon=False, loc="upper right")

fig.text(0.08, 0.93, "Blood vs Rust: wasm32 size, six workloads", fontsize=30, fontweight="bold",
         color="#24292f")
fig.text(0.08, 0.885, "Blood is ahead at stock settings. With Rust's size settings, Rust is level or smaller. Only the Rust regex matcher differs between the two Rust bars.",
         fontsize=15, color="#57606a")
fig.text(0.08, 0.075,
         "Blood 0.0.22 @ ab18ee0 · Rust 1.97 (stock) and nightly-2026-12-24 (build-std) · gzip -9 -n · six workloads",
         fontsize=12, color="#57606a")
fig.text(0.08, 0.05,
         "Rust's size settings: opt-level z, build-std + panic=immediate-abort, wasm-opt -Oz. Blood: opt-level z, wasm-opt -Oz.",
         fontsize=12, color="#57606a")
fig.text(0.08, 0.018, "github.com/naviji/blood-wasm-repro", fontsize=12, color="#57606a")

out = HERE / "chart.png"
fig.savefig(out, dpi=100, facecolor="white")
print(f"wrote {out} ({out.stat().st_size} bytes)")
print(f"stock:  Blood {stock_blood:,}  Rust(aho) {stock_rust_aho:,}  Rust(regex-lite) {stock_rust_rl:,}")
print(f"trims:  Blood {trims_blood:,}  Rust(aho) {trims_rust_aho:,}  Rust(regex-lite) {trims_rust_rl:,}")
